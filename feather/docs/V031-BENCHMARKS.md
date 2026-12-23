# Feather11 v0.3.1 RAM and CPU benchmarks

**Status: no v0.3.1 measurement has been produced.** This document defines the
measurement, the schema and the comparison rules, and records only real data.
Every result cell is `NOT TESTED` until a booted VM produces a JSON report. No
estimate, interpolation or number from another machine, RAM size or image is
substituted.

The last published report (`V030-REPORT.md`) records no installed guest, no
desktop, no idle RAM/CPU measurement and no stock-vs-Feather comparison. This
file does not change that: it is the v0.3.1 contract for producing the numbers.

## 1. Measurement schema (`schemaVersion` 1)

Producer: `feather/scripts/Measure-FeatherVM.ps1`, script version `1.0.0`,
`schemaVersion` 1. It must run inside the Windows 11 guest, elevated for
comparable results, with English performance-counter names. It is read-only: the
only file it creates is the JSON report (and its folder). It fails cleanly,
without writing a partial report, when the counters are unavailable.

### 1.1 Top-level fields

| Field | Type | Unit | Meaning |
| --- | --- | --- | --- |
| `schemaVersion` | integer | - | Report layout version, `1`. The only version `feather-memreport` accepts. |
| `tool.name` / `tool.version` | string | - | `Measure-FeatherVM` / `1.0.0`. |
| `reportKind` | string | - | `Feather11 guest VM idle measurement`. |
| `timestamp` | ISO 8601 string | - | When the run started, with UTC offset. |
| `hostname` | string | - | Guest computer name (`COMPUTERNAME`). |
| `userName` | string | - | Account that ran the script. |
| `isElevated` | boolean | - | Whether the session is an administrator. |
| `sessionName` | string or null | - | `SESSIONNAME` (for example `Console`). |
| `userInteractive` | boolean | - | Whether the session has an interactive desktop. |
| `os.caption`, `os.version`, `os.build`, `os.displayVersion`, `os.architecture` | string | - | From `Win32_OperatingSystem` and `CurrentVersion`; `build` is `BuildNumber.UBR` when UBR exists. |
| `parameters.warmupSeconds` | integer | s | Forced wait before sampling; default `600`. |
| `parameters.sampleSeconds` | integer | s | Sampling window; default `600`. |
| `parameters.intervalSeconds` | integer | s | Target delay between samples; default `5`. |
| `parameters.plannedSamples` | integer | count | `max(1, floor(sampleSeconds / intervalSeconds))`; `120` with the defaults. |
| `parameters.achievedSamples` | integer | count | Samples actually collected. It can be below planned because each iteration includes counter/CIM/process/service query time plus the remaining sleep. |
| `parameters.samplingStart` / `samplingEnd` | ISO 8601 string | - | Actual window boundaries. |
| `parameters.activePowerPlan` | GUID string or null | - | From `powercfg /getactivescheme`. |
| `parameters.lastBootTime` | ISO 8601 string or null | - | `LastBootUpTime`. |
| `parameters.uptimeSecondsAtStart` | number or null | s | Time between last boot and the start of the run. |
| `parameters.outputPath` | string | - | Absolute path of the report. |
| `vmHardwareAssumptions` | object | - | Expected/observed VM settings and checks; see 1.4. |
| `memorySemantics` | object | - | Strings that define available, committed, standby and cache, and how to read them together. |
| `summary` | object | - | Aggregated metrics; see 1.2. |
| `samples` | object | - | Raw per-sample arrays; see 1.3. |
| `startupEntries` | array | - | `{source, name, command, enabled}` for Run/RunOnce keys and Startup folders. |
| `warnings` | array of strings | - | Non-fatal problems: not elevated, standby CIM unavailable, power plan unreadable. |

### 1.2 `summary` metrics

Every metric except `startupEntries`, `systemDriveC`, `pagefile` and
`hiberfileBytes` is a **ValueStats** object:

