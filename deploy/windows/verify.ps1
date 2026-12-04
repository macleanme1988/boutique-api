# Service health verification + environment report (Windows, Docker Desktop with WSL2 backend).
#   .\windows\verify.ps1          -> prints a report and saves deploy\reports\windows-<host>.txt
# The Linux twin (linux/verify.sh) writes the SAME key=value format so compare_reports.py can diff them.
# Tip: run PowerShell "as Administrator" for an accurate WSL memory figure (overhead.engine_mem_mb).
# Compatible with Windows PowerShell 5.1 and PowerShell 7. ASCII only on purpose.
$ErrorActionPreference = "Continue"
Set-Location (Split-Path -Parent $PSScriptRoot)   # -> deploy\

if (-not (Test-Path .env)) { Write-Host "No .env found in $(Get-Location). Run windows\deploy.ps1 first."; exit 2 }

# --- read .env (tolerates CRLF) ---
$cfg = @{}
foreach ($line in (Get-Content .env)) {
  if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)=(.*)$') { $cfg[$Matches[1]] = $Matches[2].Trim() }
}
$Port = if ($cfg.API_PORT) { $cfg.API_PORT } else { "8000" }
$Base = "http://127.0.0.1:$Port"
$HostName = $env:COMPUTERNAME.ToLower()
$Out = Join-Path "reports" "windows-$HostName.txt"
New-Item -ItemType Directory -Force -Path "reports" | Out-Null
[System.IO.File]::WriteAllText((Join-Path (Get-Location) $Out), "")

function KV($key, $value) {
  $line = "$key=$value"
  Write-Host $line
  Add-Content -Path $Out -Value $line -Encoding Ascii
}
function Section($title) { Write-Host ""; Add-Content -Path $Out -Value "" -Encoding Ascii; Write-Host "# $title"; Add-Content -Path $Out -Value "# $title" -Encoding Ascii }

$script:Fails = 0
function Check($name, $expected, $actual) {
  if ("$expected" -eq "$actual") { KV "check.$name" "PASS (HTTP $actual)" }
  else { KV "check.$name" "FAIL (expected $expected, got $actual)"; $script:Fails++ }
}
function Invoke-Http($Method, $Path, $Body) {
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  $code = 0; $content = ""
  try {
    $p = @{ Uri = "$Base$Path"; Method = $Method; UseBasicParsing = $true; TimeoutSec = 15 }
    if ($Body) { $p.Body = $Body; $p.ContentType = "application/json" }
    $r = Invoke-WebRequest @p
    $code = [int]$r.StatusCode; $content = [string]$r.Content
  } catch {
    $resp = $_.Exception.Response
    if ($resp) { $code = [int]$resp.StatusCode }
  }
  $sw.Stop()
  [pscustomobject]@{ Code = $code; Ms = [int]$sw.ElapsedMilliseconds; Body = $content }
}
function Dock($fmt) { (& docker info --format $fmt 2>$null) }
function Mb($bytes) { [int][math]::Round([double]$bytes / 1MB) }

