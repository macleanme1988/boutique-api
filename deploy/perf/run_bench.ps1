# Task 5 telemetry-overhead benchmark - Windows runner (PowerShell 5.1).
# Run from anywhere:  .\perf\run_bench.ps1 [-Quick]     (first allow scripts in this window:  Set-ExecutionPolicy -Scope Process Bypass)
param([switch]$Quick, [int]$Reps = 3, [int]$Duration = 60, [int]$Warmup = 20, [int]$Vus = 4, [int]$FirstRep = 1, [string]$Configs = "")
$ErrorActionPreference = 'Continue'
Set-Location (Split-Path -Parent $PSScriptRoot)

$configs = @('off','on-s100-short','on-s100-long','on-s10-short','on-s10-long','on-s1-short','on-s1-long')
if ($Quick) { $Reps = 1; $Duration = 15; $Warmup = 5; $configs = @('off','on-s100-short') }
if ($Configs -ne '') { $configs = @($Configs.Split(' ')) }
$LastRep = $FirstRep + $Reps - 1
$tagTime = (Get-Date).ToString('HHmmss')

$out = Join-Path (Get-Location).Path ("perf\results\windows-" + $env:COMPUTERNAME)
New-Item -ItemType Directory -Force -Path $out | Out-Null
$api = 'boutique-deploy-api-1'; $coll = 'boutique-deploy-otel-collector-1'; $db = 'boutique-deploy-db-1'
$k6img = 'grafana/k6:1.0.0'
$k6dir = (Resolve-Path 'perf\k6').Path

function DC {
  & docker compose -p boutique-deploy --env-file .env -f docker-compose.yml -f docker-compose.windows.yml -f perf/docker-compose.otel.yml --profile otel @args
}

function Set-Config($c) {
  $env:OTEL_ENABLED = 'false'; $env:OTEL_TRACES_SAMPLER = 'parentbased_traceidratio'; $env:OTEL_TRACES_SAMPLER_ARG = '1.0'
  $env:OTEL_BSP_SCHEDULE_DELAY = '5000'; $env:OTEL_BLRP_SCHEDULE_DELAY = '5000'; $env:OTEL_METRIC_EXPORT_INTERVAL = '5000'
  if ($c -eq 'off') { return }
  $p = $c.Split('-'); $s = $p[1]; $iv = $p[2]
  $env:OTEL_ENABLED = 'true'
  if ($s -eq 's100') { $env:OTEL_TRACES_SAMPLER_ARG = '1.0' }
  if ($s -eq 's10')  { $env:OTEL_TRACES_SAMPLER_ARG = '0.1' }
  if ($s -eq 's1')   { $env:OTEL_TRACES_SAMPLER_ARG = '0.01' }
  if ($iv -eq 'short') { $env:OTEL_BSP_SCHEDULE_DELAY = '500'; $env:OTEL_BLRP_SCHEDULE_DELAY = '500'; $env:OTEL_METRIC_EXPORT_INTERVAL = '1000' }
  if ($iv -eq 'long')  { $env:OTEL_BSP_SCHEDULE_DELAY = '30000'; $env:OTEL_BLRP_SCHEDULE_DELAY = '30000'; $env:OTEL_METRIC_EXPORT_INTERVAL = '30000' }
}

function Wait-Api {
  $t = 0
  while ($t -lt 900) {
    & docker exec $api python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=25)" 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) { return $true }
    Start-Sleep -Seconds 5; $t += 5
  }
  return $false
}

function Start-Stack($c) {
  Set-Config $c
  if ($c -eq 'off') { DC rm -sf otel-collector | Out-Null; DC up -d --no-deps --force-recreate api | Out-Host }
  else { DC up -d --no-deps --force-recreate otel-collector api | Out-Host }
  if (-not (Wait-Api)) { return $false }
  Start-Sleep -Seconds 5
  return $true
}

function Run-K6($dur, $runId, $resultName, $logFile) {
  & docker run --rm --network boutique-deploy_default -e K6_NO_USAGE_REPORT=true -e BASE_URL=http://api:8000 `
    -e VUS=$Vus -e DURATION="${dur}s" -e RUN_ID=$runId -e RESULT_FILE="/results/$resultName" `
    -v "${k6dir}:/scripts:ro" -v "${out}:/results" $k6img run --quiet /scripts/workflow.js | Out-File -FilePath $logFile -Encoding ascii
  return $LASTEXITCODE
}

Write-Host '== Preparing =='
$envLines = @(
  "date_utc=$((Get-Date).ToUniversalTime().ToString('s'))Z", "host=$env:COMPUTERNAME", 'platform=windows',
  "cpus=$env:NUMBER_OF_PROCESSORS", ("docker=" + (& docker version --format '{{.Server.Version}}')),
  ("docker_cpus_mem=" + (& docker info --format '{{.NCPU}} cpus, {{.MemTotal}} bytes')),
  "reps=$Reps duration_s=$Duration warmup_s=$Warmup vus=$Vus quick=$Quick configs=$($configs -join ' ')"
)
$envLines | Out-File -FilePath (Join-Path $out 'env.txt') -Encoding ascii
& docker pull $k6img | Out-Null
& docker pull otel/opentelemetry-collector-contrib:0.119.0 | Out-Null
DC up -d db | Out-Host
$index = Join-Path $out 'index.csv'
if (-not (Test-Path $index)) { 'rep,config,status' | Out-File -FilePath $index -Encoding ascii }

for ($rep = $FirstRep; $rep -le $LastRep; $rep++) {
  $order = $configs
  if ($rep % 2 -eq 0) { $order = @($configs[($configs.Count - 1)..0]) }
  foreach ($c in $order) {
    Write-Host "== rep $rep / $LastRep  config $c =="
    $ready = @(Start-Stack $c)[-1]
    if (-not $ready) { Write-Host '  API did not become ready'; "$rep,$c,api_not_ready" | Out-File $index -Append -Encoding ascii; continue }
    $tag = $c.Replace('-', '') + $tagTime
    Run-K6 $Warmup "w$rep$tag" 'warm.json' (Join-Path $out 'warm.log') | Out-Null
    $names = @($api, $db); if ($c -ne 'off') { $names += $coll }
    $stats = Join-Path $out "rep${rep}_${c}_stats.csv"
    '' | Out-File -FilePath $stats -Encoding ascii -NoNewline
    $job = Start-Job -ArgumentList $stats, $names -ScriptBlock {
      param($f, $n)
      while ($true) {
        $ts = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        $lines = & docker stats --no-stream --format '{{.Name}},{{.CPUPerc}},{{.MemUsage}}' @n 2>$null
        foreach ($l in $lines) { [System.IO.File]::AppendAllText($f, "$ts,$l`r`n") }
      }
    }
    $rc = Run-K6 $Duration "r$rep$tag" "rep${rep}_${c}.json" (Join-Path $out "rep${rep}_${c}.log")
    Stop-Job $job | Out-Null; Remove-Job $job -Force | Out-Null
    "$rep,$c,k6_exit_$rc" | Out-File $index -Append -Encoding ascii
    Get-Content (Join-Path $out "rep${rep}_${c}.log") -Tail 2
  }
}

Write-Host '== Restoring baseline (telemetry off) =='
$null = Start-Stack 'off'
Write-Host "Done. Results are in $out"