| ValueStats field | Unit | Meaning |
| --- | --- | --- |
| `samples` | count | Number of non-null values that went into the statistics. |
| `average` | metric unit | Mean, rounded to 2 decimals. |
| `min` | metric unit | Minimum, rounded to 2 decimals. |
| `max` | metric unit | Maximum, rounded to 2 decimals. |
| `last` | metric unit | Last sampled value, rounded to 2 decimals. |

When nothing could be sampled, `samples` is `0` and `average`, `min`, `max` and
`last` are all `null` - never `0`.

| Summary field | Unit | Source and meaning |
| --- | --- | --- |
| `cpuPercent` | % | `\Processor(_Total)\% Processor Time`. Average and maximum over the window are the CPU average and CPU peak. |
| `availableMB` | MiB | `\Memory\Available MBytes`: physical RAM the system can hand out now, including free and repurposable standby/cache pages. |
| `committedMB` | MiB | `\Memory\Committed Bytes` / 1 048 576: commit charge backed by RAM or the pagefile. It can exceed installed RAM. |
| `standbyCacheMB` | MiB | Sum of `StandbyCacheCoreBytes`, `StandbyCacheNormalPriorityBytes`, `StandbyCacheReserveBytes` from `Win32_PerfRawData_PerfOS_Memory`, / 1 048 576. Cached file data that counts as available. `null` per sample when the CIM class is unavailable. |
| `cacheMB` | MiB | `CacheBytes` (system cache working set) from the same CIM class, / 1 048 576. `null` when unavailable. |
| `processCount` | count | `(Get-Process).Count` per sample. |
| `runningServiceCount` | count | `Get-Service` entries whose status is `Running`. |
| `startupEntries` | count | `{ total, enabled }` from the startup-entry list. `enabled` comes from the StartupApproved binary blob (even first byte = enabled, odd = disabled); unknown means enabled. |
| `systemDriveC` | bytes | `{ sizeBytes, usedBytes, freeBytes }` from `Win32_LogicalDisk` C:; `usedBytes` is size minus free. |
| `pagefile` | MB | Array of `{ name, allocatedMB, currentUsageMB, peakUsageMB }` from `Win32_PageFileUsage`, one per page file. |
| `hiberfileBytes` | bytes or null | Length of `hiberfil.sys`; `null` when absent (hibernation off). |

Unit convention: **MB means MiB** (1 048 576 bytes), matching the script's
`$oneMegabyte`. `Get-Counter`'s Available MBytes is already MiB; byte counters are
divided by 1 048 576. VM RAM sizes (2048, 3072, 4096, 8192 MB) are MiB too.

### 1.3 Raw samples (`samples`)

One entry per sample, in the same order as `timestamps`:

| Field | Unit | Meaning |
| --- | --- | --- |
| `timestamps` | ISO 8601 | Sample time. |
| `cpuPercent` | % | CPU total. |
| `availableMBytes` | MiB | Available memory. |
| `committedBytes` | bytes | Commit charge (the summary converts it to MiB). |
| `standbyCacheBytes` | bytes or null | Standby cache sum. |
| `cacheBytes` | bytes or null | System cache working set. |
| `processCount` | count | Processes. |
| `runningServiceCount` | count | Running services. |

The raw arrays let a later analysis recompute statistics or drop an outlier,
but `feather-memreport` does not compare them (see 2).

### 1.4 `vmHardwareAssumptions` and `memorySemantics`

`vmHardwareAssumptions` does not measure anything; it records what the guest can
see and what a human must confirm:

