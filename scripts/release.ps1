<#
.SYNOPSIS
  Build, scan and publish the Boutique API image to Docker Hub.

.EXAMPLE
  .\scripts\release.ps1 -User your-dockerhub-username -Version v1.0.0

Steps (it stops at the first failure, so nothing is published unless the scan passes):
  1. Check the version looks like v1.2.3
  2. Build the image with labels (version, git commit, date)
  3. Tag it v1.2.3 and latest
  4. Run Docker Scout: save the reports in docs\scout\ and FAIL on any CRITICAL vulnerability
  5. Push both tags
#>
param(
  [Parameter(Mandatory = $true)] [string] $User,
  [Parameter(Mandatory = $true)] [string] $Version
)

# Native docker commands write progress to stderr; we judge success by exit code instead.
$ErrorActionPreference = "Continue"

if ($Version -notmatch '^v\d+\.\d+\.\d+$') { throw "Version must look like v1.0.0 (got '$Version')" }

$repo      = "$User/boutique-api"
$commit    = (git rev-parse --short HEAD 2>$null); if (-not $commit) { $commit = "unknown" }
$buildDate = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
$reportDir = "docs\scout"
New-Item -ItemType Directory -Force -Path $reportDir | Out-Null

function Run($label, [scriptblock] $cmd) {
  Write-Host "`n=== $label ===" -ForegroundColor Cyan
  & $cmd
  if ($LASTEXITCODE -ne 0) { throw "'$label' failed (exit code $LASTEXITCODE)" }
}

Run "1/5 Build ${repo}:$Version" {
  docker build --pull `
    --build-arg VERSION=$Version --build-arg VCS_REF=$commit --build-arg BUILD_DATE=$buildDate `
    -t "${repo}:$Version" -t "${repo}:latest" .
}

Run "2/5 Docker Scout quick overview" {
  docker scout quickview "${repo}:$Version" | Tee-Object -FilePath "$reportDir\quickview-$Version.txt"
}

Run "3/5 Docker Scout full CVE report (saved to $reportDir)" {
  docker scout cves "${repo}:$Version" --format markdown --output "$reportDir\cves-$Version.md"
}

Run "4/5 Gate: no CRITICAL vulnerabilities allowed" {
  docker scout cves "${repo}:$Version" --only-severity critical --exit-code
}

Run "5/5 Push to Docker Hub" {
  docker push "${repo}:$Version"
  docker push "${repo}:latest"
}

Write-Host "`nPublished: https://hub.docker.com/r/$repo" -ForegroundColor Green
Write-Host "Tags: $Version, latest"
