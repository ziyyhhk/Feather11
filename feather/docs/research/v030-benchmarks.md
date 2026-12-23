# v0.3.0 benchmark and QA test plan

| Field | Value |
| --- | --- |
| Project | Feather11 (Windows 11 image builder, fork of Tiny11 Builder) |
| Version | v0.3.0 |
| Branch | `feather11-v0.3.0-optimization` |
| Owner (role) | Benchmark and QA Engineer |
| Date | 2026-12-23 |
| Companion documents | [`VM-TESTING.md`](../VM-TESTING.md), [`VM-MATRIX.md`](../VM-MATRIX.md), [`RAM-BENCHMARKS.md`](../RAM-BENCHMARKS.md), [`LOW-RAM-REPORT.md`](../LOW-RAM-REPORT.md), [`BENCHMARKING.md`](../BENCHMARKING.md) |
| Measurement script | [`feather/scripts/Measure-FeatherVM.ps1`](../../scripts/Measure-FeatherVM.ps1) (tool 1.0.0, report schema 1) |
| Method | Documentation only: the v0.3.0 test brief supplied to the QA role, plus the companion documents and the measurement script. No build, no VM and no measurement was run. |
| Status | **Plan only.** No level has been executed for v0.3.0. Every result cell in this document is `NOT TESTED`. |

## 1. Scope and rules

The v0.3.0 brief defines eight test levels, from "is the ISO intact" to
"what is the frame rate on a physical GPU". This document defines, for each
level, what it proves, what it does not prove, the evidence it must produce,
how to automate it in the cloud, and where it can run.

Rules that apply to every level:

- Each level proves only itself. A green Level 2 says nothing about Level 4, and
  a passing Level 8 does not excuse a failed Level 3.
- A number appears only when it was copied from a JSON report, PresentMon CSV
  or log of a real run on the recorded environment, as `VM-TESTING.md` requires.
- Nothing in this document is a result. Statuses start at `NOT TESTED` and move
  only when evidence exists.
- The same rules apply to stock Windows 11 and Feather11 (section 5).

## 2. Status vocabulary

| Status | Meaning | Required to set it |
| --- | --- | --- |
| `PASS` | The level's criterion was met. | Evidence exists and a human reviewed it. |
| `FAIL` | The level ran and the criterion was not met. | Evidence exists and a human reviewed it. The failure is kept, not retried away. |
| `BLOCKED` | The level cannot run in the available environment. | A recorded reason: no GPU host, no nested virtualization, job timeout, no hardware-bypass media, no interactive desktop. |
| `NOT TESTED` | No run has been done. | Nothing; this is the default for every cell. |

`BLOCKED` is not `FAIL`: nothing was proven wrong, the test could not run.
`NOT TESTED` is not `PASS`: absence of evidence is never success. A level with
partial evidence (for example, screenshots but no measurement JSON) is
`NOT TESTED` with the missing artifacts listed, not `PASS`.

## 3. Level overview

| Level | Name | Primary environment | Hosted runner today | v0.3.0 status |
| --- | --- | --- | --- | --- |
| 1 | ISO integrity and bootloader | GitHub-hosted runner | **Yes** (no VM needed) | `NOT TESTED` |
| 2 | Installer boot | KVM cloud VM | Experimental (QEMU TCG, slow) | `NOT TESTED` |
| 3 | Complete installation | KVM cloud VM | No | `NOT TESTED` |
| 4 | First desktop boot | KVM cloud VM | No | `NOT TESTED` |
| 5 | Guest measurements and screenshots | KVM cloud VM | No | `NOT TESTED` |
| 6 | Update, security, privacy and application checks | KVM cloud VM | No | `NOT TESTED` |
| 7 | Gaming compatibility | GPU host | No | `NOT TESTED` |
| 8 | Physical GPU and FPS | GPU host | No | `BLOCKED` (no GPU host) |

Existing harness mapping: Level 1 is covered by the build/audit workflows
(`Invoke-FeatherAudit.ps1`); Levels 2-5 are the domain of
`Invoke-FeatherVmMatrix.ps1` and `Measure-FeatherVM.ps1`; Levels 6-8 have no
harness yet.

## 4. Levels 1-8

### Level 1 - ISO integrity and bootloader