| Block | Fields |
| --- | --- |
| `purpose` | String reminding that the baseline and Feather11 must use identical VM settings. |
| `expected` | `hypervisor`, `vcpu` (`4`), `ramMB` (`4096`), `comparisonRamMB` (`8192`), `diskGB` (`64`), `firmware` (`UEFI`), `dynamicMemory` (`false`), `checkpointsDuringMeasurement` (`false`), `identicalSettingsForBothImages` (`true`). |
| `observed` | `hypervisorManufacturer`, `hypervisorModel`, `processorName`, `logicalProcessors`, `totalVisibleRamMB`, `systemDriveSizeGB`, `firmwareType`. |
| `checks` | `vcpuMatchesExpected`; `ramWithinToleranceOf4Or8GB` (128 MB tolerance around 4096 or 8192); `systemDriveNear64GB` (58-66 GB). |
| `userMustConfirm` | Six items with `item`, `observedInGuest`, `confirmedByUser`. The script always writes `confirmedByUser: false`; only a human can change that. |

`memorySemantics` is a set of strings that repeat the definitions above:
available includes repurposable standby; committed is not "RAM in use"; standby
is cache, not pressure; cache is the system cache working set; read available
and standby together, and compare committed with RAM plus pagefile.

### 1.5 What `schemaVersion` 1 does not capture

The script does not sample these, so no cell for them can be filled from its
output:

| Wanted metric | In v1? | Why / what would be needed |
| --- | --- | --- |
| Physical memory in use | No | Only available, committed and system cache working set are recorded. Task Manager's "in use" is a composition; it must not be derived by subtraction. |
| Commit limit | No | Not sampled. A `\Memory\Commit Limit`-style counter (verify the exact name on the target build) plus a summary field and a `feather-memreport` metric key would be needed. |
| Memory compression | No | Not sampled. Compression counters vary by build (see `research/v030-memory.md`); discover them with `Get-Counter -ListSet Memory`, then add a field and a key. |
| Paged pool | No | Not sampled. Needs a kernel pool counter, a summary field and a key. |
| Nonpaged pool | No | Same as paged pool. |
| Paging activity (pages/s, hard faults) | No | Not sampled. |
| Top processes / per-process working set | No | Only counts are recorded, not per-process data. |
| Boot time, launch latency | No | Measured outside the script (`VM-TESTING.md` section 7). |
| FPS | No | Needs a GPU-backed host; none exists. |

`RAM-BENCHMARKS.md` lists commit limit and memory compression among the metrics
it defines, but the current script does not emit them. Until it does, those
cells stay `NOT TESTED`. The same is true for paged and nonpaged pool.

## 2. How `feather-memreport` validates and compares

`feather/tools/feather-memreport` is a Rust reporting tool. It never measures
anything and never invents a number. Only `schemaVersion` 1 is supported.

### 2.1 Validation (`feather-memreport validate <path>`)

1. The file is read as text; an unreadable file exits with code 3.
2. The text must be valid JSON and the root must be an object.
3. `schemaVersion` must exist, be a non-negative integer, and equal `1`. A
   report with `schemaVersion` 2 (or anything else) is rejected with exit code 3,
   never guessed at.
4. The document is deserialized into the `VmReport` shape. Unknown fields are
   ignored, every metric is optional, and a shape violation is an error.
5. Success prints one line:
   `OK: <path> is a valid Feather11 VM report (schemaVersion 1, host <host>, timestamp <timestamp>).`
   A missing host or timestamp is printed as `not reported`.

### 2.2 Comparison (`feather-memreport compare <baseline> <candidate>`)

Both files are validated first; if either is invalid, the command exits 3. The
baseline is the stock Windows 11 report and the candidate is the Feather11
report. Eighteen metrics are compared in a fixed order:

| Metric key | Label | Unit |
| --- | --- | --- |
| `cpu.average` / `cpu.max` | CPU average / CPU peak | % |
| `available.average` / `available.min` | Available memory average / minimum | MiB |
| `committed.average` / `committed.max` | Committed memory average / peak | MiB |
| `standby.average` | Standby cache average | MiB |
| `cache.average` | System cache average | MiB |
| `processes.average` / `processes.max` | Process count average / peak | count |
| `services.average` | Running services average | count |
| `startup.total` / `startup.enabled` | Startup entries total / enabled | count |
| `disk.used` / `disk.free` | C: used / free | MiB |
| `pagefile.allocated` / `pagefile.used` | Page file allocated / in use (sum over page files) | MiB |
| `hiberfile` | Hibernation file | MiB |

