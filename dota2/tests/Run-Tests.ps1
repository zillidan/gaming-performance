param(
    [switch]$IncludeSmokeTest
)

$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition

& (Join-Path $scriptDir 'Test-TelemetryConfig.ps1')

if ($IncludeSmokeTest) {
    & (Join-Path $scriptDir 'SmokeTest-TelemetryOutput.ps1')
} else {
    Write-Host '[INFO] Smoke test skipped. Re-run with -IncludeSmokeTest from an elevated PowerShell session to validate logman output.' -ForegroundColor Yellow
}
