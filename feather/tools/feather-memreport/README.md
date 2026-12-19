# feather-memreport

Compare two Feather11 VM memory reports and show every metric side by side.

## Purpose

`Measure-FeatherVM.ps1` writes one JSON report per measurement run (Tiny11
baseline, Feather11 candidate). `feather-memreport` reads two of those reports
and produces a comparison: baseline value, candidate value and the delta for
each metric, plus an explicit **NOT TESTED** marker for metrics that one of the
reports does not contain.

It is a reporting tool, not a measurement tool: it never invents a number. A
metric that is absent, or present as `null`, is reported as NOT TESTED instead
of `0`.

## Usage

```
feather-memreport validate <path>
feather-memreport compare <baseline> <candidate> [--json] [--output <path>]
```

Examples:

```
feather-memreport validate C:\VM\candidate-feather11.json
feather-memreport compare C:\VM\baseline-tiny11.json C:\VM\candidate-feather11.json
feather-memreport compare baseline.json candidate.json --json
feather-memreport compare baseline.json candidate.json --json --output comparison.json
```

- `validate` parses one report and prints a one-line confirmation.
- `compare` prints a Markdown comparison table. With `--json` it prints
  machine-readable JSON instead; with `--output <path>` the output is written to
  that file (and nothing is printed to stdout except a confirmation line).

Exit codes:

| Code | Meaning |
| --- | --- |
| 0 | Success |
| 2 | Usage error (unknown command or option, missing argument) |
| 3 | The report could not be read or is invalid, or the output could not be written |

## What is compared

| Metric key | Meaning | Unit |
| --- | --- | --- |
| `cpu.average` / `cpu.max` | CPU utilisation average / peak | % |
| `available.average` / `available.min` | Available physical memory average / minimum | MB |
| `committed.average` / `committed.max` | Commit charge average / peak | MB |
| `standby.average` | Standby cache average | MB |
| `cache.average` | System cache working set average | MB |
| `processes.average` / `processes.max` | Process count average / peak | count |
| `services.average` | Running services average | count |
| `startup.total` / `startup.enabled` | Startup entries total / enabled | count |
| `disk.used` / `disk.free` | C: used / free | MB |
| `pagefile.allocated` / `pagefile.used` | Page file allocated / currently used (sum over all page files) | MB |
| `hiberfile` | Hibernation file size | MB |

`Delta` is always candidate minus baseline. A metric is **NOT TESTED** when it
is missing from the baseline, missing from the candidate, or missing from both,
and also when the report contains the metric block but its statistic is `null`.

## Report schema

The expected input is the JSON written by
`feather/scripts/Measure-FeatherVM.ps1` with `schemaVersion` 1. Only the fields
used for comparison are read:

```json
{
  "schemaVersion": 1,
  "tool": { "name": "Measure-FeatherVM", "version": "1.0.0" },
  "timestamp": "2026-12-01T09:12:44.1234567+01:00",
  "hostname": "FEATHER-VM",
  "os": { "build": "26100.2314" },
  "summary": {
    "cpuPercent": { "samples": 118, "average": 3.42, "min": 0.31, "max": 18.75, "last": 2.87 },
    "availableMB": { "samples": 118, "average": 2384.51 },
    "committedMB": { "samples": 118, "average": 1857.36 },
    "standbyCacheMB": { "samples": 118, "average": 812.47 },
    "cacheMB": { "samples": 0, "average": null },
    "processCount": { "samples": 118, "average": 118.4 },
    "runningServiceCount": { "samples": 118, "average": 62.75 },
    "startupEntries": { "total": 14, "enabled": 11 },
    "systemDriveC": { "sizeBytes": 68719476736, "usedBytes": 25867509760, "freeBytes": 42851966976 },
    "pagefile": [ { "name": "C:\\pagefile.sys", "allocatedMB": 1024, "currentUsageMB": 120, "peakUsageMB": 260 } ],
    "hiberfileBytes": 4294967296
  }
}
```

Unknown fields are ignored, so extra blocks such as `vmHardwareAssumptions`,
`memorySemantics`, `samples` or future additions do not break parsing. Every
metric is optional: a missing key is `None`, never `0`.

The fixture files in `tests/fixtures/` are trimmed but otherwise faithful
examples of the schema (`baseline.json`, `candidate.json`, and
`invalid.json` for a schema violation).

## Limitations

- It only processes reports. It cannot measure memory, boot a VM, run
  `Measure-FeatherVM.ps1`, or talk to a guest.
- It compares `summary` metrics only, not the raw sample arrays.
- It does not verify that the two runs are comparable: same VM RAM/CPU
  settings, same warmup and sampling window, no interaction during the run.
  The script's `vmHardwareAssumptions` block is ignored; check it yourself.
- Missing or `null` metrics are NOT TESTED, never zero.
- MB means MiB (1 048 576 bytes), matching the script's `$oneMegabyte`. Byte
  metrics (C: usage, hibernation file) are converted to MiB for comparison.
- The script already rounds its statistics to two decimals, so smaller
  differences are lost before this tool sees them.
- Only `schemaVersion` 1 is supported. A report from a future schema version is
  rejected with exit code 3 instead of being guessed at.

## Build and test

```
cd feather/tools/feather-memreport
cargo test
cargo build --release
```

The only dependencies are `serde` (with `derive`) and `serde_json`. The binary
is written to `target/release/feather-memreport` (`.exe` on Windows).

## Library

`src/lib.rs` exposes:

- `parse_report(text) -> Result<VmReport, ValidationError>` parses and validates
  one report.
- `compare(&VmReport, &VmReport) -> Comparison` compares two reports metric by
  metric.
- `VmReport`, `Summary`, `ValueStats`, `StartupEntry`, `PageFile`, `Samples`,
  `Comparison`, `MetricComparison`, `MetricUnit`, `NotTestedReason` and
  `ValidationError`.
