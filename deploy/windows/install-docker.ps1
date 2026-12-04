# Prepare a Windows 10/11 VM for Docker Desktop with the WSL2 backend.
#   Open PowerShell AS ADMINISTRATOR, then:   .\windows\install-docker.ps1
# Steps: check prerequisites -> install/enable WSL2 -> install Docker Desktop with winget.
# A reboot is normally needed after the WSL step: the script tells you when. Run it again after the reboot.
# ASCII only on purpose (Windows PowerShell 5.1 reads BOM-less files as ANSI).
$ErrorActionPreference = "Continue"

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { Write-Host "Please run PowerShell as Administrator (right-click -> Run as administrator)."; exit 1 }

Write-Host "== 1/4 Prerequisites"
$os = Get-CimInstance Win32_OperatingSystem
$cs = Get-CimInstance Win32_ComputerSystem
Write-Host ("OS:            {0} (build {1})" -f $os.Caption, $os.BuildNumber)
Write-Host ("CPUs / RAM:    {0} logical CPUs, {1} MB RAM" -f $cs.NumberOfLogicalProcessors, [int]($os.TotalVisibleMemorySize / 1024))
Write-Host ("Hypervisor present (needed for WSL2): {0}" -f $cs.HypervisorPresent)
if ($os.Caption -match "Server") {
  Write-Host "STOP: Docker Desktop is not supported on Windows Server. Use Windows 10/11 Pro, Enterprise or Education."; exit 1
}
if (-not $cs.HypervisorPresent) {
  Write-Host "WARNING: no hypervisor detected. If this is a VM, enable nested virtualization on the host (see the guide), then retry."
}
if ($os.TotalVisibleMemorySize / 1024 -lt 3500) { Write-Host "WARNING: less than 4 GB RAM; Docker Desktop will be very slow." }

Write-Host "== 2/4 Install / update WSL2 (no Linux distribution needed: Docker Desktop brings its own)"
& wsl --install --no-distribution
& wsl --update
& wsl --set-default-version 2
$wslVersion = ((& wsl --version 2>$null) -join " ") -replace "`0", ""
Write-Host "WSL: $wslVersion"
Write-Host "If Windows says a restart is required, restart now, then run this script again."

Write-Host "== 3/4 Install Docker Desktop with winget"
if (Get-Command docker -ErrorAction SilentlyContinue) {
  Write-Host "Docker is already installed: $(& docker --version)"
} else {
  & winget install -e --id Docker.DockerDesktop --accept-package-agreements --accept-source-agreements
  if ($LASTEXITCODE -ne 0) {
    Write-Host "winget failed. Download the installer manually from https://www.docker.com/products/docker-desktop/ and tick 'Use WSL 2 instead of Hyper-V'."
  }
}

Write-Host "== 4/4 Next steps (manual: Docker Desktop needs you to accept its license once)"
Write-Host "  1. Restart Windows if you were asked to."
Write-Host "  2. Start 'Docker Desktop' from the Start menu, accept the agreement, wait for 'Engine running'."
Write-Host "  3. Docker Desktop -> Settings -> General: tick 'Start Docker Desktop when you sign in to your computer'."
Write-Host "  4. Docker Desktop -> Settings -> General: confirm 'Use the WSL 2 based engine' is ticked."
Write-Host "  5. Open a NEW PowerShell and check:  docker --version ; docker compose version ; docker run --rm hello-world"