Rules:

- `delta` is always **candidate minus baseline**. It is signed and has no
  aggregate score: lower CPU/committed is not the same direction as higher
  available, so read each row on its own.
- A metric is **NOT TESTED** when it is missing from the baseline, missing from
  the candidate, missing from both, or present but its statistic is `null`.
  The reason is recorded as `missingInBaseline`, `missingInCandidate` or
  `missingInBoth`.
- Markdown output prints `NOT TESTED` in the value and delta cells plus a note
  with the reason. `--json` adds `"status": "TESTED"` or `"status": "NOT TESTED"`
  to every metric.
- Byte metrics (C: usage, hibernation file) are converted to MiB; page file
  values are summed across entries, and an empty list is NOT TESTED, not zero.
- Output is a Markdown table by default; `--json` prints JSON; `--output <path>`
  writes either form to a file. Exit codes: `0` success, `2` usage error, `3`
  unreadable/invalid report or output error.

Limits: it compares `summary` metrics only, ignores `vmHardwareAssumptions`, and
does not verify that the two runs are comparable. The same VM settings, warmup,
sampling window and an untouched VM must be checked by the person running it.

## 3. Stock vs Feather11 comparison

Every cell below is `NOT TESTED`. The artifact column names what will fill it.
The table is repeated for each Feather11 profile (Balanced, Low-RAM, and the
others) and for each RAM size; 4096 MB comes first, then 8192 MB.

Artifact IDs:

| ID | Artifact |
| --- | --- |
| **A4** | The 4096 MB report set - `stock-4096-run1.json`, `stock-4096-run2.json`, `feather11-<profile>-4096-run1.json`, `feather11-<profile>-4096-run2.json` - compared with `feather-memreport compare`. |
| **A8** | The same report set at 8192 MB. |
| **A2** / **A3** | The same at 2048 / 3072 MB, only with hardware-bypass test media. |
| **B** | The boot-time record: stopwatch to sign-in and to the first usable desktop, 3 restarts, median (`VM-TESTING.md` section 7), cross-checked with Diagnostics-Performance event 100. |
| **X** | Requires a `Measure-FeatherVM.ps1` and `feather-memreport` extension; no artifact exists yet. |
| **G** | Requires a GPU-backed host; none exists. |

