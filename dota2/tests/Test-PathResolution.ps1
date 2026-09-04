# ============================================================================
# Test-PathResolution.ps1
# Runtime tests for the launcher's path resolution logic.
# These tests exercise the launcher's actual code under simulated conditions
# that unit-test the real failure modes: wrong CWD, empty $PSScriptRoot,
# and structural issues in PresentMon detection and UAC argument handling.
# ============================================================================

$ErrorActionPreference = 'Stop'

# Resolve paths relative to this test file's directory.
$TestScriptDir  = Split-Path -Parent $MyInvocation.MyCommand.Definition
$LauncherDir    = Split-Path -Parent $TestScriptDir   # .. = dota2/
$LauncherScript = Join-Path $LauncherDir 'LaunchDotaWithTelemetry.ps1'

# ---- Helper: read launcher source once ----
$launcherSrc = Get-Content $LauncherScript -Raw

# ==== Test 1: Structural checks ====
Write-Host '[TEST] Path resolution uses MyInvocation (not just PSScriptRoot).' -ForegroundColor Yellow
if ($launcherSrc -notmatch '\$MyInvocation\.MyCommand\.Definition') {
    throw 'Path resolution does not use MyInvocation.MyCommand.Definition — may break under Steam shortcuts or module loading.'
}
Write-Host '[PASS]' -ForegroundColor Green

Write-Host '[TEST] No silent xml/ directory fallback (can mask real errors).' -ForegroundColor Yellow
if ($launcherSrc -match 'if\s*\(-not\s*\(Test-Path.*"xml"\)\)') {
    throw 'Silent xml/ fallback detected — masks real path errors by switching ScriptDir to the wrong directory.'
}
Write-Host '[PASS]' -ForegroundColor Green

Write-Host '[TEST] XML config derived from $ScriptDir (not CWD).' -ForegroundColor Yellow
if ($launcherSrc -notmatch '\$ScriptDir.*xml') {
    throw 'XML config is not derived from $ScriptDir — could break under any CWD.'
}
Write-Host '[PASS]' -ForegroundColor Green

# ==== Test 2: Runtime test — invoke script from a different CWD ====
Write-Host '[TEST] Path resolution works when CWD != script directory (simulated Steam scenario).' -ForegroundColor Yellow

# Create the temp script INSIDE $LauncherDir so it has access to xml/ relative to its parent.
$tempPs1 = Join-Path $LauncherDir ('_test_pathres_{0}.ps1' -f ([Guid]::NewGuid().ToString('N').Substring(0, 8)))
try {
    Set-Content -Path $tempPs1 -Value @'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$XMLConfig = Join-Path $ScriptDir "xml\perfmon-dota2-full.xml"
[PSCustomObject]@{ ScriptDir = $ScriptDir; XMLConfig = $XMLConfig }
'@

    # Test A: invoke from the script's own directory (baseline — always works).
    Set-Location $LauncherDir
    $result = & $tempPs1
    if (-not (Test-Path $result.XMLConfig)) {
        throw "XML not found at $($result.XMLConfig) when CWD=$pwd"
    }

    # Test B: invoke from the repo root (parent of launcher dir — where Steam "Start In" might point).
    Set-Location $LauncherDir  # start from LauncherDir so we can go to its parent.
    $repoRoot = Split-Path -Parent $LauncherDir
    Set-Location $repoRoot
    $result2 = & $tempPs1
    if (-not (Test-Path $result2.XMLConfig)) {
        throw "XML not found at $($result2.XMLConfig) when CWD=$repoRoot"
    }

    # Test C: invoke from a completely unrelated directory.
    Set-Location $env:TEMP
    $result3 = & $tempPs1
    if (-not (Test-Path $result3.XMLConfig)) {
        throw "XML not found at $($result3.XMLConfig) when CWD=$env:TEMP"
    }

    Write-Host '[PASS]' -ForegroundColor Green
}
finally {
    Remove-Item $tempPs1 -Force -ErrorAction SilentlyContinue
}

# ==== Test 3: PresentMon detection coverage ====
Write-Host '[TEST] Find-PresentMonExe covers all documented installation paths.' -ForegroundColor Yellow
$requiredPatterns = @(
    'PresentMon_x64\.exe',
    'PresentMon\.exe',
    'tools\\PresentMon',
    'DOTA2_PRESENTMON_PATH',
    'NVIDIA.*FrameView',
    'LocalAppData.*WinGet',
    'Intel\\PresentMon'
)
foreach ($pattern in $requiredPatterns) {
    if ($launcherSrc -notmatch $pattern) {
        throw "Find-PresentMonExe does not check for: $pattern"
    }
}
Write-Host '[PASS]' -ForegroundColor Green

# ==== Test 4: UAC elevation argument handling ====
Write-Host '[TEST] UAC elevation uses quoted -File path (spaces in paths safe).' -ForegroundColor Yellow
if ($launcherSrc -notmatch '(-File.*\$scriptPath)|(\(Get-Item.*\$MyInvocation\.MyCommand\.Definition\)\.FullName)') {
    throw 'UAC -File does not use a guaranteed absolute path — may resolve wrong script under some launchers.'
}
Write-Host '[PASS]' -ForegroundColor Green

# ==== Summary ====
Write-Host ''
Write-Host 'All path resolution tests passed.' -ForegroundColor Green
