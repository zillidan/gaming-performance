param(
    [switch]$IncludeSmokeTest
)

$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition

& (Join-Path $scriptDir 'Test-TelemetryConfig.ps1')

& (Join-Path $scriptDir 'Test-PathResolution.ps1')

& (Join-Path $scriptDir 'Test-RuntimePaths.ps1')

if ($IncludeSmokeTest) {
    # Pre-flight checks before invoking smoke test — skips gracefully if prerequisites missing.
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    $hasAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $hasSteam = @(
        "${env:ProgramFiles(x86)}\Steam\steam.exe",
        "C:\Games\Steam\steam.exe",
        "D:\Games\Steam\steam.exe"
    ) | Where-Object { Test-Path $_ }

    if (-not $hasAdmin) {
        Write-Host '[INFO] Smoke test skipped: requires elevated PowerShell.' -ForegroundColor Yellow
    } elseif (-not $hasSteam) {
        Write-Host '[INFO] Smoke test skipped: Steam not installed on this machine.' -ForegroundColor Yellow
    } else {
        & (Join-Path $scriptDir 'SmokeTest-TelemetryOutput.ps1')
    }
} else {
    Write-Host '[INFO] Smoke test skipped. Re-run with -IncludeSmokeTest from an elevated PowerShell session to validate logman and PresentMon output.' -ForegroundColor Yellow
}
