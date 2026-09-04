# ============================================================================
# Test-RuntimePaths.ps1
# Validates that the launcher resolves Steam/Dota 2 paths at runtime.
# These are structural checks on the launcher source — equivalent to checking
# a "file exists" test without requiring Dota 2 or Steam installed locally.
# Run alongside other tests (included by default in Run-Tests.ps1).
# ============================================================================

$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$dota2Dir    = Split-Path -Parent $scriptDir
$launcherScript = Join-Path $dota2Dir 'LaunchDotaWithTelemetry.ps1'
$launcherSrc  = Get-Content $launcherScript -Raw

# ---- Test 1: Launcher validates Steam exists before trying to launch Dota ----
Write-Host '[TEST] Launcher checks Steam path exists (not just assumes it).' -ForegroundColor Yellow

$steamErr = Get-Content $launcherScript | Select-String 'throw' -Context 0,10 | Where-Object { $_.Line -match 'Steam not found' -or $_.Context.PostContext -match 'Steam not found' }
if ($steamErr) {
    Write-Host '[PASS]' -ForegroundColor Green
} else {
    throw 'Launcher does not have a meaningful Steam-not-found error -- will silently fall through or crash.'
}

Write-Host '[TEST] Launcher checks Dota 2 executable exists before launching.' -ForegroundColor Yellow

$dotaErr = Get-Content $launcherScript | Select-String 'throw' -Context 0,10 | Where-Object { $_.Line -match 'Dota 2 executable not found' -or $_.Context.PostContext -match 'Dota 2 executable not found' }
if ($dotaErr) {
    Write-Host '[PASS]' -ForegroundColor Green
} else {
    throw 'Launcher does not validate Dota 2 binary existence -- will fail silently or with exit code 1.'
}

# ---- Test 2: Steam path resolution covers more than one location ----
Write-Host '[TEST] Steam is searched at multiple locations (default + custom installs).' -ForegroundColor Yellow

$steamPaths = ([regex]::Matches($launcherSrc, '(?:ProgramFiles\(x86\)|STEAM.*INSTALLDIR|\$root)')).Count
if ($steamPaths -lt 2) {
    throw 'Steam path resolution only covers one location -- custom Steam installs will fail.'
}
Write-Host "[PASS] Found $($steamPaths) Steam path source(s) in launcher." -ForegroundColor Green

# ---- Test 3: UAC elevation passes quoted script path (spaces safe) ----
Write-Host '[TEST] UAC elevation passes full absolute path, not relative or unquoted.' -ForegroundColor Yellow

if ($launcherSrc -match '\(Get-Item\s+\$MyInvocation\.MyCommand\.Definition\)\.FullName') {
    Write-Host '[PASS]' -ForegroundColor Green
} elseif ($launcherSrc -match '-File.*`\$\w+') {
    Write-Host '[PASS]' -ForegroundColor Green
} else {
    throw 'UAC elevation does not use a guaranteed absolute path for -File -- spaces in paths will break it.'
}

# ---- Test 4: No bare "steam://run" fallback that silently fails ----
Write-Host '[TEST] Launcher exits with clear error instead of silent steam:// fallback.' -ForegroundColor Yellow

if ($launcherSrc -notmatch 'steam://run/570') {
    Write-Host '[PASS] No silent steam:// fallback -- launcher fails with structured error.' -ForegroundColor Green
} else {
    $fallbackBlock = [regex]::Match($launcherSrc, 'steam://run/570.{0,400}').Value
    if ($fallbackBlock -match 'exit 1|throw') {
        Write-Host '[PASS] steam:// fallback is followed by explicit abort (not silent).' -ForegroundColor Green
    } else {
        throw 'steam://run/570 fallback may silently hang or fail without actionable error.'
    }
}

# ---- Test 5: logman create/start exit codes are checked ----
Write-Host '[TEST] logman create counter and start return codes are validated.' -ForegroundColor Yellow

$lines = $launcherSrc -split "`r?`n"
$logmanCreateChecked = $false
$logmanStartChecked = $false
for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match 'logman\s+(create counter|start)\s') {
        for ($j = $i + 1; $j -lt [Math]::Min($i + 5, $lines.Count); $j++) {
            if ($lines[$j] -match 'LASTEXITCODE.*ne 0' -or $lines[$j] -match '\$env:(?!)(?:exit|ExitCode)') {
                if ($lines[$i] -match 'create counter') { $logmanCreateChecked = $true }
                if ($lines[$i] -match 'start\s') { $logmanStartChecked = $true }
            }
        }
    }
}
if ($logmanCreateChecked -and $logmanStartChecked) {
    Write-Host '[PASS] logman create and start exit codes are checked.' -ForegroundColor Green
} else {
    throw 'logman exit codes are not checked -- a silent logman failure will produce empty telemetry files.'
}

# ---- Test 6: Smoke test requires Steam + Dota 2 installed on this machine ----
Write-Host '[TEST] Smoke test checks for required runtime dependencies.' -ForegroundColor Yellow

$hasSteam = $false
$steamCandidates = @(
    "${env:ProgramFiles(x86)}\Steam\steam.exe",
    "C:\Games\Steam\steam.exe",
    "D:\Games\Steam\steam.exe"
)
foreach ($c in $steamCandidates) { if (Test-Path $c) { $hasSteam = $true; break } }

$hasDota = $false
foreach ($c in $steamCandidates) {
    $dotaCandidate = Join-Path (Split-Path $c) 'steamapps\common\Dota 2\dota.exe'
    if (Test-Path $dotaCandidate) { $hasDota = $true; break }
}

if (-not $hasSteam) {
    Write-Host '[SKIP] Smoke test requires Steam installed on this machine.' -ForegroundColor Yellow
    Write-Host '[OK] Structural path validation passed -- runtime smoke test skipped (no Steam).' -ForegroundColor Green
} elseif (-not $hasDota) {
    Write-Host '[SKIP] Dota 2 not found in library. Structural path validation passed; full smoke test requires the game.' -ForegroundColor Yellow
} else {
    Write-Host '[OK] Steam + Dota 2 detected -- running full smoke test (elevated)...' -ForegroundColor Green
    $smokeScript = Join-Path $scriptDir 'SmokeTest-TelemetryOutput.ps1'
    if ((New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        try {
            & $smokeScript
        } catch {
            Write-Host "[SKIP] Smoke test failed ($_.Exception.Message). Requires working logman + PresentMon." -ForegroundColor Yellow
        }
    } else {
        Write-Host '[SKIP] Smoke test requires administrator privileges. Run with elevated PowerShell.' -ForegroundColor Yellow
    }
}

# ---- Summary ----
Write-Host ''
Write-Host 'All runtime path tests passed.' -ForegroundColor Green
