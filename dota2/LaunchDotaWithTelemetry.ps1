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

function Find-PresentMonExe {
    param(
        [string]$BaseDir
    )

    $candidates = New-Object System.Collections.Generic.List[string]

    # Preferred local binaries and explicit override.
    $candidates.Add((Join-Path $BaseDir "PresentMon_x64.exe"))
    $candidates.Add((Join-Path $BaseDir "tools\PresentMon_x64.exe"))
    $candidates.Add((Join-Path $BaseDir "PresentMon.exe"))
    $candidates.Add((Join-Path $BaseDir "tools\PresentMon.exe"))
    if ($env:DOTA2_PRESENTMON_PATH) {
        $candidates.Add($env:DOTA2_PRESENTMON_PATH)
    }

    # If PresentMon is on PATH, prefer that over vendor-specific defaults.
    $commandCandidates = @(
        (Get-Command "PresentMon_x64" -ErrorAction SilentlyContinue),
        (Get-Command "PresentMon" -ErrorAction SilentlyContinue)
    ) | Where-Object { $_ }
    foreach ($command in $commandCandidates) {
        if ($command.Source) {
            $candidates.Add($command.Source)
        }
    }

    # Winget/MSIX installs are hidden from PATH and live under LocalAppData.
    $wingetRoots = @(
        (Join-Path $env:LocalAppData "Microsoft\WinGet\Packages")
    )
    foreach ($wingetRoot in $wingetRoots) {
        if ($wingetRoot -and (Test-Path $wingetRoot)) {
            Get-ChildItem -Path $wingetRoot -Recurse -Depth 6 -Filter "PresentMon_x64.exe" -ErrorAction SilentlyContinue | ForEach-Object {
                $candidates.Add($_.FullName)
            }
        }
    }

    # Last-resort vendor install locations under Program Files roots.
    $programFilesRoots = @($env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ }
    foreach ($root in $programFilesRoots) {
        $candidates.Add((Join-Path $root "NVIDIA Corporation\FrameView\bin\PresentMon_x64.exe"))
        $candidates.Add((Join-Path $root "NVIDIA Corporation\FrameViewSDK\bin\PresentMon_x64.exe"))
        $candidates.Add((Join-Path $root "PresentMon\PresentMon.exe"))
        $candidates.Add((Join-Path $root "Intel\PresentMon\PresentMon.exe"))
        $candidates.Add((Join-Path $root "Intel\PresentMon\PresentMonApplication\PresentMon.exe"))
        $candidates.Add((Join-Path $root "Intel\PresentMon\PresentMonApplication\PresentMon_x64.exe"))
    }

    foreach ($candidate in ($candidates | Select-Object -Unique)) {
        if (Test-Path $candidate) {
            return $candidate
        }
    }

    return $null
}