| Field | Value |
| --- | --- |
| Proves | The ISO file is intact and matches the build record (size, SHA-256); it mounts read-only; the UEFI boot image (`efi\microsoft\boot\efisys.bin`), `bootmgr`, `boot\etfsboot.com`, `sources\boot.wim` and `sources\install.wim` are present; DISM and `feather-wiminfo` read the expected edition, architecture and build; the image applies offline. |
| Does not prove | That setup boots; that Windows installs; that the installed system reaches a desktop; anything about RAM, CPU, drives or games. |
| Required evidence | `iso.sha256.txt`, `iso-size.txt`, `wiminfo-dism.txt`, `wiminfo-feather.json`, `bootfiles.txt`, `benchmark.json` from `Invoke-FeatherAudit.ps1`, build summary JSON. |
| Cloud automation | GitHub-hosted `windows-2025` runner: `Get-FileHash`, `Mount-DiskImage`, `dism /Get-WimInfo`, boot-file existence checks, `feather-wiminfo`, offline apply + audit. No VM, no QEMU. Run it for the stock ISO as well so the edition/build comparison is recorded. |
| Expected environment | GitHub-hosted runner (QEMU not involved). |
| Current status | `NOT TESTED` for v0.3.0. This is the only level that can complete on a hosted runner today. |

### Level 2 - Installer boot

| Field | Value |
| --- | --- |
| Proves | Under the recorded firmware, RAM and vCPU, the ISO boots into Windows Setup (WinPE) and shows the setup UI; the UEFI boot path works; no boot-critical driver is missing for the VM's disk, input and display. |
| Does not prove | That installation completes, that OOBE runs, that a desktop appears, or any performance claim. Reaching the setup screen proves only that setup started. |
| Required evidence | Console screenshots (one per stage: boot logo, setup loading, language screen, "Install now"), serial/EMS console log, `vm-matrix.json` samples (VM state, heartbeat, screenshot list), VM configuration record, ISO SHA-256. |
| Cloud automation | KVM cloud VM: QEMU/KVM with UEFI (OVMF), vTPM (swtpm), 4 vCPU, 4 or 8 GB, 64 GB disk, ISO on CD-ROM, `-display none`, screenshots via QMP `screendump`, console via `-serial file:console.log`. On GitHub-hosted QEMU TCG the same command line without KVM acceleration is a slow smoke test only, with a multi-hour timeout. |
| Expected environment | KVM cloud VM (primary); GitHub-hosted QEMU TCG (experimental). |
| Current status | `NOT TESTED`. |

```text
# Illustrative only; OVMF_CODE.fd, OVMF_VARS.fd and a running swtpm socket are required.
qemu-system-x86_64 -accel kvm -m 4096 -smp 4 \
  -drive if=pflash,format=raw,readonly=on,file=OVMF_CODE.fd \
  -drive if=pflash,format=raw,file=OVMF_VARS.fd \
  -chardev socket,id=chrtpm,path=/tmp/swtpm.sock \
  -tpmdev emulator,id=tpm0,chardev=chrtpm -device tpm-tis,tpmdev=tpm0 \
  -drive file=disk.qcow2,format=qcow2 \
  -drive file=Feather11.iso,media=cdrom,readonly=on \
  -boot order=d -display none -serial file:console.log \
  -qmp unix:qmp.sock,server,nowait
# Hosted QEMU TCG: replace -accel kvm with -accel tcg. Expect it to be far slower.
```

### Level 3 - Complete installation

| Field | Value |
| --- | --- |
| Proves | Setup can partition the disk, apply the image and complete OOBE with a local account, then hand off to the first desktop. No missing driver blocks disk, input or network in the recorded VM configuration. |
| Does not prove | Boot time, idle memory or CPU, application compatibility, gaming, or anything about physical hardware. A completed install is not a measurement. |
| Required evidence | `autounattend.xml` (or the exact operator steps), Panther logs (`setupact.log`, `setuperr.log`), screenshots at partition selection, OOBE and first desktop, `Get-Volume` output for C:, `vm-matrix.json`, run record, VM configuration file. |
| Cloud automation | KVM cloud VM: unattended answer file on a secondary ISO/floppy; completion detected by a serial marker or by WinRM over an inbox NIC (no virtio guest tools, per `VM-TESTING.md`); `screendump` captures; keep the disk image for Level 4. |
| Expected environment | KVM cloud VM. QEMU TCG is expected to exceed practical job timeouts. |
| Current status | `NOT TESTED`. |

### Level 4 - First desktop boot