| Metric | Stock Windows 11 | Feather11 | Delta | Artifact that will fill it |
| --- | --- | --- | --- | --- |
| CPU average (`cpu.average`) | NOT TESTED | NOT TESTED | NOT TESTED | A4, then A8 |
| CPU peak (`cpu.max`) | NOT TESTED | NOT TESTED | NOT TESTED | A4, then A8 |
| Available memory average (`available.average`) | NOT TESTED | NOT TESTED | NOT TESTED | A4, then A8 |
| Available memory minimum (`available.min`) | NOT TESTED | NOT TESTED | NOT TESTED | A4, then A8 |
| Committed memory average (`committed.average`) | NOT TESTED | NOT TESTED | NOT TESTED | A4, then A8 |
| Committed memory peak (`committed.max`) | NOT TESTED | NOT TESTED | NOT TESTED | A4, then A8 |
| Standby cache average (`standby.average`) | NOT TESTED | NOT TESTED | NOT TESTED | A4, then A8 |
| System cache average (`cache.average`) | NOT TESTED | NOT TESTED | NOT TESTED | A4, then A8 |
| Process count average (`processes.average`) | NOT TESTED | NOT TESTED | NOT TESTED | A4, then A8 |
| Process count peak (`processes.max`) | NOT TESTED | NOT TESTED | NOT TESTED | A4, then A8 |
| Running services average (`services.average`) | NOT TESTED | NOT TESTED | NOT TESTED | A4, then A8 |
| Startup entries total (`startup.total`) | NOT TESTED | NOT TESTED | NOT TESTED | A4, then A8 |
| Startup entries enabled (`startup.enabled`) | NOT TESTED | NOT TESTED | NOT TESTED | A4, then A8 |
| C: used (`disk.used`) | NOT TESTED | NOT TESTED | NOT TESTED | A4, then A8 |
| C: free (`disk.free`) | NOT TESTED | NOT TESTED | NOT TESTED | A4, then A8 |
| Pagefile allocated (`pagefile.allocated`) | NOT TESTED | NOT TESTED | NOT TESTED | A4, then A8 |
| Pagefile in use (`pagefile.used`) | NOT TESTED | NOT TESTED | NOT TESTED | A4, then A8 |
| Hibernation file (`hiberfile`) | NOT TESTED | NOT TESTED | NOT TESTED | A4, then A8 |
| Physical memory in use | NOT TESTED | NOT TESTED | NOT TESTED | X |
| Commit limit | NOT TESTED | NOT TESTED | NOT TESTED | X |
| Memory compression | NOT TESTED | NOT TESTED | NOT TESTED | X |
| Paged pool | NOT TESTED | NOT TESTED | NOT TESTED | X |
| Nonpaged pool | NOT TESTED | NOT TESTED | NOT TESTED | X |
| Paging activity | NOT TESTED | NOT TESTED | NOT TESTED | X |
| Top processes (working set / private bytes) | NOT TESTED | NOT TESTED | NOT TESTED | X |
| Boot time (median of 3) | NOT TESTED | NOT TESTED | NOT TESTED | B |
| Launch latency (Explorer, Settings, basic app) | NOT TESTED | NOT TESTED | NOT TESTED | X |
| FPS | NOT TESTED | NOT TESTED | NOT TESTED | G |

A blank or `NOT TESTED` cell means "not measured", never "zero" and never "same
as the other image".

## 4. Test configurations

| RAM | Priority | Status | Notes |
| --- | --- | --- | --- |
| **4096 MB** | 1 | NOT TESTED | Script default (`ramMB` 4096) and Microsoft's documented Windows 11 minimum, VMs included. Run this first. |
| **8192 MB** | 2 | NOT TESTED | Script comparison config (`comparisonRamMB` 8192); desktop-class. Repeat the whole 4096 MB comparison here. |
| 3072 MB | 3 | NOT TESTED | Below the documented minimum. Experimental; needs test media with the upstream hardware-check bypass. |
| 2048 MB | 4 | NOT TESTED | Below the documented minimum. Experimental until a real run proves otherwise; needs the bypass media. |

4 and 8 GB are prioritized because they are the supported and recommended
configurations; 2 and 3 GB are experimental and must not delay them. A pass at
8 GB says nothing about 2 GB, and vice versa.

Common VM settings, identical for the baseline and Feather11: UEFI (Generation 2
or equivalent), 4 fixed vCPU, fixed RAM with dynamic memory disabled, 64 GB
virtual disk, one idle network adapter, default display, no guest tools beyond
inbox drivers, same power plan, no checkpoint/snapshot/saved state during a run,
and the same source ISO, edition, language and architecture. Record the host
CPU, host RAM, storage type, hypervisor version and host load. Do not compare
across hypervisors.

### 4.1 Repeats and median rules

- **Minimum 2 runs per image per RAM size; 3 is the target.** Interleave the
  images (stock, Feather, stock, Feather) on the same day where possible.
- Full restart and re-settle before every run (`VM-TESTING.md` sections 5-6).
- The headline value for each metric is the **median across runs**. With exactly
  two runs the median is the mean of the two: report both raw values and label
  the headline "median (mean of 2)". Never report only the best run.
- Boot time is the **median of 3** stopwatch runs per image, separately for the
  sign-in screen and the first usable desktop.
