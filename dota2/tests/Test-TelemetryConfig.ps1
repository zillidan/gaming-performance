$ErrorActionPreference = 'Stop'

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$projectRoot = Split-Path -Parent $scriptDir
$xmlPath = Join-Path $projectRoot 'xml\perfmon-dota2-full.xml'

if (-not (Test-Path $xmlPath)) {
    throw "Telemetry config not found: $xmlPath"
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

Write-Host '[PASS] Telemetry config is valid.' -ForegroundColor Green
Write-Host "Counters: $($counters.Count)" -ForegroundColor DarkGray
Write-Host "SamplingFrequency(ms): $samplingFrequencyMs" -ForegroundColor DarkGray
Write-Host "TargetFolder template: $($targetFolderNode.InnerText.Trim())" -ForegroundColor DarkGray