| Field | Value |
| --- | --- |
| Proves | The installed disk boots after restart to a usable desktop; `explorer.exe` and the shell run; boot time can be measured by the `VM-TESTING.md` method (stopwatch at sign-in and at first usable desktop, cross-checked with Diagnostics-Performance event 100). |
| Does not prove | Idle memory or CPU claims (that is Level 5), application compatibility, gaming, or that the desktop is fast. |
| Required evidence | Desktop PNG reviewed by a human, boot stopwatch CSV (3 restarts per image), event 100 XML, `Measure-FeatherVM.ps1` JSON (`parameters.lastBootTime`, `parameters.uptimeSecondsAtStart`), `vm-matrix.json` with its explicit `NOT CLAIMED` markers. |
| Cloud automation | KVM cloud VM: `shutdown /r /t 0` through the guest channel, poll `screendump` until the desktop appears, export the boot event, repeat 3 times. |
| Expected environment | KVM cloud VM. |
| Current status | `NOT TESTED`. |

### Level 5 - Guest measurements and screenshots

| Field | Value |
| --- | --- |
| Proves | On a settled desktop, idle memory (available, committed, standby/cache), CPU average and maximum over 10 minutes, process/service/startup counts, C: footprint, pagefile and hiberfile can be sampled with `Measure-FeatherVM.ps1`; stock Windows 11 and Feather11 can be measured with identical settings. |
| Does not prove | That lower numbers mean a better product (composition must be read), gaming, physical GPU behavior, or that clearing a cache is a saving. |
| Required evidence | Two or more JSON reports per image per RAM size, screenshots of Task Manager (Memory and Processes), Explorer C: properties, Settings About, `feather-memreport compare` output, host record, VM settings record. |
| Cloud automation | KVM cloud VM with guest credentials (WinRM over an inbox NIC or equivalent); run elevated, copy the JSON out, capture 1024x768 screenshots for readability. The existing `Invoke-FeatherVmMatrix.ps1` already automates this on a self-hosted Hyper-V host. |
| Expected environment | KVM cloud VM; self-hosted Hyper-V host (existing harness). |
| Current status | `NOT TESTED`. |

### Level 6 - Update, security, privacy and application checks

| Field | Value |
| --- | --- |
| Proves | Windows Update still functions (updates install, restart works); Defender is present, can update signatures and complete a quick scan; the documented privacy policies hold in the running guest; core applications launch. |
| Does not prove | Performance claims, gaming, or that every application works. Policies in the registry do not prove telemetry is zero on the wire; only the recorded values are checked. |
| Required evidence | Update history (`Get-WindowsUpdateLog`, `Get-HotFix`), `Get-MpComputerStatus` JSON, quick-scan result, exported policy values (telemetry, activity feed, clipboard, Delivery Optimization, web search, Edge, Copilot, Widgets), app smoke-test CSV with exit codes (Settings, Explorer, Notepad, Edge/WebView2, Store if kept, audio, network), screenshots. |
| Cloud automation | KVM cloud VM with NAT networking; long-running job; smoke test script that records every exit code, including failures. |
| Expected environment | KVM cloud VM. |
| Current status | `NOT TESTED`. |

### Level 7 - Gaming compatibility

| Field | Value |
| --- | --- |
| Proves | The gaming stack (Xbox services if kept) and the DirectX runtime work; named games install and launch; the GPU renderer exposed to the guest is recorded. |
| Does not prove | FPS on physical hardware (Level 8), other GPUs, or other games. Under software rendering (WARP) it proves compatibility only, never performance. |
| Required evidence | DXDiag text, GPU renderer string, game install and launch logs, screenshots, PresentMon capture only when the GPU is accelerated. |
| Cloud automation | GPU host (bare metal or KVM with VFIO passthrough): scripted game launch with log collection. In a GPU-less VM only launch/compatibility under WARP, clearly labelled. |
| Expected environment | GPU host (accelerated); KVM cloud VM (launch/compatibility only). |
| Current status | `NOT TESTED`. The accelerated portion is `BLOCKED` without a GPU host. |

### Level 8 - Physical GPU and FPS

| Field | Value |
| --- | --- |
| Proves | Measured FPS and frame times for named games at named settings on a named GPU and driver. |
| Does not prove | Other games, GPUs, drivers, resolutions or thermal states; it does not prove general system quality either. |
| Required evidence | PresentMon CSV and summary JSON, game settings file, GPU model and driver version, resolution, 3 runs per game, screenshots. |
| Cloud automation | GPU host only: scripted benchmark loop plus PresentMon. No cloud runner without a GPU can produce this evidence. |
| Expected environment | GPU host. |
| Current status | `BLOCKED`: no GPU host with a physical GPU is available in this environment. |

