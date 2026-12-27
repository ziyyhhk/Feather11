# Benchmark system for Feather11

This document defines the complete benchmark and measurement system for Feather11: what is measured, how each metric is measured, the GPU-backed testing requirement, the stock Windows 11 vs Feather11 comparison methodology, the gaming compatibility checklist, the results table format, and the acceptance criteria mapping.

It complements `feather/docs/VM-TESTING.md` (idle VM measurement via `Measure-FeatherVM.ps1`) and `feather/docs/BENCHMARKING.md` (offline ISO audit via `Invoke-FeatherAudit.ps1` and `Compare-FeatherReports.ps1`). Those documents cover offline footprint, services, packages and idle RAM/CPU. This document extends the system to gaming workloads (FPS, frame times, loading, disk activity) and to end-to-end compatibility.

## Related procedures

| Document | Scope | Owner |
| --- | --- | --- |
| `VM-TESTING.md` | Idle memory, CPU, boot time, processes, services, startup, footprint in a Windows 11 guest VM | Manual, real hardware VM |
| `BENCHMARKING.md` | Offline ISO/image audit: footprint, services, packages, policies, scheduled tasks | CI (Windows runner) |
| `Measure-FeatherVM.ps1` | Guest VM idle measurement script (memory/CPU/services/processes/startup/disk footprint) | Manual, in-guest |
| `Compare-FeatherReports.ps1` | Offline diff of two audit JSON reports (baseline vs Feather11) | Manual / CI |
| `BENCHMARK-SYSTEM.md` (this file) | Gaming FPS/frame-time, game loading, disk activity, compatibility checklist, results tables, acceptance criteria | Manual, real hardware |

## What is measured

The benchmark system measures two categories:

1. **System-level (idle) metrics** — already covered by `VM-TESTING.md` / `Measure-FeatherVM.ps1`:
   - Available, committed and standby/cache memory at idle
   - CPU average and maximum over a sustained window
   - Boot time (restart to sign-in screen and to first usable desktop)
   - Running processes, running services, startup entries
   - Installed footprint (C: used), pagefile, hiberfile

2. **Gaming / client metrics** — defined in this document:
   - Average FPS
   - 1% low FPS
   - Frame-time consistency (percentiles: 0.1% low, 99th percentile, stutter count)
   - CPU utilization (overall and per-process / background activity)
   - GPU utilization
   - RAM usage during gameplay
   - Background CPU activity (non-game processes during play)
   - Boot time
   - Game loading time (launcher -> main menu / in-game)
   - Disk activity during load and play

## How to measure each metric

### Gaming metrics (require a real, physical GPU)

| Metric | Tool | Methodology | Sample duration | Warmup | Repetitions |
| --- | --- | --- | --- | --- | --- |
| Average FPS | PresentMon, CapFrameX, or Steam in-game FPS counter; FRAPS/OCAT as alternatives | Record `fps` over a fixed, repeatable gameplay segment (same save, same camera path, same settings). Prefer a built-in benchmark if the game ships one; otherwise script a deterministic route. | Minimum 2 minutes of steady gameplay per run | 60 seconds of gameplay before the measured segment to let shaders compile and clocks settle | 3 runs per image; report median |
| 1% low FPS | PresentMon / CapFrameX / OCAT | 1st percentile of per-frame FPS over the measured segment | Same as average FPS | Same as average FPS | 3 runs per image; report median |
| Frame-time consistency | PresentMon / CapFrameX | Frame-time (ms) percentiles: 0.1% low, 99th percentile; frame-time variance; stutter count (frames above a threshold, e.g. > 16.67 ms at 60 Hz target) | Same as average FPS | Same as average FPS | 3 runs per image; report median + range |
| CPU utilization (overall) | `Get-Counter '\Processor(_Total)\% Processor Time'` + Task Manager/Resource Monitor | Sampled every 5 s over the measured gameplay segment | Same as gameplay segment | None beyond game warmup | 3 runs per image |
| GPU utilization | `Get-Counter '\GPU Engine(*)\Utilization Percentage'` (English counters) or GPU vendor telemetry (NVIDIA/AMD/Intel) | Per-engine utilization averaged over the segment; report peak and average | Same as gameplay segment | None | 3 runs per image |
| RAM usage during play | `Get-Counter '\Memory\Committed Bytes'`, `'\Memory\Available MBytes'` + `Get-Process` working set for the game process | Sampled every 5 s; report average and peak committed/available and the game process working-set peak | Same as gameplay segment | None | 3 runs per image |
| Background CPU activity | `Get-Process` CPU time per process, sampled before and during play; identify top non-game consumers | Delta of CPU seconds for each process during the segment; report top 5 background processes by CPU time | Same as gameplay segment | None | 3 runs per image |
| Game loading time | Stopwatch + in-game timestamps, or PresentMon frame-time trace from launcher start to main menu | Time from launching the game executable to "press any button / main menu ready", and separately to first in-game frame | Per load | Cold boot of the game each time | 3 loads per image; report median |
| Disk activity | `Get-Counter '\PhysicalDisk(*)\Disk Bytes/sec'`, `'\PhysicalDisk(*)\Disk Reads/sec'`, `'\PhysicalDisk(*)\Disk Writes/sec'`, Disk active time | Sampled every 1 s during loading and during play; report peak MB/s and average active time % | Loading segment + play segment | None | 3 runs per image |