KV "report.platform" "windows"
KV "report.timestamp_utc" ((Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ"))

Section "Host (the VM)"
$os = Get-CimInstance Win32_OperatingSystem
$cs = Get-CimInstance Win32_ComputerSystem
$disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
KV "host.name" $HostName
KV "host.os" ("{0} (build {1})" -f $os.Caption, $os.BuildNumber)
KV "host.kernel" ([Environment]::OSVersion.Version.ToString())
KV "host.arch" $(if ($env:PROCESSOR_ARCHITECTURE -eq "AMD64") { "x86_64" } else { $env:PROCESSOR_ARCHITECTURE })
KV "host.cpus" $cs.NumberOfLogicalProcessors
KV "host.ram_total_mb" ([int][math]::Round($os.TotalVisibleMemorySize / 1024))
KV "host.ram_available_mb" ([int][math]::Round($os.FreePhysicalMemory / 1024))
KV "host.disk_total_gb" ([int][math]::Round($disk.Size / 1GB))
KV "host.disk_free_gb" ([int][math]::Round($disk.FreeSpace / 1GB))
KV "host.virtualization" $cs.Model

Section "Docker"
$osName = Dock '{{.OperatingSystem}}'
KV "docker.edition" $(if ("$osName" -match "Docker Desktop") { "Docker Desktop (WSL2 backend)" } else { "Docker Engine" })
KV "docker.engine_version" (Dock '{{.ServerVersion}}')
KV "docker.compose_version" ((& docker compose version --short 2>$null))
KV "docker.os" $osName
KV "docker.kernel" (Dock '{{.KernelVersion}}')
KV "docker.cpus_seen" (Dock '{{.NCPU}}')
KV "docker.ram_seen_mb" (Mb (Dock '{{.MemTotal}}'))
KV "docker.storage_driver" (Dock '{{.Driver}}')
KV "docker.context" ((& docker context show 2>$null))
$run = Get-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run" -ErrorAction SilentlyContinue
KV "docker.boot_autostart" $(if ($run -and $run."Docker Desktop") { "enabled-at-user-sign-in" } else { "not-set (Docker Desktop is not a boot service)" })
$procs = Get-Process -Name "Docker Desktop","com.docker.backend","vmmem","vmmemWSL","wslservice" -ErrorAction SilentlyContinue
$sum = 0; foreach ($p in $procs) { $sum += $p.WorkingSet64 }
KV "overhead.engine_mem_mb" (Mb $sum)
$wslv = ((& wsl --version 2>$null) -join "`n") -replace "`0", ""
$wslLine = ($wslv -split "`n" | Where-Object { $_ -match "WSL" } | Select-Object -First 1)
KV "windows.wsl_version" ("$wslLine".Trim())
$wc = Join-Path $env:USERPROFILE ".wslconfig"
$wcMem = "not-set (WSL2 default = 50% of Windows RAM)"
if (Test-Path $wc) { $m = Select-String -Path $wc -Pattern '^\s*memory\s*=' | Select-Object -First 1; if ($m) { $wcMem = $m.Line.Trim() } }
KV "windows.wslconfig_memory" $wcMem

Section "Configuration identity (must match the Linux VM)"
$envBytes = [System.IO.File]::ReadAllText((Resolve-Path .env))
KV "config.env_sha256" ((Get-FileHash .env -Algorithm SHA256).Hash.ToLower())
KV "config.compose_sha256" ((Get-FileHash docker-compose.yml -Algorithm SHA256).Hash.ToLower())
$keys = (Get-Content .env | Where-Object { $_ -match '^[A-Za-z_][A-Za-z0-9_]*=' } | ForEach-Object { ($_ -split '=')[0] } | Sort-Object) -join ","
KV "config.env_keys" $keys
KV "config.env_has_crlf" (([regex]::Matches($envBytes, "`r")).Count)
$img = "$($cfg.DOCKERHUB_USER)/boutique-api:$($cfg.TAG)"
KV "config.image_ref" $img

Section "Image (must be identical on both)"
KV "image.id" ((& docker image inspect $img --format '{{.Id}}' 2>$null))
KV "image.repo_digest" ((& docker image inspect $img --format '{{index .RepoDigests 0}}' 2>$null))
KV "image.size_mb" (Mb ((& docker image inspect $img --format '{{.Size}}' 2>$null)))
KV "image.architecture" ((& docker image inspect $img --format '{{.Architecture}}' 2>$null))
KV "image.user" ((& docker image inspect $img --format '{{.Config.User}}' 2>$null))

Section "Containers"
foreach ($svc in @("db", "api")) {
  $cid = (& docker compose --env-file .env ps -q $svc 2>$null)
  if (-not $cid) { KV "container.$svc.state" "MISSING"; $script:Fails++; continue }
  $state = (& docker inspect $cid --format '{{.State.Status}}')
  $health = (& docker inspect $cid --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}')
  KV "container.$svc.state" $state
  KV "container.$svc.health" $health
  KV "container.$svc.restart_policy" (& docker inspect $cid --format '{{.HostConfig.RestartPolicy.Name}}')
  KV "container.$svc.restart_count" (& docker inspect $cid --format '{{.RestartCount}}')
  if ($state -ne "running") { $script:Fails++ }
  if ($health -ne "healthy") { $script:Fails++ }
}
$apiId = (& docker compose --env-file .env ps -q api 2>$null)
KV "container.api.read_only" (& docker inspect $apiId --format '{{.HostConfig.ReadonlyRootfs}}' 2>$null)
foreach ($row in (& docker stats --no-stream --format '{{.Name}}={{.MemUsage}}|{{.CPUPerc}}' 2>$null)) {
  if ($row -like "boutique-deploy-*") { $n, $rest = $row -split "=", 2; KV "stats.$n" $rest }
}

Section "Service health verification (HTTP)"
$r = Invoke-Http GET "/health" $null;        Check "health" 200 $r.Code;       KV "latency.health_ms" $r.Ms
$r = Invoke-Http GET "/docs" $null;          Check "swagger_ui" 200 $r.Code
$r = Invoke-Http GET "/openapi.json" $null;  Check "openapi_json" 200 $r.Code
if ($r.Body -like "*Boutique*") { KV "check.openapi_title" "PASS" } else { KV "check.openapi_title" "FAIL"; $script:Fails++ }
$name = "deploy-check-" + [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$r = Invoke-Http POST "/categories" ("{""name"":""$name"",""description"":""created by verify.ps1""}")
Check "create_category" 201 $r.Code; KV "latency.create_category_ms" $r.Ms
$catId = $null
try { $catId = ($r.Body | ConvertFrom-Json).id } catch { }
if ($catId) {
  $r = Invoke-Http GET "/categories/$catId" $null;    Check "read_category" 200 $r.Code
  $r = Invoke-Http DELETE "/categories/$catId" $null; Check "delete_category" 204 $r.Code
} else {
  KV "check.read_category" "FAIL (no id)"; KV "check.delete_category" "FAIL (no id)"; $script:Fails += 2
}
$r = Invoke-Http GET "/products/999999" $null;  Check "unknown_product_404" 404 $r.Code
$r = Invoke-Http GET "/search?q=dress" $null;   Check "search" 200 $r.Code

Section "Result"
KV "deploy.seconds" $(if ($env:DEPLOY_SECONDS) { $env:DEPLOY_SECONDS } else { "not-measured" })
KV "failed_checks" $script:Fails
KV "verdict" $(if ($script:Fails -eq 0) { "PASS" } else { "FAIL" })
Write-Host ""
Write-Host "Report saved to deploy\$Out"
if ($script:Fails -ne 0) { exit 1 }