## 5. Stock Windows 11 vs Feather11 equivalence rules

Every comparison (Levels 2-8) must hold these constant for stock Windows 11
and Feather11. Anything that differs is written in the run record with the
direction it could bias the result.

| Dimension | Rule |
| --- | --- |
| Source media and build | Same official Windows 11 ISO, same build and UBR, for both images. Different builds invalidate the comparison. |
| Edition | Same edition (Windows 11 Pro by default), same language and architecture. |
| Hypervisor | Same hypervisor and exact version for both. Never compare across hypervisors. |
| Firmware | Same UEFI state, Secure Boot state and vTPM presence. |
| RAM | Same fixed RAM for both: 4096 MB, or 8192 MB in the second comparison. Dynamic memory disabled. |
| vCPU | Same count (4), fixed. |
| Disk | Same 64 GB virtual disk, same controller type and size. |
| Display | Same resolution (default 1024x768) and single monitor. |
| Network | Same adapter model and connectivity; connected but idle during measurement. |
| Guest tools | Same state for both: none beyond inbox drivers. |
| Update state | Both fully updated until a check reports no updates, with the same restart count. Record the KB list. |
| Measurement delay | Same settle time (10 minutes idle) and the same warmup (600 s) before sampling. |
| Apps | Same installed software: only what the image contains plus the measurement script. No debloat tools, no extra apps, no background utilities. |
| Account and power plan | Same local account name and type, same power plan, same session state (console signed in, not locked, no RDP). |
| Run order and date | Same day when possible, interleaved (stock, Feather11, stock, Feather11) to reduce drift from host updates or load. |

A run with an undisclosed difference is invalid, not "approximately
comparable". If a difference is unavoidable (for example, an update landed
between runs), it is recorded and the comparison is labelled as such.

## 6. Guest measurement schema

The schema is the JSON written by `Measure-FeatherVM.ps1` 1.0.0
(`schemaVersion` 1). The report is the evidence; nothing is transcribed from the
console.

### 6.1 Report fields

| Field | Unit | Meaning |
| --- | --- | --- |
| `schemaVersion` | integer | Report schema, currently 1. |
| `tool.name`, `tool.version` | string | `Measure-FeatherVM`, `1.0.0`. |
| `timestamp` | ISO 8601 | Report start, with offset. |
| `hostname`, `userName` | string | Guest identity. Sanitize copies before publishing. |
| `isElevated` | boolean | Whether the script ran elevated. |
| `sessionName`, `userInteractive` | string, boolean | Console session state. |
| `os.caption`, `os.version`, `os.build`, `os.displayVersion`, `os.architecture` | string | Guest OS identity; `build` includes the UBR. |
| `parameters.warmupSeconds` / `sampleSeconds` / `intervalSeconds` | s | Window configuration; defaults 600 / 600 / 5. |
| `parameters.plannedSamples` / `achievedSamples` | count | `floor(sampleSeconds / intervalSeconds)` planned; actual taken. |
| `parameters.samplingStart` / `samplingEnd` | ISO 8601 | Sampling window boundaries. |
| `parameters.activePowerPlan` | GUID | Must be identical for both images. |
| `parameters.lastBootTime`, `uptimeSecondsAtStart` | ISO 8601, s | Confirms the VM was settled before measuring. |
| `vmHardwareAssumptions.checks.vcpuMatchesExpected` | boolean | Observed 4 logical processors. |
| `vmHardwareAssumptions.checks.ramWithinToleranceOf4Or8GB` | boolean | 4096 or 8192 MB within 128 MB. |
| `vmHardwareAssumptions.checks.systemDriveNear64GB` | boolean | C: within 58-66 GB. |
| `summary.cpuPercent.{samples,average,min,max,last}` | %, count | CPU over the sampling window. |
| `summary.availableMB.*` | MB | Physical RAM available now; includes repurposable standby. |
| `summary.committedMB.*` | MB | Commit charge, backed by RAM or pagefile. |
| `summary.standbyCacheMB.*` | MB | Standby lists (core + normal priority + reserve); cache, not pressure. |
| `summary.cacheMB.*` | MB | System cache working set. |
| `summary.processCount.*` | count | `Get-Process` count per sample, system processes included. |
| `summary.runningServiceCount.*` | count | Running Win32 services. |
| `summary.startupEntries.total` / `.enabled` | count | Run/RunOnce/Startup entries, enabled state from StartupApproved. |
| `summary.systemDriveC.sizeBytes` / `usedBytes` / `freeBytes` | bytes | C: footprint. |
| `summary.pagefile[].name` / `allocatedMB` / `currentUsageMB` / `peakUsageMB` | string, MB | Pagefile. |
| `summary.hiberfileBytes` | bytes | Hibernation file. |
| `samples.timestamps[]` | ISO 8601 | One per sample. |
| `samples.cpuPercent[]` | % | Raw series. |
| `samples.availableMBytes[]` | MB | Raw series. |
| `samples.committedBytes[]` | bytes | Raw series. |
| `samples.standbyCacheBytes[]` / `cacheBytes[]` | bytes | Raw series, `null` when CIM is unavailable. |
| `samples.processCount[]` / `runningServiceCount[]` | count | Raw series. |
| `startupEntries[].{source,name,command,enabled}` | string, boolean | The full unfiltered startup list. |
| `warnings[]` | string | Counter/CIM failures, non-elevated run, standby unavailable. |