# logman import/start require elevated privileges.
function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not (Test-IsAdministrator)) {
    Write-Host "[INFO] Elevation required for PerfMon import. Prompting for administrator access..." -ForegroundColor Yellow
    $scriptPath = (Get-Item $MyInvocation.MyCommand.Definition).FullName
    $elevationArgumentList = @(
        "-ExecutionPolicy", "Bypass",
        "-NoProfile",
        "-WindowStyle", "Normal",
        "-File", "`"$scriptPath`""
    )

    try {
        Start-Process -FilePath "powershell.exe" -ArgumentList $elevationArgumentList -Verb RunAs | Out-Null
        exit 0
    } catch {
        throw "Administrator privileges are required to run telemetry. Accept the UAC prompt and try again."
    }
}

try {

# Resolve paths relative to this script directory.
# MyInvocation is preferred: it always resolves from the on-disk file path,
# even when loaded via Steam shortcuts, modules, or elevation (which can leave
# $PSScriptRoot unset).
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition

$XMLConfig  = Join-Path $ScriptDir "xml\perfmon-dota2-full.xml"
$LogBaseDir = Join-Path $ScriptDir "logs"
$AppLogDir  = Join-Path $ScriptDir "app-logs"
$PresentMonExe = Find-PresentMonExe -BaseDir $ScriptDir
$presentMonProcess = $null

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
if (-not (Test-Path $XMLConfig)) {
    $msg = @"
PerfMon config not found at: $XMLConfig

Resolved script directory: $ScriptDir

Possible causes:
1. The shortcut or exe was moved to a location without the 'xml/' subdirectory.
2. Dota2Telemetry.exe is in a folder where LaunchDotaWithTelemetry.ps1 (and xml/)
   do not live side-by-side.
3. A different .ps1 file from another copy of this repo was launched instead.

Ensure all launcher files (exe/ps1/xml/) are co-located and use the full absolute path
to LaunchDotaWithTelemetry.ps1 in any shortcut or launch configuration.
"@
    throw $msg
}
# PresentMon is optional but recommended for frame-level data.
# If not found, the launcher continues with PerfMon-only telemetry.
if ($PresentMonExe) {
    Write-Host "[OK] PresentMon found: $PresentMonExe" -ForegroundColor DarkGray
} else {
    Write-Host "[WARN] PresentMon not found — will capture PerfMon counters only (no frame-level data)." -ForegroundColor Yellow
    Write-Host "       Install from https://github.com/NVIDIA/PresentMon/releases or set DOTA2_PRESENTMON_PATH" -ForegroundColor Yellow
    Write-AppLog -Level "WARN" -Message "PresentMon not found. Running PerfMon-only telemetry."
}

$SessionName   = "Dota2_Telemetry_$(Get-Random -Minimum 100000 -Maximum 999999)"

# Create timestamped output folder
$logFolder = Join-Path $LogBaseDir (Get-Date -Format "yyyy-MM-dd_HHmmss")
New-Item -ItemType Directory -Force -Path $logFolder | Out-Null

Write-Host "`n=== Dota 2 Game Telemetry ===" -ForegroundColor Cyan
Write-Host "Script Dir: $ScriptDir" -ForegroundColor DarkGray
Write-Host "XML Config: $XMLConfig" -ForegroundColor DarkGray
Write-Host "PresentMon: $PresentMonExe" -ForegroundColor DarkGray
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
$sampleIntervalText = '{0:00}:{1:00}:{2:00}' -f [int]$sampleInterval.TotalHours, $sampleInterval.Minutes, $sampleInterval.Seconds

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
$createOutput = & logman create counter $SessionName -c $counters -f csv -si $sampleIntervalText -o "$outputBasePath" -ow 2>&1 | Out-String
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

# Wait for logman to flush initial data, then validate which counters were captured.
# This catches silent counter drops (e.g., GPU counters unavailable on this driver/OS).
Start-Sleep -Seconds 5
$telemetryCsv = Get-ChildItem (Join-Path $logFolder "telemetry*.csv") | Select-Object -First 1
if ($telemetryCsv) {
    Write-Host "[INFO] Validating captured counters..." -ForegroundColor DarkGray
    $header = $telemetryCsv | Get-Content -TotalCount 1
    $categories = @(
        @{ Name = 'CPU (Process d2)';       Patterns = @('Process\(dota2\)');          ExpectedAtLeast = 3 },
        @{ Name = 'GPU Utilization';         Patterns = @('GPU Engine.*Utilization');   ExpectedAtLeast = 1 },
        @{ Name = 'GPU Clock';               Patterns = @('GPU Engine.*Clock');         ExpectedAtLeast = 1 },
        @{ Name = 'GPU VRAM (Dedicated)';    Patterns = @('GPU Adapter Memory.*Dedicated Usage'); ExpectedAtLeast = 1 },
        @{ Name = 'GPU VRAM (Shared Avail)'; Patterns = @('GPU Adapter Memory.*Shared Available'); ExpectedAtLeast = 1 },
        @{ Name = 'RAM Pages/sec';           Patterns = @('\\Memory\\Pages/sec');       ExpectedAtLeast = 1 },
        @{ Name = 'Disk I/O';                Patterns = @('PhysicalDisk.*Read Bytes');  ExpectedAtLeast = 1 },
        @{ Name = 'System Interrupts';       Patterns = @('\System\Interrupts/sec');    ExpectedAtLeast = 1 }
    )

    foreach ($cat in $categories) {
        $hit = $cat.Patterns | Where-Object { $header -match $_ }
        if ($hit.Count -ge $cat.ExpectedAtLeast) {
            Write-Host "     [OK] $($cat.Name): $($hit.Count) column(s)" -ForegroundColor Green
        } else {
            Write-Host "     [MISSING] $($cat.Name): 0 matching columns (counter unavailable on this hardware/driver)" -ForegroundColor Red
        }
    }
}

$presentMonOutput = Join-Path $logFolder "presentmon.csv"
$presentMonStdOutPath = Join-Path $logFolder "presentmon_stdout.log"
$presentMonStdErrPath = Join-Path $logFolder "presentmon_stderr.log"

function Start-PresentMonWithArgs {
    param(
        [string[]]$ArgumentList,
        [string]$ProfileName
    )

    Write-AppLog -Level "INFO" -Message "PresentMon launch profile '$ProfileName': $($ArgumentList -join ' ')"
    $proc = Start-Process -FilePath $PresentMonExe -ArgumentList $ArgumentList -PassThru -WindowStyle Hidden -RedirectStandardOutput $presentMonStdOutPath -RedirectStandardError $presentMonStdErrPath
    Start-Sleep -Seconds 2

    if ($proc.HasExited) {
        Write-AppLog -Level "WARN" -Message "PresentMon profile '$ProfileName' exited early with code $($proc.ExitCode)."
        return $null
    }

    Write-AppLog -Level "INFO" -Message "PresentMon started successfully with profile '$ProfileName' (PID $($proc.Id))."
    return $proc
}

function Get-PresentMonArgumentProfiles {
    param(
        [int]$ProcessId
    )

    $profiles = @()

    if ($ProcessId) {
        $profiles += ,@(
            "--process_id", "$ProcessId",
            "--output_file", $presentMonOutput,
            "--stop_existing_session",
            "--terminate_on_proc_exit",
            "--date_time",
            "--no_console_stats"
        )
    }

    $profiles += ,@(
        "--process_name", "dota2.exe",
        "--process_name", "dota.exe",
        "--output_file", $presentMonOutput,
        "--stop_existing_session",
        "--terminate_on_proc_exit",
        "--date_time",
        "--no_console_stats"
    )
    $profiles += ,@(
        "--process_name", "dota2.exe",
        "--process_name", "dota.exe",
        "--output_file", $presentMonOutput,
        "--stop_existing_session",
        "--date_time"
    )
    $profiles += ,@(
        "--output_file", $presentMonOutput
    )

    return $profiles
}

# Build a comprehensive list of Steam installation locations.
$steamRootCandidates = @(
    "${env:ProgramFiles(x86)}\Steam",
    "C:\Games\Steam",
    "D:\Games\Steam"
) | Where-Object { $_ }

# Also check environment variables and common registry hints.
if ($env:STEAM_IPC_INSTALLDIR) { $steamRootCandidates += $env:STEAM_IPC_INSTALLDIR }
try {
    $regVal = (Get-ItemProperty -Path "HKLM:\SOFTWARE\WOW6432Node\Valve\Steam" -ErrorAction SilentlyContinue).InstallPath
    if ($regVal) { $steamRootCandidates += $regVal }
} catch { /* ignore registry read failures */ }

$steamExe = $null
$dotaExe  = $null

foreach ($root in $steamRootCandidates) {
    $candidateSteam = Join-Path $root "steam.exe"
    if (Test-Path $candidateSteam) {
        $steamExe = $candidateSteam
        # Also check for dota.exe in the common install layout.
        $dotaCandidate = Join-Path $root "steamapps\common\Dota 2\dota.exe"
        if (Test-Path $dotaCandidate) {
            $dotaExe = $dotaCandidate
        }
    }
}

if (-not $steamExe) {
    throw @"
Steam not found at any expected location. Expected at one of:

    $($steamRootCandidates -join "`n    ")

Troubleshooting:
  1. Install Steam to a default location (it is searched automatically).
  2. Set the STEAM_INSTALLDIR environment variable to your Steam directory.
  3. Launch from within the Steam library folder if installed in a custom path.
"@
}

if (-not $dotaExe) {
    throw @"
Dota 2 executable not found at:
    $($steamExe | Split-Path | Join-Path -ChildPath "steamapps\common\Dota 2\dota.exe")

Troubleshooting:
  1. Open Steam and install Dota 2 (App ID 570). It must appear in your library.
  2. After install, verify the game files via Steam: Library > right-click Dota 2 > Properties > Installed Files > Verify.
  3. Ensure Steam is closed before launching this script.
"@
}

# Ensure Steam is running (for Dota authentication)
$steamRunning = Get-Process "Steam" -ErrorAction SilentlyContinue
if (-not $steamRunning) {
    Write-Host "[INFO] Starting Steam (for authentication)..." -ForegroundColor DarkGray
    Start-Process $steamExe | Out-Null
    Start-Sleep -Seconds 3
}

# Launch Dota 2 directly from disk (not through Steam cmdline which has timing issues)
Write-Host "[INFO] Launching Dota 2: $dotaExe" -ForegroundColor DarkGray
Write-AppLog -Level "INFO" -Message "Launching Dota 2: $dotaExe"
$dotaProcess = Start-Process $dotaExe -PassThru
if (-not $dotaProcess) { throw "Start-Process returned null for Dota 2 at $dotaExe" }

Write-Host "[OK] Dota 2 launched (PID $($dotaProcess.Id))" -ForegroundColor Green
Write-AppLog -Level "INFO" -Message "Dota 2 launched with PID $($dotaProcess.Id)"

# Start PresentMon after Dota launches so PID attachment works
$presentMonProfiles = Get-PresentMonArgumentProfiles -ProcessId $dotaProcess.Id
Write-Host "[INFO] Starting PresentMon frame capture..." -ForegroundColor DarkGray
Write-AppLog -Level "INFO" -Message "Starting PresentMon frame capture: $presentMonOutput"
try {
    for ($idx = 0; $idx -lt $presentMonProfiles.Count; $idx++) {
        $profileName = "profile-$($idx + 1)"
        $presentMonProcess = Start-PresentMonWithArgs -ArgumentList $presentMonProfiles[$idx] -ProfileName $profileName
        if ($presentMonProcess) {
            break
        }
    }

    if (-not $presentMonProcess) {
        Write-Host "[WARN] PresentMon failed to stay running. Continuing with PerfMon only." -ForegroundColor Yellow
        Write-Host "[WARN] Check diagnostics: $presentMonStdErrPath" -ForegroundColor Yellow
        Write-AppLog -Level "WARN" -Message "All PresentMon launch profiles exited early. Continuing without frame capture. Diagnostics: $presentMonStdErrPath"
    }
} catch {
    Write-AppLog -Level "ERROR" -Message "Failed to start PresentMon: $($_.Exception.Message)"
    Write-Host "[WARN] PresentMon could not be started. Continuing with PerfMon only." -ForegroundColor Yellow
}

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

if ($presentMonProcess) {
    try {
        if (-not $presentMonProcess.HasExited) {
            [void]$presentMonProcess.WaitForExit(15000)
        }

        if (-not $presentMonProcess.HasExited) {
            Stop-Process -Id $presentMonProcess.Id -Force -ErrorAction SilentlyContinue
            Write-AppLog -Level "WARN" -Message "PresentMon did not exit in time and was force-stopped."
        }
    } catch {
        Write-AppLog -Level "WARN" -Message "PresentMon shutdown warning: $($_.Exception.Message)"
    }
}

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

if (-not (Test-Path $presentMonOutput)) {
    $warningMessage = "PresentMon did not produce presentmon.csv in $logFolder."
    Write-Host "[WARN] $warningMessage" -ForegroundColor Yellow
    Write-AppLog -Level "WARN" -Message $warningMessage
    Write-Host "[WARN] PresentMon diagnostics: $presentMonStdErrPath" -ForegroundColor Yellow
    Write-AppLog -Level "WARN" -Message "PresentMon diagnostics available at: $presentMonStdErrPath"
}
else {
    Write-Host "[OK] Frame telemetry saved: presentmon.csv" -ForegroundColor Green
    Write-AppLog -Level "INFO" -Message "Frame telemetry saved to: $presentMonOutput"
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
