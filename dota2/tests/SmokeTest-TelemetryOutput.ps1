$ErrorActionPreference = 'Stop'

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not (Test-IsAdministrator)) {
    throw 'Smoke test must be run from an elevated PowerShell session.'
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
$projectRoot = Split-Path -Parent $scriptDir
$xmlPath = Join-Path $projectRoot 'xml\perfmon-dota2-full.xml'
$logsRoot = Join-Path $projectRoot 'logs\smoke-tests'
$sessionDir = Join-Path $logsRoot (Get-Date -Format 'yyyy-MM-dd_HHmmss')
$counterListPath = Join-Path $sessionDir 'counters.txt'
$outputBasePath = Join-Path $sessionDir 'telemetry'
$collectorName = 'Dota2SmokeTest_{0}' -f (Get-Random -Minimum 100000 -Maximum 999999)

if (-not (Test-Path $xmlPath)) {
    throw "Telemetry config not found: $xmlPath"
}

New-Item -ItemType Directory -Force -Path $sessionDir | Out-Null

try {
    [xml]$config = Get-Content -Path $xmlPath -Raw

    $counterNodes = $config.SelectNodes('/DataCollectorSet/DataCollector/DDList/SamplingItem/Counter')
    $counters = @($counterNodes | ForEach-Object { $_.InnerText.Trim() } | Where-Object { $_ })
    if ($counters.Count -eq 0) {
        throw 'No counters found in telemetry config.'
    }

    $samplingFrequencyNode = $config.SelectSingleNode('/DataCollectorSet/DataCollector/SamplingFrequency')
    $samplingFrequencyMs = 10000
    if ($samplingFrequencyNode -and $samplingFrequencyNode.InnerText) {
        $samplingFrequencyMs = [int]$samplingFrequencyNode.InnerText
    }

    $sampleInterval = [TimeSpan]::FromMilliseconds($samplingFrequencyMs)
    if ($sampleInterval.TotalSeconds -lt 1) {
        $sampleInterval = [TimeSpan]::FromSeconds(1)
    }
    $sampleIntervalArg = '{0:00}:{1:00}:{2:00}' -f [int]$sampleInterval.TotalHours, $sampleInterval.Minutes, $sampleInterval.Seconds

    Set-Content -Path $counterListPath -Value $counters -Encoding UTF8

    $createOutput = & logman create counter $collectorName -cf $counterListPath -f csv -si $sampleIntervalArg -o $outputBasePath -ow 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) {
        throw "logman create counter failed: $($createOutput.Trim())"
    }

    $startOutput = & logman start $collectorName 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) {
        throw "logman start failed: $($startOutput.Trim())"
    }

    Start-Sleep -Seconds 12

    $stopOutput = & logman stop $collectorName 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) {
        throw "logman stop failed: $($stopOutput.Trim())"
    }

    Start-Sleep -Seconds 5

    $telemetryFiles = Get-ChildItem -Path $sessionDir -File | Where-Object { $_.Name -like 'telemetry*' }
    if (-not $telemetryFiles) {
        throw "No telemetry output file was produced in $sessionDir"
    }

    Write-Host '[PASS] Smoke test produced telemetry output.' -ForegroundColor Green
    foreach ($file in $telemetryFiles) {
        Write-Host ("{0} ({1} bytes)" -f $file.FullName, $file.Length) -ForegroundColor DarkGray
    }
}
finally {
    & logman stop $collectorName 2>&1 | Out-Null
    & logman delete $collectorName 2>&1 | Out-Null
}