### 6.2 Sampling

- Fixed environment: 4 vCPU, 4096 MB (or 8192 MB) RAM, 64 GB disk, UEFI, one
  virtual display, no checkpoints during the window.
- 600 s forced warmup, then 600 s of sampling every 5 s (about 120 planned
  samples), elevated, English counter names, console session signed in and
  untouched.
- The script fails cleanly and writes no partial report when required counters
  are unavailable.
- The only file the script creates is the JSON report.

### 6.3 Aggregating repeats

1. The unit of aggregation is a per-run summary value (for example
   `summary.committedMB.average`), never a pooled raw sample.
2. Repeat each image and configuration at least twice (`VM-TESTING.md`);
   three or more runs are recommended before a value is called a median.
   Report `n` next to every aggregate.
3. Aggregate with the **median** across runs for each metric, and also report
   `min`, `max` and the spread `(max - min) / median`.
4. A difference between stock and Feather11 is claimable only when it exceeds
   the larger spread of the two images.
5. Never aggregate across RAM sizes, profiles, hypervisors or machines. Each
   configuration (2/3/4/8 GB, Balanced/Low-RAM/Ultra) is its own table.
6. Boot time: median of the 3 stopwatch values per run, then the median across
   runs; keep the sign-in and desktop values separate.
7. Ratios (Feather11 / stock) are computed from the medians of the same
   configuration and are always shown next to the absolute values.
8. Failed runs are reported, never dropped and never treated as zero.

## 7. What runs where

| Environment | What it is | Levels it can run | Limits |
| --- | --- | --- | --- |
| GitHub-hosted runner (QEMU TCG) | `windows-2025` runner, QEMU with software emulation, no nested hardware virtualization | Level 1 fully; Level 2 as a slow smoke test | No usable interactive desktop; Levels 3-8 impossible; no measurements |
| KVM cloud VM | Cloud VM exposing hardware virtualization (nested VT-x/AMD-V or bare metal), running QEMU/KVM with UEFI and vTPM | Levels 2-6 (Level 7 compatibility only) | No GPU; results are VM results, not physical hardware |
| GPU host | Physical Windows host, or KVM host with a GPU passed through | Levels 7-8 (and any other level) | The only place FPS claims are allowed; GPU and driver must be recorded |
| Self-hosted Hyper-V | Existing repo harness (`VM-MATRIX.md`) | Levels 2-5 | Needs a Windows host with Hyper-V and 120+ GB free disk |

**Runnable on hosted runners now:** Level 1 only. Level 2 is possible under
QEMU TCG but is expected to be too slow for a normal job timeout.

**Needs KVM:** Levels 2-6 (with Level 7 launch/compatibility as a stretch).

**Needs a GPU host:** Level 8, and the accelerated part of Level 7.

**Blocked entirely (until the environment changes):**

- Level 8 and accelerated Level 7 without a GPU host.
- Levels 3-8 on GitHub-hosted runners (no interactive desktop).
- 2 GB and 3 GB installs without hardware-bypass test media (Windows Setup
  enforces the 4 GB minimum; no shipped Feather recipe bypasses it).

## 8. Evidence rules

