# ============================================================================
# LaunchDotaWithTelemetry.ps1
# Automated Dota 2 session launcher with full PerfMon telemetry logging.
# Run this as a Steam "Non-Steam Game" for zero-touch workflow:
#   1) Click the custom Steam shortcut
#   2) Play your matches normally
#   3) When you exit Dota, all logging stops automatically
#   4) Full raw data is saved in ./logs/ for AI analysis
# ============================================================================

$ErrorActionPreference = "Stop"

# logman import/start require elevated privileges.
function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not (Test-IsAdministrator)) {
    Write-Host "[INFO] Elevation required for PerfMon import. Prompting for administrator access..." -ForegroundColor Yellow
    $args = @(
        "-ExecutionPolicy", "Bypass",
        "-NoProfile",
        "-WindowStyle", "Normal",
        "-File", ('"{0}"' -f $MyInvocation.MyCommand.Definition)
    ) -join " "

    try {
        Start-Process -FilePath "powershell.exe" -ArgumentList $args -Verb RunAs | Out-Null
        exit 0
    } catch {
        throw "Administrator privileges are required to run telemetry. Accept the UAC prompt and try again."
    }
}

try {

# Resolve paths relative to this script directory
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$XMLConfig  = Join-Path $ScriptDir "xml\perfmon-dota2-full.xml"
$LogBaseDir = Join-Path $ScriptDir "logs"
$AppLogDir  = Join-Path $ScriptDir "app-logs"

New-Item -ItemType Directory -Force -Path $AppLogDir | Out-Null
$appLogPath = Join-Path $AppLogDir ("app_{0}.log" -f (Get-Date -Format "yyyy-MM-dd_HHmmss"))

function Write-AppLog {
    param(
        [string]$Level,
        [string]$Message
    )

    $line = "[{0}] [{1}] {2}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Level.ToUpper(), $Message
    Add-Content -Path $appLogPath -Value $line -Encoding UTF8
}

if (-not (Test-Path $ScriptDir)) { throw "Cannot resolve script directory: $ScriptDir" }
if (-not (Test-Path $XMLConfig)) { throw "PerfMon config not found at: $XMLConfig" }

$SessionName   = "Dota2_Telemetry_$(Get-Random -Minimum 100000 -Maximum 999999)"

# Create timestamped output folder
$logFolder = Join-Path $LogBaseDir (Get-Date -Format "yyyy-MM-dd_HHmmss")
New-Item -ItemType Directory -Force -Path $logFolder | Out-Null

Write-Host "`n=== Dota 2 Game Telemetry ===" -ForegroundColor Cyan
Write-Host "Script Dir: $ScriptDir" -ForegroundColor DarkGray
Write-Host "XML Config: $XMLConfig" -ForegroundColor DarkGray
Write-Host "Output:     $logFolder`n" -ForegroundColor DarkGray
Write-AppLog -Level "INFO" -Message "Telemetry launcher started. Output folder: $logFolder"

# Find Steam for authentication
$steamExe = "${env:ProgramFiles(x86)}\Steam\steam.exe"
if (-not (Test-Path $steamExe)) {
    foreach ($alt in @("C:\Games\Steam\steam.exe", "D:\Steam\steam.exe")) {
        if (Test-Path $alt) { $steamExe = $alt; break }
    }
}

# Find Dota 2 .exe on disk at common locations
$dotaPaths = @(
    "${env:ProgramFiles(x86)}\Steam\steamapps\common\Dota 2\dota.exe",
    "C:\Games\Steam\steamapps\common\Dota 2\dota.exe",
    "D:\Games\Steam\steamapps\common\Dota 2\dota.exe"
)

# Load the XML config and update the TargetFolder to our timestamped directory
[Xml]$perfmonXml = [System.Xml.XmlDocument]::new()
$perfmonXml.Load("$XMLConfig")

$counterNodes = $perfmonXml.SelectNodes('/DataCollectorSet/DataCollector/DDList/SamplingItem/Counter')
$counters = @($counterNodes | ForEach-Object { $_.InnerText.Trim() } | Where-Object { $_ })
if ($counters.Count -eq 0) {
    throw "No performance counters were found in the XML config."
}

$samplingFrequencyNode = $perfmonXml.SelectSingleNode('/DataCollectorSet/DataCollector/SamplingFrequency')
$samplingFrequencyMs = 10000
if ($samplingFrequencyNode -and $samplingFrequencyNode.InnerText) {
    $samplingFrequencyMs = [int]$samplingFrequencyNode.InnerText
}

$sampleInterval = [TimeSpan]::FromMilliseconds($samplingFrequencyMs)
if ($sampleInterval.TotalSeconds -lt 1) {
    $sampleInterval = [TimeSpan]::FromSeconds(1)
}
$sampleIntervalArg = '{0:00}:{1:00}:{2:00}' -f [int]$sampleInterval.TotalHours, $sampleInterval.Minutes, $sampleInterval.Seconds

# Find and replace the TargetFolder element
$targetFolderNode = $perfmonXml.SelectSingleNode('/DataCollectorSet/TargetFolder')
if ($null -eq $targetFolderNode) {
    $targetFolderNode = $perfmonXml.CreateElement('TargetFolder')
    [void]$perfmonXml.DataCollectorSet.AppendChild($targetFolderNode)
}
$targetFolderNode.InnerText = $logFolder

$modifiedXmlPath = Join-Path $logFolder "session.xml"
$counterListPath = Join-Path $logFolder "counters.txt"
$outputBasePath = Join-Path $logFolder "telemetry"
[System.IO.Directory]::CreateDirectory($logFolder) | Out-Null
$perfmonXml.Save($modifiedXmlPath)
Set-Content -Path $counterListPath -Value $counters -Encoding UTF8

# Create PerfMon data collector set with an explicit output file base.
Write-Host "[INFO] Creating PerfMon session..." -ForegroundColor DarkGray
Write-AppLog -Level "INFO" -Message "Creating PerfMon session: $SessionName with output base $outputBasePath"
$createOutput = & logman create counter $SessionName -cf "$counterListPath" -f csv -si $sampleIntervalArg -o "$outputBasePath" -ow 2>&1 | Out-String
if ($LASTEXITCODE -ne 0) {
    Write-Host "[FATAL] logman create counter failed (exit code: $LASTEXITCODE):" -ForegroundColor Red
    Write-Host $createOutput -ForegroundColor Yellow
    Write-AppLog -Level "ERROR" -Message "logman create counter failed (exit code: $LASTEXITCODE): $($createOutput.Trim())"
    [Console]::ReadLine() | Out-Null
    exit 1
}

# Start collecting telemetry
Write-Host "[INFO] Starting PerfMon session: $SessionName" -ForegroundColor DarkGray
Write-AppLog -Level "INFO" -Message "Starting PerfMon session: $SessionName"
$logmanResult = & logman start $SessionName 2>&1 | Out-String
if ($LASTEXITCODE -ne 0) {
    Write-Host "[FATAL] logman start failed (exit code: $LASTEXITCODE):" -ForegroundColor Red
    Write-Host $logmanResult -ForegroundColor Yellow
    Write-AppLog -Level "ERROR" -Message "logman start failed (exit code: $LASTEXITCODE): $($logmanResult.Trim())"
    [Console]::ReadLine() | Out-Null
    exit 1
}

Write-Host "[OK] PerfMon logging started -- session: $SessionName" -ForegroundColor Green

# Ensure Steam is running (for Dota authentication)
if (Test-Path $steamExe) {
    $steamRunning = Get-Process "Steam" -ErrorAction SilentlyContinue
    if (-not $steamRunning) {
        Write-Host "[INFO] Starting Steam (for authentication)..." -ForegroundColor DarkGray
        Start-Process $steamExe | Out-Null
        Start-Sleep -Seconds 3
    }
}

# Launch Dota 2 directly from disk (not through Steam cmdline which has timing issues)
$dotaExe = $null
foreach ($p in $dotaPaths) {
    if (Test-Path $p) {
        $dotaExe = $p
        break
    }
}

if ($dotaExe) {
    Write-Host "[INFO] Launching Dota 2 directly: $dotaExe" -ForegroundColor DarkGray
    Write-AppLog -Level "INFO" -Message "Launching Dota 2 directly: $dotaExe"
    $dotaProcess = Start-Process $dotaExe -PassThru
    if (-not $dotaProcess) { throw "Start-Process returned null for Dota 2" }
} else {
    Write-Host "[ERROR] Dota 2 executable not found on disk." -ForegroundColor Red
    Write-Host "Expected at one of:" -ForegroundColor Yellow
    foreach ($p in $dotaPaths) {
        Write-Host "  $p" -ForegroundColor DarkGray
    }
    Write-Host "`nTrying Steam:// protocol as fallback..." -ForegroundColor DarkGray
    Write-AppLog -Level "WARN" -Message "Dota executable not found at known paths; using steam://run/570 fallback"
    Start-Process "steam://run/570" | Out-Null

    # Wait for any dota2.exe to appear
    $dotaProc = $null
    for ($i = 0; $i -lt 120; $i++) {
        $procs = Get-Process -Name "dota2" -ErrorAction SilentlyContinue
        if ($procs) { $dotaProc = $procs[0]; break }
        Start-Sleep -Milliseconds 500
    }

    if (-not $dotaProc) {
        Write-Host "[ERROR] Could not detect Dota 2. Aborting." -ForegroundColor Red
        logman stop $SessionName 2>&1 | Out-Null
        logman delete $SessionName 2>&1 | Out-Null
        [Console]::ReadLine() | Out-Null
        exit 1
    }
    $dotaProcess = $dotaProc
}

Write-Host "[OK] Dota 2 launched (PID $($dotaProcess.Id))" -ForegroundColor Green
Write-AppLog -Level "INFO" -Message "Dota 2 launched with PID $($dotaProcess.Id)"

# Wait for the game to close
try {
    Write-Host "`n[$(Get-Date -Format 'HH:mm:ss')] Playing... exit Dota when done." -ForegroundColor DarkGray
    $dotaProcess.WaitForExit() | Out-Null
} catch {
    Write-Host "[INFO] Dota 2 has already exited." -ForegroundColor DarkGray
}

# Clean stop: kill PerfMon session and remove from registry
Write-Host "`n[INFO] Stopping telemetry..." -ForegroundColor Cyan
Write-AppLog -Level "INFO" -Message "Stopping telemetry session: $SessionName"
logman stop $SessionName 2>&1 | Out-Null
Start-Sleep -Seconds 5          # let PerfMon flush all buffers before deleting the session
logman delete $SessionName 2>&1 | Out-Null

# Done -- summarize output files
Write-Host "`n=== Session Complete ===" -ForegroundColor Cyan
$files = Get-ChildItem -Path $logFolder -File -ErrorAction SilentlyContinue
foreach ($f in $files) {
    $sizeMB = [math]::Round($f.Length / 1MB, 2)
    Write-Host "       $($f.Name) -- ${sizeMB} MB" -ForegroundColor DarkGray
}

$telemetryFiles = $files | Where-Object { $_.Name -notin @('session.xml', 'counters.txt') }
if (-not $telemetryFiles) {
    $warningMessage = "No telemetry data files were produced in $logFolder."
    Write-Host "[WARN] $warningMessage" -ForegroundColor Yellow
    Write-AppLog -Level "WARN" -Message $warningMessage
}

Write-Host "`nTelemetry saved to: $logFolder" -ForegroundColor Green
Write-AppLog -Level "INFO" -Message "Session complete. Telemetry saved to: $logFolder"

# Auto-open the folder in Explorer
Invoke-Item $logFolder | Out-Null

# Pause so output stays visible
Write-Host "`nPress ENTER to close..." -ForegroundColor White
[Console]::ReadLine() | Out-Null

} catch {
    Write-Host "`n[FATAL ERROR] $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "`nStack trace:" -ForegroundColor Yellow
    Write-Host $_.ScriptStackTrace -ForegroundColor Yellow

    $scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Definition
    $appLogRoot = Join-Path $scriptRoot "app-logs"
    $errLog = Join-Path $appLogRoot ("error_{0}.log" -f (Get-Date -Format "yyyy-MM-dd_HHmmss"))
    try {
        New-Item -ItemType Directory -Force -Path $appLogRoot | Out-Null
        Set-Content -Path $errLog -Value "Error: $($_.Exception.Message)`nStack:`n$($_.ScriptStackTrace)" -Encoding UTF8 -Force
        Write-Host "`nDetails also written to: $errLog" -ForegroundColor Yellow
    } catch { /* ignore */ }
    [Console]::ReadLine() | Out-Null
}
