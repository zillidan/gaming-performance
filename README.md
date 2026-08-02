# Gaming Performance Telemetry

This repository contains a Windows-native Dota 2 telemetry launcher built around PerfMon and `logman`.

The goal is to capture per-session system telemetry while Dota 2 is running so post-game analysis can identify likely performance bottlenecks affecting high refresh gameplay, including a 240 FPS target.

## What This Does

- Launches Dota 2
- Starts a PerfMon counter collector before the game session
- Stops the collector when Dota 2 exits
- Saves each session into its own timestamped log folder
- Separates telemetry output from application/runtime logs

PerfMon and `logman` do the actual native Windows data collection. The PowerShell launcher only orchestrates session setup, start, stop, and output organization.

## Current Sampling Rate

Telemetry sampling is currently configured to run every 1 second.

Source:
- `dota2/xml/perfmon-dota2-full.xml`

Relevant setting:
- `<SamplingFrequency>1000</SamplingFrequency>`

## Repository Layout

```text
README.md
dota2/
  Dota2Telemetry.exe
  LaunchDotaWithTelemetry.ps1
  Launcher.cs
  logs/
  app-logs/
  tests/
  xml/
    perfmon-dota2-full.xml
```

## Main Files

- `dota2/LaunchDotaWithTelemetry.ps1`
  Main telemetry launcher. Handles elevation, collector creation, Dota launch, stop, and session folder output.

- `dota2/xml/perfmon-dota2-full.xml`
  Counter definition source. The launcher reads counters from this XML and creates a native `logman` collector with an explicit output path.

- `dota2/Launcher.cs`
  Simple C# launcher wrapper for starting the PowerShell telemetry script.

- `dota2/Dota2Telemetry.exe`
  Built launcher executable. This is not committed by default.

## Requirements

- Windows
- Administrator approval via UAC when launching telemetry
- Dota 2 installed locally
- PerfMon / `logman` available on the system

## How To Run

### Easiest

Run:

```text
dota2/Dota2Telemetry.exe
```

### Direct Script

Run:

```powershell
powershell.exe -ExecutionPolicy Bypass -NoProfile -File .\dota2\LaunchDotaWithTelemetry.ps1
```

Notes:
- Accept the UAC prompt when shown.
- The launcher will create a timestamped session folder under `dota2/logs`.
- The script uses native `logman create counter ... -o ...` so output pathing is explicit.

## Output Locations

### Telemetry Data

Per-session telemetry is written under:

```text
dota2/logs/<timestamp>/
```

Expected session contents after a successful run:

- `session.xml`
  Snapshot of the effective collector configuration for that run.

- `counters.txt`
  The flattened counter list extracted from the XML config.

- `telemetry*.csv`
  Actual PerfMon telemetry output.

### Application Logs

Launcher/runtime diagnostics are written under:

```text
dota2/app-logs/
```

Examples:

- `app_YYYY-MM-DD_HHMMSS.log`
- `error_YYYY-MM-DD_HHMMSS.log`

These logs are separate from telemetry data on purpose.

## What The Telemetry Captures

Current counters include:

- Total CPU usage
- Dota 2 process CPU usage
- Thread count and handle count
- GPU engine utilization
- GPU dedicated/shared memory usage
- RAM pressure and available memory
- Pages/sec for paging pressure
- Dota 2 working set
- Disk time, queue length, read/write throughput
- DPC latency
- Interrupts/sec

## Tests

Tests live in:

```text
dota2/tests/
```

### Static Config Test

Validates:

- XML exists
- Counters are present
- No duplicate counters
- `TargetFolder` exists
- Format is CSV
- Sampling frequency is valid

Run:

```powershell
powershell.exe -ExecutionPolicy Bypass -NoProfile -File .\dota2\tests\Test-TelemetryConfig.ps1
```

### Smoke Test

Runs a short elevated native `logman` collection and fails unless a real telemetry output file is created.

Run:

```powershell
powershell.exe -ExecutionPolicy Bypass -NoProfile -File .\dota2\tests\SmokeTest-TelemetryOutput.ps1
```

Important:
- This test must be run from an elevated PowerShell session.

### Combined Runner

Run static test only:

```powershell
powershell.exe -ExecutionPolicy Bypass -NoProfile -File .\dota2\tests\Run-Tests.ps1
```

Run static test plus smoke test:

```powershell
powershell.exe -ExecutionPolicy Bypass -NoProfile -File .\dota2\tests\Run-Tests.ps1 -IncludeSmokeTest
```

## Troubleshooting

### Only `session.xml` appears and no telemetry CSV is present

That means the session config snapshot was written, but the collector did not produce real output where expected.

Check:

- UAC/admin approval was accepted
- The run completed normally
- `dota2/app-logs/` for launcher/runtime diagnostics
- Smoke test result from `dota2/tests/SmokeTest-TelemetryOutput.ps1`

### Access denied from `logman`

The collector requires elevation.

Fix:
- Re-run and accept the UAC prompt

### PowerShell says script execution is disabled

Use:

```powershell
powershell.exe -ExecutionPolicy Bypass -NoProfile -File <script-path>
```

## Interpreting Results

After a good run, the best folder to analyze is the newest session under:

```text
dota2/logs/
```

For bottleneck analysis, provide:

- the full session folder
- the generated `telemetry*.csv`
- `session.xml`
- any relevant `dota2/app-logs/` error log

From that data, the likely bottlenecks that can be analyzed include:

- CPU saturation
- GPU utilization constraints
- VRAM pressure
- RAM exhaustion and paging
- Disk stalls
- interrupt / DPC latency spikes

## Git Notes

Tracked source:

- PowerShell launcher
- XML config
- C# launcher source
- tests
- documentation

Ignored by default:

- telemetry output folders
- app logs
- built executables
- local machine-specific settings

See:

- `.gitignore`