1. **No fabricated numbers.** Every number is copied from a report, CSV or log
   of a real run. Blank means not measured, never zero. Estimates are labelled
   "expectation, not a result" and never enter a results table.
2. **No cleared standby list as a headline.** Clearing standby (for example
   with RAMMap or a script) discards cache Windows would reuse; it is not a
   memory saving and makes a run incomparable to a normal one. Headline metrics
   are committed memory, active working set and CPU. A cleared-standby
   experiment, if reported at all, is separate, labelled and never mixed with
   standard runs.
3. **No hidden processes.** Counts come from the full unfiltered lists:
   `Get-Process` including system processes, all running Win32 services, all
   Run/RunOnce/Startup entries. Never exclude processes to lower a count, never
   add a debloat tool between runs, and never leave background jobs from the
   measurement running. Every operator action in the guest is recorded.
4. **No claiming a desktop from a boot log.** A serial log, boot log,
   heartbeat `OK` or event 100 entry may corroborate a boot, but a desktop is
   claimed only from a screenshot a human reviewed, showing the shell, plus
   `explorer.exe` running. A spinner or setup screen is not a desktop.
5. **No FPS claims without GPU hardware.** FPS and frame times require a
   physical GPU (or passthrough) and a PresentMon capture from a real run. Never
   extrapolate from software rendering, quote a game menu counter, or invent
   numbers. Without GPU hardware the FPS cells stay `BLOCKED` or `NOT TESTED`.
6. Keep raw artifacts unedited; sanitize copies of host and user names for
   publication only. Failed runs are kept.

## 9. Machine-readable test plan

```json
{
  "schema": "feather11.testplan/1",
  "version": "0.3.0",
  "date": "2026-12-23",
  "statusValues": ["PASS", "FAIL", "BLOCKED", "NOT TESTED"],
  "equivalence": ["build", "edition", "language", "ram", "vcpu", "disk", "display", "updateState", "measurementDelay", "apps"],
  "levels": [
    {"id": 1, "name": "ISO integrity and bootloader", "environment": "github-hosted-qemu-tcg", "hostedRunner": "yes", "status": "NOT TESTED", "evidence": ["iso.sha256.txt", "iso-size.txt", "wiminfo-dism.txt", "wiminfo-feather.json", "bootfiles.txt", "benchmark.json"]},
    {"id": 2, "name": "Installer boot", "environment": "kvm-cloud-vm", "hostedRunner": "experimental", "status": "NOT TESTED", "evidence": ["screenshots/", "console.log", "vm-matrix.json", "vm-config.txt"]},
    {"id": 3, "name": "Complete installation", "environment": "kvm-cloud-vm", "hostedRunner": "no", "status": "NOT TESTED", "evidence": ["autounattend.xml", "panther-logs.zip", "screenshots/", "volume-c.txt", "vm-matrix.json"]},
    {"id": 4, "name": "First desktop boot", "environment": "kvm-cloud-vm", "hostedRunner": "no", "status": "NOT TESTED", "evidence": ["desktop.png", "boot-times.csv", "boot-event-100.xml", "measure-1.json"]},
    {"id": 5, "name": "Guest measurements and screenshots", "environment": "kvm-cloud-vm", "hostedRunner": "no", "status": "NOT TESTED", "evidence": ["measure-run1.json", "measure-run2.json", "taskmgr-memory.png", "taskmgr-processes.png", "memreport-compare.txt", "host-record.md"]},
    {"id": 6, "name": "Update, security, privacy and application checks", "environment": "kvm-cloud-vm", "hostedRunner": "no", "status": "NOT TESTED", "evidence": ["update-history.txt", "mpcomputerstatus.json", "defender-scan.txt", "privacy-policies.reg", "app-smoke.csv"]},
    {"id": 7, "name": "Gaming compatibility", "environment": "gpu-host", "hostedRunner": "no", "status": "NOT TESTED", "evidence": ["dxdiag.txt", "gpu-renderer.txt", "game-launch.log", "screenshots/"]},
    {"id": 8, "name": "Physical GPU and FPS", "environment": "gpu-host", "hostedRunner": "no", "status": "BLOCKED", "blockedReason": "No GPU host with a physical GPU is available.", "evidence": ["presentmon.csv", "fps-summary.json", "gpu-driver.txt", "game-settings.txt"]}
  ]
}
```

## 10. Results template

Every result cell is `NOT TESTED`. Row labels are the only filled cells. A
blank is never zero.

### Level results