- Include failed runs as failed; never drop one silently. A run is invalid when
  the VM was touched during sampling, a checkpoint was restored, Windows Update
  or maintenance ran, the hardware checks fail, or the counters were missing.
  Check `parameters.achievedSamples` and `warnings` in every report.
- Never mix runs from different RAM sizes, hypervisors, images or a day with
  host drift. `feather-memreport` compares two reports at a time, so keep every
  pair and compute the median from the raw values in a run record.

## 5. Honest caveats

- **No standby flush.** The script never clears the standby list before
  measuring, and available memory includes standby. A large standby cache can
  hide pressure, and standby size depends on what the VM did before the run.
  Comparisons are valid only when both images were settled identically.
- **No pagefile or compression disable.** Page file and memory compression are
  left at their defaults, and the script reads page file allocation/use but not
  the commit limit or the compression state. Different page file settings
  between images would skew committed and available. Record the configuration
  (for example `Get-MMAgent` and the page file settings); do not disable them
  just to make a number look better.
- **No hidden processes.** Process count is a single `Get-Process` count. It
  does not break down protected processes, kernel threads or drivers, or
  suspended packaged apps, and no per-process working set is recorded. A lower
  count is not automatically better.
- **Working set is not available memory.** `cacheMB` is the system cache working
  set, not total memory in use. Available memory is not free RAM. Committed
  memory is a promise that can exceed installed RAM. Never subtract one from the
  other to claim "in use".
- **A boot is not a desktop.** Reaching Setup or a sign-in screen proves neither
  a usable desktop nor idle behaviour. The v0.3.0 evidence reached Setup only
  (OCR-checked screenshots), so no RAM/CPU run is possible yet. Measurements
  require the settling procedure, a signed-in console session and no RDP or
  locked screen.
- **No FPS claim without a GPU host.** There is no GPU-backed host, so gaming
  rows stay NOT TESTED. Never quote FPS from another machine or from a static
  review.
- **Other limits.** 2/3 GB are below Microsoft's documented minimum. There is no
  unattended install and no self-hosted Hyper-V runner yet. OCR is not a human
  review. `feather-memreport` does not check that the two runs are comparable.
  Schema version 1 does not capture commit limit, compression, pools, paging
  activity or per-process data.

## 6. Exact commands

Copy the script into the guest without installing guest tools, then run it
elevated in the guest:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File C:\VM\Measure-FeatherVM.ps1 `
  -WarmupSeconds 600 -SampleSeconds 600 -IntervalSeconds 5 `
  -OutputPath C:\VM\feather11-balanced-4096-run1.json
```

These are the defaults (10 minutes warmup, 10 minutes sampling, 5 s interval);
`-OutputPath` alone is equivalent. Use `-8192-` in the file name and the 8192 MB
VM for the comparison configuration.

Validate one report and compare the stock baseline with Feather11:

```powershell
feather-memreport validate C:\VM\feather11-balanced-4096-run1.json

feather-memreport compare C:\VM\stock-4096-run1.json C:\VM\feather11-balanced-4096-run1.json

feather-memreport compare C:\VM\stock-4096-run1.json C:\VM\feather11-balanced-4096-run1.json `
  --json --output C:\VM\comparison-4096-run1.json
```

Build the comparator once on a machine that has Rust and Cargo (this task did
not build or run anything):

```powershell
cd feather\tools\feather-memreport
cargo build --release
```

The binary is `target\release\feather-memreport.exe` on Windows. Read the boot
event (read-only) for the boot-time cross-check:

```powershell
Get-WinEvent -LogName 'Microsoft-Windows-Diagnostics-Performance/Operational' |
  Where-Object Id -eq 100 | Select-Object -First 1 | Select-Object -ExpandProperty Message
```

## 7. Machine-readable JSON example

This is the `feather-memreport compare --json` shape for two reports with no
summary metrics: every metric value is `null` and every status is
`NOT TESTED`. It is an example of the output contract, not a measurement.
`notTested` would be `missingInBaseline` or `missingInCandidate` if only one
side lacked the metric.