### System-level metrics (from VM-TESTING.md)

- Idle memory/CPU: `Measure-FeatherVM.ps1`, 10 min warmup + 10 min sampling every 5 s.
- Boot time: stopwatch on restart, median of 3, cross-checked with Windows boot event ID 100.
- See `feather/docs/VM-TESTING.md` sections 5-8 for the full settling and sampling procedure.

### Required gaming setup

- Real, discrete GPU with vendor drivers installed (NVIDIA, AMD or Intel Arc). A Microsoft Basic Display Adapter / software rendering (WARP, llvmpipe, Remote Desktop) is **not** sufficient for any FPS claim.
- Fixed display resolution and refresh rate (e.g. 1920x1080 @ 60 Hz or the panel's native), same for both images.
- Fixed in-game graphics preset (same quality settings, same resolution scale, same frame cap / V-Sync state) for both images.
- Game installed from the same source, same version, same settings, same save/profile state where applicable.
- No background downloads, Windows Update, or antivirus scans during the measured segment.
- Measurements taken on the same physical machine, same OS build, same driver version.

## GPU-backed testing requirement

**FPS, 1% low FPS, frame-time consistency and GPU utilization are GPU-backed measurements.** They require a real physical GPU driving a real display.

- If the test machine has no discrete GPU and relies on a Microsoft Basic Display Adapter or software rendering, the FPS-related metrics are marked **NOT TESTED**. Software-rendered frame rates do not represent real-world gaming performance and must not appear in a results table as measured values.
- GitHub Actions runners (`windows-2025`) have no GPU and cannot run a nested interactive Windows desktop VM. CI cannot produce FPS, frame-time, GPU utilization or game-loading numbers.

Marking convention for results tables:

| Status | Meaning |
| --- | --- |
| `<number>` | Measured on real hardware, copied from the JSON report |
| `NOT TESTED - GPU` | Requires a real GPU; no GPU available in this environment |
| `NOT TESTED - CI` | Cannot be measured on GitHub Actions (no nested VM / no GPU) |
| `n/a` | Not applicable to this image/profile |
| blank cell | Not measured (do not interpret as zero) |

A number appears in a results table only when it was copied from a JSON report produced by a real run. Never estimate, interpolate, or fill a cell from memory.

## Stock Windows 11 vs Feather11 comparison methodology

To make a valid comparison, both images must be identical in every respect except the Feather11 profile being tested:

| Requirement | Value |
| --- | --- |
| Source ISO | One official Windows 11 ISO for everything; record edition, language, architecture, build, SHA-256. Windows 11 Pro x64 English is the default test target. |
| Builder version | Same builder version for baseline and Feather11. |
| Feather11 profile | Balanced or Low-RAM (specified per table). |
| Baseline | Stock Windows 11 (unmodified) installed from the same source ISO, OR Tiny11 baseline built with the Tiny11 preset of the same builder version. |
| Hardware / VM | Same physical host or same VM settings: same vCPU count (fixed), same RAM (fixed, no dynamic memory), same disk size/type, same hypervisor, same firmware (UEFI), same display resolution. |
| GPU | Same physical GPU and same driver version for both images (gaming tests). |
| Guest tools | None beyond inbox drivers; do not install VMware Tools / VirtualBox Guest Additions in only one VM. |
| Network | Connected but idle during measurement; no downloads or updates running. |
| Power plan | Default, same for both; host not on battery where avoidable. |
| Run order | Interleave runs on the same day (Stock, Feather11, Stock, Feather11) to reduce host drift. |
| Script version | Same `Measure-FeatherVM.ps1` version and same parameters for both images. |
| Localization | English performance counter names required; a localized image is not supported. |

Different source builds, app versions, RAM settings, hypervisors, GPU drivers, or graphics presets invalidate the comparison.

## Gaming compatibility test checklist

Run this checklist on Feather11 (and the stock Windows 11 baseline for comparison). Mark each item as Pass / Fail / NOT TESTED. A "Fail" must be reproduced and documented before it blocks a release claim.

### Launchers

| Launcher | Install | Login | Launch a game | Play session | Notes |
| --- | --- | --- | --- | --- | --- |
| Steam | | | | | |
| Epic Games Store | | | | | |
| GOG Galaxy | | | | | |
| Battle.net | | | | | |
| Riot Client | | | | | |
| EA app | | | | | |

### Anti-cheat

| Anti-cheat | Game | Install | Launch | Play | Notes |
| --- | --- | --- | --- | --- | --- |
| Easy Anti-Cheat (EAC) | e.g. Apex Legends / Fortnite | | | | |
| BattlEye | e.g. Rainbow Six Siege / PUBG | | | | |
| Riot Vanguard | e.g. Valorant | | | | Requires Secure Boot + TPM in most configurations |
| Ricochet | e.g. Call of Duty | | | | |

### Popular games (representative sample)

| Game | Install | Launch | Main menu | In-game 15 min | FPS measured | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| Apex Legends | | | | | | |
| Fortnite | | | | | | |
| Call of Duty (Warzone / MW) | | | | | | |
| Valorant | | | | | | |
| Rainbow Six Siege | | | | | | |
| PUBG | | | | | | |
| Cyberpunk 2077 | | | | | | |
| Baldur's Gate 3 | | | | | | |
| Minecraft | | | | | | |
| League of Legends | | | | | | |

Add or substitute titles based on the target audience; record the exact build/version of each game tested.

### Controller types

| Controller | Connection | Detected | Works in-game | Notes |
| --- | --- | --- | --- | --- |
| Xbox controller | USB | | | |
| Xbox controller | Bluetooth | | | |
| PlayStation DualShock 4 | USB / Bluetooth | | | |
| PlayStation DualSense | USB / Bluetooth | | | |
| Generic XInput gamepad | USB | | | |
| Generic DirectInput gamepad | USB | | | |

### Additional compatibility checks

- Audio output and input (microphone) work in-game.
- Game overlays (Steam, Discord, NVIDIA/AMD overlay) load if enabled.
- Alt-Tab out of and back into fullscreen games works.
- Sleep/resume: game resumes after system sleep (where the game supports it).
- Second monitor behavior (if applicable).
- Game captures/screenshots save correctly.

## Results table format

All results tables follow the same rules as `VM-TESTING.md` section 9: fill cells only with values copied from JSON reports; never invent a measurement; a blank cell means "not measured", not "zero".

### Run record

| Field | Value |
| --- | --- |
| Date and host | |
| Physical host / VM | |
| Hypervisor and version | |
| GPU model and driver version | |
| Display resolution and refresh rate | |
| VM RAM setting | 4096 MB or 8192 MB |
| Feather11 profile | Balanced or Low-RAM |
| Source ISO build and SHA-256 | |
| Stock Windows 11 ISO SHA-256 | |
| Feather11 ISO SHA-256 | |
| Builder app version | |
| Measure-FeatherVM.ps1 version and report files | |
| Game versions tested | |

### Gaming comparison table (per game, per profile, per RAM setting)

| Metric | Stock Windows 11 | Feather11 | Delta | Status / Notes |
| --- | --- | --- | --- | --- |
| Average FPS | | | | |
| 1% low FPS | | | | |
| 0.1% low FPS | | | | |
| 99th percentile frame time (ms) | | | | |
| Frame-time variance / stutter count | | | | |
| CPU average during play (%) | | | | |
| CPU peak during play (%) | | | | |
| GPU average utilization (%) | | | | |
| GPU peak utilization (%) | | | | |
| RAM average committed (MB) | | | | |
| RAM peak committed (MB) | | | | |
| Game process working-set peak (MB) | | | | |
| Background CPU top process (name) | | | | |
| Background CPU top process (CPU s) | | | | |
| Game load to main menu (s) | | | | |
| Game load to first in-game frame (s) | | | | |
| Disk peak MB/s (load) | | | | |
| Disk active time % (play) | | | | |

Duplicate the table for each game, each profile (Balanced / Low-RAM), and each RAM setting (4096 / 8192 MB). A blank cell means "not measured", not "zero". Mark GPU-dependent rows as `NOT TESTED - GPU` when no real GPU is available.

### System-level comparison table

See `VM-TESTING.md` section 9 (available/committed/standby memory, CPU average/max, boot time, processes, services, startup, footprint, pagefile, hiberfile). Report side by side for stock Windows 11 vs Feather11.

## Acceptance criteria mapping

An acceptance criterion is met only when the corresponding cell in a results table contains a measured value (not `NOT TESTED`, not blank) and the value satisfies the criterion.

| Acceptance criterion | Metric | Source report | Pass condition |
| --- | --- | --- | --- |
| AC-1: Idle RAM not higher than stock | Available memory at idle (MB) | `Measure-FeatherVM.ps1` JSON `summary.availableMB` | Feather11 >= stock (within run-to-run spread) |
| AC-2: Idle commit not higher than stock | Committed memory at idle (MB) | `Measure-FeatherVM.ps1` JSON `summary.committedMB` | Feather11 <= stock |
| AC-3: Idle CPU not higher than stock | CPU average 10 min (%) | `Measure-FeatherVM.ps1` JSON `summary.cpuPercent` | Feather11 <= stock |
| AC-4: Boot time not slower than stock | Boot time median of 3 (s) | Stopwatch + boot event ID 100 | Feather11 <= stock |
| AC-5: Installed footprint not larger than stock | C: used after settling (GB) | `Measure-FeatherVM.ps1` JSON `summary.systemDriveC.usedBytes` | Feather11 <= stock |
| AC-6: Average FPS not lower than stock | Average FPS | PresentMon / CapFrameX JSON | Feather11 >= stock (within run-to-run spread) |
| AC-7: 1% low FPS not lower than stock | 1% low FPS | PresentMon / CapFrameX JSON | Feather11 >= stock |
| AC-8: Frame-time consistency not worse than stock | 99th pct frame time (ms), stutter count | PresentMon / CapFrameX JSON | Feather11 <= stock / not increased |
| AC-9: Game load time not slower than stock | Load to main menu (s) | Stopwatch / PresentMon trace | Feather11 <= stock |
| AC-10: Launcher compatibility | Each launcher in checklist | Compatibility checklist | Pass |
| AC-11: Anti-cheat compatibility | Each anti-cheat/game in checklist | Compatibility checklist | Pass |
| AC-12: Controller compatibility | Each controller in checklist | Compatibility checklist | Pass |

Run-to-run spread: report the spread between repeated runs (median of 3). If the spread overlaps the stock value, treat the result as "equivalent", not a regression or improvement, unless the spread is small and the direction is consistent.

## Review of Measure-FeatherVM.ps1

`feather/scripts/Measure-FeatherVM.ps1` (v1.0.0) is a solid, read-only idle measurement script. It correctly:
- fails fast when required counters are unavailable,
- writes nothing on failure (no partial reports),
- validates VM hardware assumptions (vCPU, RAM, disk, firmware),
- records startup entries, pagefile, hiberfile and disk footprint,
- emits a schema-versioned JSON report with raw samples and summary statistics.

Suggested improvements to extend it toward the benchmark system in this document:

1. **Add disk-activity counters.** Sample `\PhysicalDisk(*)\Disk Bytes/sec`, `\PhysicalDisk(*)\Disk Reads/sec`, `\PhysicalDisk(*)\Disk Writes/sec`, `\PhysicalDisk(*)\Current Disk Queue Length` and `\PhysicalDisk(*)\% Disk Time` during the window, and report average/peak in `summary.disk`. Currently only static footprint is measured.
2. **Add GPU utilization counters.** Sample `\GPU Engine(*)\Utilization Percentage` (and `\GPU Adapter RAM(*)` if present) and report average/peak GPU utilization per engine in `summary.gpu`. FPS claims require this on a real GPU; absent counters should produce `null` plus a warning rather than failing the run.
3. **Add per-process CPU attribution.** Capture `Get-Process` CPU seconds (TotalProcessorTime) at the start and end of the sample window, compute per-process delta CPU time, and report the top background consumers by CPU time in `summary.backgroundProcesses`. This supports the "background CPU activity" metric.
4. **Capture game-process working set.** Record `Get-Process` WorkingSet / PrivateMemorySize for a configurable process name pattern (e.g. the game executable) at each sample and report average/peak.
5. **Make counter paths localizable or add a `--culture English` guard.** The script requires English counter names. Add an explicit early failure with a clear message when the counter probe returns localized names, and optionally accept custom counter path suffixes via parameters.
6. **Add an optional output of per-sample CSV** alongside JSON for ingestion into charting / comparison tooling (PresentMon/CapFrameX already emit CSV/JSON; aligning the timestamp format simplifies merging).
7. **Add a schema version bump and `reportKind` extension** to distinguish idle reports from gaming reports when both are stored in the same results directory.

None of these changes alter the read-only, fail-clean design; they only add optional sample series and summary fields. Implement them incrementally behind parameters so existing idle runs are unaffected.

## NOT TESTED in GitHub Actions

GitHub Actions runs on ephemeral `windows-2025` runners. They cannot boot a nested interactive Windows desktop VM, and they have no GPU. Therefore CI **never** produces these numbers:

- Average FPS, 1% low FPS, frame-time consistency, GPU utilization (require a real GPU + real display)
- Game loading time, disk activity during play (require a booted desktop)
- Idle RAM/CPU/boot time from a settled Windows desktop (covered by `VM-TESTING.md`)
- Any gaming compatibility checklist item (launchers, anti-cheat, controllers)

CI runs unit tests and offline build/package checks only (`Invoke-FeatherAudit.ps1` + `Compare-FeatherReports.ps1`). A green CI run does **not** mean Feather11 is faster or lighter in games. Gaming and desktop-performance claims require a filled results table from real hardware runs done with this procedure.

## Reporting checklist

Attach or link:

- Every JSON report, one per run, unedited (idle reports from `Measure-FeatherVM.ps1`, gaming FPS/frame-time reports from PresentMon/CapFrameX/OCAT).
- ISO SHA-256 values and the builder version.
- VM configuration record (Hyper-V settings, `.vmx`, `.vbox`) and host details.
- GPU model and driver version, display resolution/refresh rate.
- Game versions and settings used.
- The completed compatibility checklist (Pass/Fail/NOT TESTED per item).
- Any deviation from this procedure (pending update, scan running, different RAM, no GPU).

Sanitize hostnames and user names in copies before publishing, never in the originals you keep.