| Level | Test | Environment | Stock Windows 11 | Feather11 Balanced | Feather11 Low-RAM | Status |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | ISO integrity and bootloader | GitHub-hosted runner | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED |
| 2 | Installer boot | KVM cloud VM | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED |
| 3 | Complete installation | KVM cloud VM | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED |
| 4 | First desktop boot | KVM cloud VM | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED |
| 5 | Guest measurements and screenshots | KVM cloud VM | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED |
| 6 | Update, security, privacy and application checks | KVM cloud VM | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED |
| 7 | Gaming compatibility | GPU host | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED |
| 8 | Physical GPU and FPS | GPU host | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED |

### Guest measurements, 4096 MB

| Metric | Unit | Stock Windows 11 | Feather11 Balanced | Feather11 Low-RAM | Notes |
| --- | --- | --- | --- | --- | --- |
| Available memory at idle | MB | NOT TESTED | NOT TESTED | NOT TESTED | |
| Committed memory at idle | MB | NOT TESTED | NOT TESTED | NOT TESTED | |
| Standby/cache memory | MB | NOT TESTED | NOT TESTED | NOT TESTED | |
| CPU average, 10 min | % | NOT TESTED | NOT TESTED | NOT TESTED | |
| CPU maximum, 10 min | % | NOT TESTED | NOT TESTED | NOT TESTED | |
| Boot time, median of 3 | s | NOT TESTED | NOT TESTED | NOT TESTED | |
| Running processes | count | NOT TESTED | NOT TESTED | NOT TESTED | |
| Running services | count | NOT TESTED | NOT TESTED | NOT TESTED | |
| Startup entries, total / enabled | count | NOT TESTED | NOT TESTED | NOT TESTED | |
| C: used after settling | GB | NOT TESTED | NOT TESTED | NOT TESTED | |
| Pagefile allocated / peak | MB | NOT TESTED | NOT TESTED | NOT TESTED | |
| Hiberfile | GB | NOT TESTED | NOT TESTED | NOT TESTED | |

Duplicate for 8192 MB and for each profile.

### Run record

| Field | Value |
| --- | --- |
| Date and host | NOT TESTED |
| Hypervisor and version | NOT TESTED |
| VM RAM setting | NOT TESTED |
| Feather11 profile | NOT TESTED |
| Source ISO build and SHA-256 | NOT TESTED |
| Stock ISO SHA-256 | NOT TESTED |
| Feather11 ISO SHA-256 | NOT TESTED |
| Builder app version | NOT TESTED |
| `Measure-FeatherVM.ps1` version and report files | NOT TESTED |
| Deviations from the equivalence rules | NOT TESTED |

## 11. Evidence artifacts per level

Every artifact is uploaded unedited; sanitized copies are made for publication
only, and failed runs are kept.

| Level | Artifacts to upload |
| --- | --- |
| 1 | `iso.sha256.txt`, `iso-size.txt`, `wiminfo-dism.txt`, `wiminfo-feather.json`, `bootfiles.txt`, `benchmark.json`, build summary JSON |
| 2 | `screenshots/*.png`, `console.log`, `vm-matrix.json`, `vm-config.txt` (Hyper-V settings or QEMU command line), `iso.sha256.txt` |
| 3 | `autounattend.xml`, Panther logs (`setupact.log`, `setuperr.log`), `screenshots/*.png`, `volume-c.txt`, `vm-matrix.json`, `vm-config.txt` |
| 4 | `desktop.png`, `boot-times.csv`, `boot-event-100.xml`, `measure-*.json`, `vm-matrix.json` |
| 5 | `measure-*.json` (all repeats), `taskmgr-memory.png`, `taskmgr-processes.png`, `explorer-c.png`, `settings-about.png`, `memreport-compare.txt`, `host-record.md`, `vm-settings.md` |
| 6 | `update-history.txt`, `mpcomputerstatus.json`, `defender-scan.txt`, `privacy-policies.reg`, `app-smoke.csv`, `screenshots/*.png` |
| 7 | `dxdiag.txt`, `gpu-renderer.txt`, `game-install.log`, `game-launch.log`, `screenshots/*.png`, `presentmon.csv` (accelerated only) |
| 8 | `presentmon.csv`, `fps-summary.json`, `gpu-driver.txt`, `game-settings.txt`, `screenshots/*.png` |

Artifacts can contain host names and user names; sanitize copies before
publishing and keep the originals.