```json
{
  "baseline": {
    "hostname": null,
    "timestamp": null,
    "osBuild": null,
    "toolVersion": null,
    "schemaVersion": 1,
    "warnings": []
  },
  "candidate": {
    "hostname": null,
    "timestamp": null,
    "osBuild": null,
    "toolVersion": null,
    "schemaVersion": 1,
    "warnings": []
  },
  "metrics": [
    { "key": "cpu.average", "label": "CPU average", "unit": "percent", "baseline": null, "candidate": null, "delta": null, "notTested": "missingInBoth", "status": "NOT TESTED" },
    { "key": "cpu.max", "label": "CPU peak", "unit": "percent", "baseline": null, "candidate": null, "delta": null, "notTested": "missingInBoth", "status": "NOT TESTED" },
    { "key": "available.average", "label": "Available memory average", "unit": "megabytes", "baseline": null, "candidate": null, "delta": null, "notTested": "missingInBoth", "status": "NOT TESTED" },
    { "key": "available.min", "label": "Available memory minimum", "unit": "megabytes", "baseline": null, "candidate": null, "delta": null, "notTested": "missingInBoth", "status": "NOT TESTED" },
    { "key": "committed.average", "label": "Committed memory average", "unit": "megabytes", "baseline": null, "candidate": null, "delta": null, "notTested": "missingInBoth", "status": "NOT TESTED" },
    { "key": "committed.max", "label": "Committed memory peak", "unit": "megabytes", "baseline": null, "candidate": null, "delta": null, "notTested": "missingInBoth", "status": "NOT TESTED" },
    { "key": "standby.average", "label": "Standby cache average", "unit": "megabytes", "baseline": null, "candidate": null, "delta": null, "notTested": "missingInBoth", "status": "NOT TESTED" },
    { "key": "cache.average", "label": "System cache average", "unit": "megabytes", "baseline": null, "candidate": null, "delta": null, "notTested": "missingInBoth", "status": "NOT TESTED" },
    { "key": "processes.average", "label": "Process count average", "unit": "count", "baseline": null, "candidate": null, "delta": null, "notTested": "missingInBoth", "status": "NOT TESTED" },
    { "key": "processes.max", "label": "Process count peak", "unit": "count", "baseline": null, "candidate": null, "delta": null, "notTested": "missingInBoth", "status": "NOT TESTED" },
    { "key": "services.average", "label": "Running services average", "unit": "count", "baseline": null, "candidate": null, "delta": null, "notTested": "missingInBoth", "status": "NOT TESTED" },
    { "key": "startup.total", "label": "Startup entries total", "unit": "count", "baseline": null, "candidate": null, "delta": null, "notTested": "missingInBoth", "status": "NOT TESTED" },
    { "key": "startup.enabled", "label": "Startup entries enabled", "unit": "count", "baseline": null, "candidate": null, "delta": null, "notTested": "missingInBoth", "status": "NOT TESTED" },
    { "key": "disk.used", "label": "C: used", "unit": "megabytes", "baseline": null, "candidate": null, "delta": null, "notTested": "missingInBoth", "status": "NOT TESTED" },
    { "key": "disk.free", "label": "C: free", "unit": "megabytes", "baseline": null, "candidate": null, "delta": null, "notTested": "missingInBoth", "status": "NOT TESTED" },
    { "key": "pagefile.allocated", "label": "Pagefile allocated", "unit": "megabytes", "baseline": null, "candidate": null, "delta": null, "notTested": "missingInBoth", "status": "NOT TESTED" },
    { "key": "pagefile.used", "label": "Pagefile in use", "unit": "megabytes", "baseline": null, "candidate": null, "delta": null, "notTested": "missingInBoth", "status": "NOT TESTED" },
    { "key": "hiberfile", "label": "Hibernation file", "unit": "megabytes", "baseline": null, "candidate": null, "delta": null, "notTested": "missingInBoth", "status": "NOT TESTED" }
  ]
}
```
