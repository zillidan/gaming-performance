$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$projectRoot = Split-Path -Parent $scriptDir
$xmlPath = Join-Path $projectRoot 'xml\perfmon-dota2-full.xml'
$launcherPath = Join-Path $projectRoot 'LaunchDotaWithTelemetry.ps1'

if (-not (Test-Path $xmlPath)) {
    throw "Telemetry config not found: $xmlPath"
}

if (-not (Test-Path $launcherPath)) {
    throw "Launcher script not found: $launcherPath"
}

[xml]$config = Get-Content -Path $xmlPath -Raw

$counterNodes = $config.SelectNodes('/DataCollectorSet/DataCollector/DDList/SamplingItem/Counter')
$counters = @($counterNodes | ForEach-Object { $_.InnerText.Trim() } | Where-Object { $_ })
if ($counters.Count -eq 0) {
    throw 'No counters found in telemetry config.'
}

$targetFolderNode = $config.SelectSingleNode('/DataCollectorSet/TargetFolder')
if ($null -eq $targetFolderNode) {
    throw 'TargetFolder node is missing from telemetry config.'
}

$formatNode = $config.SelectSingleNode('/DataCollectorSet/Format')
if ($null -eq $formatNode -or $formatNode.InnerText.Trim().ToLowerInvariant() -ne 'csv') {
    throw 'Telemetry config format must be CSV.'
}

$samplingFrequencyNode = $config.SelectSingleNode('/DataCollectorSet/DataCollector/SamplingFrequency')
if ($null -eq $samplingFrequencyNode) {
    throw 'SamplingFrequency node is missing from telemetry config.'
}

$samplingFrequencyMs = [int]$samplingFrequencyNode.InnerText
if ($samplingFrequencyMs -le 0) {
    throw 'SamplingFrequency must be greater than zero.'
}

$duplicateCounters = $counters | Group-Object | Where-Object { $_.Count -gt 1 }
if ($duplicateCounters) {
    $duplicateNames = $duplicateCounters | ForEach-Object { $_.Name }
    throw ('Duplicate counters found: ' + ($duplicateNames -join ', '))
}

$launcherText = Get-Content -Path $launcherPath -Raw

$requiredLauncherPatterns = @(
    'function\s+Find-PresentMonExe',
    'PresentMon\.exe',
    'presentmon\.csv',
    '--process_name',
    'dota2\.exe',
    '--output_file',
    '--terminate_on_proc_exit',
    'logman create counter .* -c \$counters',
    'PresentMon did not produce presentmon\.csv'
)

foreach ($pattern in $requiredLauncherPatterns) {
    if ($launcherText -notmatch $pattern) {
        throw "Launcher script is missing expected PresentMon integration pattern: $pattern"
    }
}

Write-Host '[PASS] Telemetry config is valid.' -ForegroundColor Green
Write-Host "Counters: $($counters.Count)" -ForegroundColor DarkGray
Write-Host "SamplingFrequency(ms): $samplingFrequencyMs" -ForegroundColor DarkGray
Write-Host "TargetFolder template: $($targetFolderNode.InnerText.Trim())" -ForegroundColor DarkGray
Write-Host '[PASS] Launcher includes PresentMon capture path.' -ForegroundColor Green
