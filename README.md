# Gaming Performance Telemetry

This repository contains a Windows-native Dota 2 telemetry launcher built around NVIDIA FrameView / PresentMon plus PerfMon and `logman`.

The goal is to capture per-session system telemetry while Dota 2 is running so post-game analysis can identify likely performance bottlenecks affecting high refresh gameplay, including a 240 FPS target.

## What This Does

- Launches Dota 2
- Starts PresentMon frame capture for FPS and frame-drop telemetry
- Starts a PerfMon counter collector for hardware-context telemetry
- Stops the collector when Dota 2 exits
- Saves each session into its own timestamped log folder
- Separates telemetry output from application/runtime logs

NVIDIA's PresentMon binary provides frame-level FPS and drop data. PerfMon and `logman` provide the hardware-context counters that you correlate against those frame drops. The PowerShell launcher orchestrates both collectors and stores them in the same session folder.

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
- PerfMon / `logman` available on the system (included with Windows)
- PresentMon binary — download from [GitHub](https://github.com/NVIDIA/PresentMon/releases) and install it, or set `$env:DOTA2_PRESENTMON_PATH` to its location

## Obtaining PresentMon

Place a PresentMon binary in one of these locations so the launcher finds it automatically:

| Location | Example path |
|---|---|
| Next to the exe/ps1 | `dota2\PresentMon_x64.exe` |
| Under tools/ | `dota2\tools\PresentMon_x64.exe` |
| Standard install | `C:\Program Files\NVIDIA Corporation\FrameView\bin\PresentMon_x64.exe` |

Or override via environment variable:

```powershell
$env:DOTA2_PRESENTMON_PATH = "C:\path\to\PresentMon_x64.exe"
```

The launcher will throw an error at startup if no binary is found.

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

### Steam "Non-Steam Game" Shortcut

Add a Non-Steam Game in Steam with these settings:

| Field | Value |
|---|---|
| **Name** | Gaming Performance Telemetry |
| **Target** | `powershell.exe` |
| **Launch Options** | `-ExecutionPolicy Bypass -NoProfile -File "D:\Projects\gaming-performance\dota2\LaunchDotaWithTelemetry.ps1"` |
| **Start In (Working Directory)** | *leave blank* |

> **Note:** Leave "Start In" blank. The launcher resolves all paths from its own on-disk location — a Working Directory field is unnecessary and can affect child processes like `logman` or PresentMon that inherit it.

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

- `presentmon.csv`
  FPS and frame telemetry from NVIDIA's PresentMon binary for correlation against the PerfMon hardware counters.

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

The PerfMon collector captures 25 counters grouped into six categories:

### CPU
- Total CPU usage (% Processor Time, C3%, D0%, Context Switches/sec)
- Dota 2 process-specific CPU usage
- Background process CPU usage (wildcard — reveals Discord, Riot, Chrome stealing cycles while gaming)

### GPU
- Engine utilization percentage (per GPU/engine)
- **Power draw (Watts)** — detects power-wall throttling / downclocking
- **GPU temperature (°C)** — detects thermal throttling
- **Core clock speed (MHz)** — detects underclocking under load
- **Memory bus bandwidth** — detects VRAM transfer saturation
- Dedicated and shared VRAM usage

### Memory (RAM)
- % Committed Bytes In Use
- Pages/sec for paging pressure (> 20 = RAM exhausted)
- Available MBytes
- Dota 2 Working Set (physical RAM footprint)
- **Dota 2 Private Bytes** — detects true memory allocations and leaks

### Disk I/O
- % Disk Time and queue length per drive
- Read/write throughput (bytes/sec)
- **Per-operation latency ms (Read + Write)** — detects drive saturation even at low throughput

### System Latency
- DPC Latency
- Interrupts/sec (hardware noise indicator)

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
- Launcher includes the required PresentMon runtime path

Run:

```powershell
powershell.exe -ExecutionPolicy Bypass -NoProfile -File .\dota2\tests\Test-TelemetryConfig.ps1
```

### Smoke Test

Runs a short elevated `logman` collection and a PresentMon invocation, and fails unless the expected output files are created.

Run:

```powershell
powershell.exe -ExecutionPolicy Bypass -NoProfile -File .\dota2\tests\SmokeTest-TelemetryOutput.ps1
```

Important:
- This test must be run from an elevated PowerShell session.
- This test also requires NVIDIA FrameView / FrameView SDK or another PresentMon binary to be installed or placed next to the launcher.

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

- FPS drops and frame pacing from `presentmon.csv`
- CPU saturation (total + per-process + background)
- GPU power-wall throttling (Watts hitting limit → downclocking)
- GPU thermal throttling (temperature approaching max → downclocking)
- GPU underclocking under load (core clock dropping during gameplay)
- GPU VRAM transfer saturation (memory bus bandwidth pegged)
- VRAM exhaustion (dedicated/VRAM usage near 100%)
- RAM exhaustion and paging (> 20 Pages/sec)
- Memory leaks (dota2 Private Bytes growing monotonically)
- Disk stalls (per-drive latency spikes, high queue length)
- Per-process disk I/O bottlenecks (dota2 read/write bytes spiking during FPS drops)
- Background process CPU stealing
- Interrupt / DPC latency spikes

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
