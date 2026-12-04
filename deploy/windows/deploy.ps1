# Deploy the Boutique stack on Windows (Docker Desktop with WSL2 backend).
#   .\windows\deploy.ps1
# Same steps as linux/deploy.sh: check Docker, make sure .env exists, pull the SAME image from Docker Hub,
# start the stack, wait until it is healthy, then run verify.ps1.
# Compatible with Windows PowerShell 5.1 and PowerShell 7. ASCII only on purpose.
$ErrorActionPreference = "Continue"
Set-Location (Split-Path -Parent $PSScriptRoot)   # -> deploy\
$start = Get-Date

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
  Write-Host "Docker is not installed. Run (as Administrator): .\windows\install-docker.ps1"; exit 1
}
& docker info *> $null
if ($LASTEXITCODE -ne 0) {
  Write-Host "Docker is not running. Start Docker Desktop, wait for 'Engine running', then run this script again."; exit 1
}

if (-not (Test-Path .env)) {
  Copy-Item .env.example .env
  $bytes = New-Object byte[] 16
  [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
  $pass = -join ($bytes | ForEach-Object { $_.ToString("x2") })
  $text = [System.IO.File]::ReadAllText((Resolve-Path .env)).Replace("change-me-to-a-long-random-value", $pass)
  # UTF-8 WITHOUT a byte-order mark, and keep LF line endings (a BOM or CRLF would make the file differ from the Linux one)
  [System.IO.File]::WriteAllText((Join-Path (Get-Location) ".env"), $text, (New-Object System.Text.UTF8Encoding $false))
  Write-Host "Created .env with a random password."
  Write-Host ">>> Better: copy the .env from the Linux VM here so both machines use IDENTICAL configuration."
}
if ((Get-Content .env -Raw) -match "change-me-to-a-long-random-value") {
  Write-Host "Edit .env and set a real POSTGRES_PASSWORD, then run again."; exit 1
}

Write-Host "== Pulling images from Docker Hub"
& docker compose --env-file .env pull
if ($LASTEXITCODE -ne 0) { Write-Host "Pull failed."; exit 1 }

Write-Host "== Starting the stack"
& docker compose --env-file .env up -d
if ($LASTEXITCODE -ne 0) { Write-Host "Start failed."; exit 1 }

Write-Host "== Waiting for the API to become healthy (max 150 s)"
$status = "starting"
for ($i = 0; $i -lt 75; $i++) {
  $cid = (& docker compose --env-file .env ps -q api 2>$null)
  if ($cid) { $status = (& docker inspect $cid --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' 2>$null) }
  if ($status -eq "healthy") { break }
  Start-Sleep -Seconds 2
}
Write-Host "API health: $status"
$seconds = [int]((Get-Date) - $start).TotalSeconds
Write-Host "Deployment took ${seconds}s"
if ($status -ne "healthy") { Write-Host "Not healthy. Look at: docker compose --env-file .env logs --tail 50"; exit 1 }

Write-Host ""
& docker compose --env-file .env ps
Write-Host ""
$env:DEPLOY_SECONDS = "$seconds"
& "$PSScriptRoot\verify.ps1"
