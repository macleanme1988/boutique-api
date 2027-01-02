# Tasks 6 and 7 - load tests with resource monitoring (Windows, PowerShell 5.1).
#   .\perf\run_load.ps1 -Quick                    (about 6 minutes, checks everything works)
#   .\perf\run_load.ps1 -Profiles "stress"        (one profile)      .\perf\run_load.ps1   (stress, spike, soak)
# First allow scripts in this window:  Set-ExecutionPolicy -Scope Process Bypass
param([string]$Profiles = "stress spike soak", [int]$MaxVus = 20, [int]$SoakMin = 30, [switch]$Quick)
$ErrorActionPreference = 'Continue'
Set-Location (Split-Path -Parent $PSScriptRoot)
$q = 0; if ($Quick) { $q = 1 }
$out = Join-Path (Get-Location).Path ("perf\load-results\windows-" + $env:COMPUTERNAME)
New-Item -ItemType Directory -Force -Path $out | Out-Null
$api = 'boutique-deploy-api-1'; $db = 'boutique-deploy-db-1'; $k6img = 'grafana/k6:1.0.0'; $pyimg = 'python:3.12-slim'
$k6dir = (Resolve-Path 'perf\k6').Path; $perfdir = (Resolve-Path 'perf').Path

function DC { & docker compose -p boutique-deploy --env-file .env -f docker-compose.yml -f docker-compose.windows.yml @args }
function Epoch { [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
function Wait-Api {
  $t = 0
  while ($t -lt 900) {
    & docker exec $api python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=25)" 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) { return $true }
    $st = & docker inspect -f '{{.State.Status}}' $api 2>$null
    if ($st -eq 'created' -and $t -ge 60) { & docker rm -f $api | Out-Null; DC up -d --no-deps api | Out-Host }
    Start-Sleep -Seconds 5; $t += 5
  }
  return $false
}

@("date_utc=$((Get-Date).ToUniversalTime().ToString('s'))Z", "host=$env:COMPUTERNAME", 'platform=windows', "cpus=$env:NUMBER_OF_PROCESSORS",
  ("docker=" + (& docker version --format '{{.Server.Version}}')), ("docker_cpus_mem=" + (& docker info --format '{{.NCPU}} cpus, {{.MemTotal}} bytes')),
  "profiles=$Profiles maxvus=$MaxVus soakmin=$SoakMin quick=$q") | Out-File -FilePath (Join-Path $out 'env.txt') -Encoding ascii
& docker pull $k6img | Out-Null
& docker pull $pyimg | Out-Null
& docker rm -f boutique-deploy-otel-collector-1 2>$null | Out-Null
DC up -d db | Out-Host

foreach ($p in $Profiles.Split(' ')) {
  Write-Host "== profile $p =="
  & docker ps -aq --filter status=created | ForEach-Object { & docker rm -f $_ | Out-Null }
  DC up -d --no-deps --force-recreate api | Out-Host
  if (-not (Wait-Api)) { Write-Host "  API did not become ready - skipping $p"; continue }
  Start-Sleep -Seconds 15
  $tag = (Get-Date).ToString('HHmmss')
  Get-ChildItem $out -Filter "$p.*" -ErrorAction SilentlyContinue | Remove-Item -Force
  Get-ChildItem $out -Filter "${p}_*" -ErrorAction SilentlyContinue | Remove-Item -Force
  $statsFile = Join-Path $out "${p}_stats.csv"; '' | Out-File -FilePath $statsFile -Encoding ascii -NoNewline
  $vmFile = Join-Path $out "${p}_vm.csv"; if (Test-Path $vmFile) { Remove-Item $vmFile -Force }
  $vmStart = Epoch
  $tp = Start-Process -FilePath typeperf -PassThru -WindowStyle Hidden -ArgumentList ('"\Processor(_Total)\% Processor Time" "\Memory\Available MBytes" "\PhysicalDisk(_Total)\Disk Read Bytes/sec" "\PhysicalDisk(_Total)\Disk Write Bytes/sec" "\Network Interface(*)\Bytes Total/sec" -si 5 -f CSV -y -o "' + $vmFile + '"')
  $job = Start-Job -ArgumentList $statsFile, @($api, $db) -ScriptBlock {
    param($f, $n)
    while ($true) {
      $ts = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
      $lines = & docker stats --no-stream --format '{{.Name}},{{.CPUPerc}},{{.MemUsage}},{{.NetIO}},{{.BlockIO}}' @n 2>$null
      foreach ($l in $lines) { [System.IO.File]::AppendAllText($f, "$ts,$l`r`n") }
    }
  }
  $start = Epoch
  & docker run --rm --network boutique-deploy_default -e K6_NO_USAGE_REPORT=true -e K6_WEB_DASHBOARD=true -e K6_WEB_DASHBOARD_PORT=-1 `
    -e K6_WEB_DASHBOARD_EXPORT="/results/$p.html" -e BASE_URL=http://api:8000 -e PROFILE=$p -e MAXVUS=$MaxVus -e SOAKMIN=$SoakMin -e QUICK=$q `
    -e RUN_ID="$p$tag" -e OUT_NAME=$p -v "${k6dir}:/scripts:ro" -v "${out}:/results" $k6img run --out "json=/results/$p.ndjson.gz" /scripts/stress.js |
    Out-File -FilePath (Join-Path $out "$p.log") -Encoding ascii
  $rc = $LASTEXITCODE; $end = Epoch
  Stop-Job $job | Out-Null; Remove-Job $job -Force | Out-Null
  if (-not $tp.HasExited) { Stop-Process -Id $tp.Id -Force }
  "profile=$p start_epoch=$start end_epoch=$end k6_exit=$rc vm_start_epoch=$vmStart vm_interval_s=5" | Out-File -FilePath (Join-Path $out "$p.meta") -Encoding ascii
  Get-Content (Join-Path $out "$p.log") -Tail 3
  if (Test-Path (Join-Path $out "$p.ndjson.gz")) {
    & docker run --rm -v "${out}:/r" -v "${perfdir}:/s:ro" $pyimg python /s/aggregate.py "/r/$p.ndjson.gz" "/r/${p}_timeline.csv"
  }
  Write-Host '  cooling down 60 s'; Start-Sleep -Seconds 60
}
Write-Host 'Restoring normal stack'
DC up -d --no-deps --force-recreate api | Out-Host
Write-Host "Done. Results are in $out  (upload everything EXCEPT the *.ndjson.gz files, which are large)"
