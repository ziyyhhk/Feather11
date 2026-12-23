# Feather11

An extremely lightweight, performance-focused Windows 11 image builder.

Feather11 is an independent fork of
[ntdevlabs/tiny11builder](https://github.com/ntdevlabs/tiny11builder). It keeps
the upstream WinUI builder, servicing engine, PowerShell builders and tests,
and adds a Feather optimization layer, Feather recipes, a headless build CLI,
a Rust WIM inspector and a GitHub Actions pipeline that produces and verifies
a bootable ISO on ephemeral Windows runners.

> **Status:** the pipeline is implemented in this repository. Measurements
> that a GitHub-hosted runner cannot take (idle RAM, idle CPU, boot time,
> interactive application tests) are reported as **NOT TESTED** until someone
> runs the documented VM procedure. No number in this project is invented.
> Measured results and explicit not-met items are in
> [`feather/docs/ACCEPTANCE.md`](feather/docs/ACCEPTANCE.md).

## What Feather11 changes

Feather11 builds on the upstream **Regular / serviceable** engine. It never
uses the upstream Core pruning path in its shipped recipes, so Windows Update,
Windows Defender, the component store, recovery (WinRE) and the modern Windows
11 shell remain intact.

| Profile | Purpose | Adds over the other |
| --- | --- | --- |
| `feather11-balanced` | Recommended default | Debloat, ad/Copilot/Widgets suppression, web search off, telemetry reduction, background-app limits, activity-history off, reversible task disabling, shell delay trimming |
| `feather11-low-ram` | For low-memory machines | Everything in Balanced plus Xbox/services removal, OneDrive sync off, Search indexing off and SysMain off (documented tradeoffs) |
| `feather11-ultra-lowram` | Experimental for 2-4 GB machines | Everything in Low-RAM plus disabling `TrkWks`, `PcaSvc` and `DPS`. Real RAM figures are still NOT TESTED; see `feather/docs/RAM-BENCHMARKS.md` |
| `feather11-gaming-balanced` | Gaming default | Balanced plus gaming tuning; keeps the Xbox stack, Gaming Services, Store, media apps and WebView2 |
| `feather11-gaming-low-ram` | Gaming on 8-12 GB machines | Balanced apps plus low-RAM services/tasks/OneDrive policy and gaming tuning; keeps Xbox/Gaming Services and does not force-deny background apps |
| `feather11-privacy-hardened` | Privacy-focused desktop | Balanced plus the opt-in hardened privacy policies (location, input personalization, app permissions, setting sync, Edge sync/cookies, OneSettings) |

Every recipe is a normal upstream `BuildRecipe`, so the WinUI app can load it
with **Load recipe**, and the CLI can build it. No custom binary format.

### The Feather option layer

The upstream policy catalog is extended by `FeatherCatalog`:

- Offline registry policies are applied **after** upstream policies, so the
  final value never depends on the order of IDs in a recipe.
- Service tweaks never create a phantom service: a missing service key is
  skipped and logged.
- Scheduled tasks are **disabled in place** by rewriting `Enabled` in their
  XML with the original UTF-16 encoding. The task file is kept, so restoring it
  is a one-value change.
- Feather options are marked `CustomOnly` and can never leak into the upstream
  Tiny11 / Tiny11 Core / Balanced / Minimal presets.

The exact registry values, their documented effect, risk and restore path are
in `feather/docs/OPTIMIZATIONS.md` and
`feather/docs/research/privacy-policy-map.md`.

### What is deliberately kept

Edge/WebView2, WOW64, .NET Framework, IMEs, speech/OCR, print drivers,
Defender, firewall, Windows Update, WinRE, networking, audio, input, push
notifications and the Windows 11 visual style. Shipped recipes reject
`device-encryption`, `hardware-bypass` and every irreversible payload removal.
See `feather/config/feather-options.md`.

## Cloud build

All image processing is designed to run in GitHub Actions, never on a small
local disk.

| Workflow | Purpose |
| --- | --- |
| `.github/workflows/build.yml` | Resolves Microsoft's current Windows 11 ISO, builds a Feather ISO, verifies it, measures the applied footprint and uploads small reports |
| `.github/workflows/test.yml` | .NET tests, Rust tests, PowerShell validation, DISM servicing smoke test, workflow YAML syntax |
| `.github/workflows/benchmark.yml` | Re-measures a kept ISO artifact offline |
| `.github/workflows/audit.yml` | Audits Microsoft's current source media without building (baseline measurements) |
| `.github/workflows/cleanup.yml` | Prunes old Actions artifacts |
| `.github/workflows/release.yml` | Publishes reports/checksums and, only if you opt in, the ISO |
| `.github/workflows/upstream-ci.yml` | The preserved upstream .NET test/package pipeline |

The source image is obtained from Microsoft: the CLI resolves the current
official download or accepts a direct Microsoft `.iso` link from the
`SOURCE_ISO_URL` repository secret (a signed link expires; see
`feather/docs/BUILDING.md`). Third-party mirrors are rejected in code.

**ISO retention is opt-in.** GitHub plans include a small artifact storage
allowance and multi-GB Windows ISOs exceed it, so `build.yml` keeps the ISO
only when `keep_iso` is selected. The build still generates, verifies and
reports the ISO (size and SHA-256) on every run, then deletes it from the
ephemeral runner.

## Measured vs. not measured

Real measurements taken by CI (`feather/scripts/Invoke-FeatherAudit.ps1`):

- ISO size and SHA-256; boot files present; editions inside the WIM.
- Installed footprint of the applied image measured as a volume delta before
  first boot (not the compressed ISO size).
- Service start-type counts, key policy values, provisioned apps, packages,
  capabilities, drivers, startup entries and disabled task counts.

**NOT TESTED in CI** because GitHub-hosted runners cannot boot a nested Windows
desktop VM: idle RAM, idle CPU, boot time, first-boot OOBE, interactive shell,
audio, sleep/resume and application compatibility. `feather/docs/VM-TESTING.md`
defines a reproducible external procedure and `Measure-FeatherVM.ps1` collects
the guest measurements.

## Building

### In GitHub Actions (recommended)

1. Push this repository to GitHub.
2. Run **Feather11 Build** (`workflow_dispatch`), choose a recipe.
3. Download the `Feather11-reports-*` artifact. Select `keep_iso` only if your
   plan has storage for a multi-GB ISO.

### On a Windows host

Requirements: Windows 10 2004 or newer, administrator rights, .NET 8 SDK,
PowerShell 7, and at least 25 GB free on an NTFS scratch drive (more for a
full Windows source image).

```powershell
dotnet build .\src\Feather11.Cli\Feather11.Cli.csproj -c Release
$cli = ".\src\Feather11.Cli\bin\Release\net8.0-windows\feather11.exe"

# Download Microsoft's current Windows 11 ISO (or use your own official ISO)
& $cli download --arch x64 --directory D:\feather\source

# Inspect editions, then build
& $cli inspect --source D:\feather\source\Win11.iso
& $cli build --recipe feather\recipes\feather11-balanced.json `
    --source D:\feather\source\Win11.iso --index 6 `
    --workspace D:\feather\work --output D:\feather\out\Feather11.iso `
    --tools D:\feather\tools --report D:\feather\out\build-report.json

# Verify the ISO
& $cli verify --iso D:\feather\out\Feather11.iso
```

The original WinUI app still builds and runs from
`src/Tiny11Builder.App`; see `docs/usage.md` for upstream instructions and
`feather/docs/BUILDING.md` for the Feather CLI.

## Tests

```powershell
dotnet test .\tests\Tiny11Builder.Core.Tests\Tiny11Builder.Core.Tests.csproj
dotnet test .\tests\Feather11.Tests\Feather11.Tests.csproj
.\feather\scripts\Test-FeatherRepository.ps1 -Detailed
.\feather\tests\Feather11.Validation.Tests.ps1
cargo test --manifest-path feather\tools\feather-wiminfo\Cargo.toml
```

## Repository layout

```
feather/                 Feather11-specific sources and docs
  config/                Option contract and guard policy
  recipes/               Portable Feather recipes
  scripts/               Validation, audit and VM measurement
  tools/feather-wiminfo/  Dependency-free Rust WIM metadata reader
  docs/                  Architecture, optimizations, benchmarking, VM testing
src/Tiny11Builder.Core/  Upstream servicing engine + FeatherCatalog
src/Tiny11Builder.App/   Upstream WinUI app
src/Feather11.Cli/       Headless build CLI used by Actions
tests/                   Upstream and Feather test suites
.github/workflows/       Build, test, benchmark, cleanup, release
```

## Attribution and licensing

Feather11 is based on Tiny11 Builder by ntdevlabs. Upstream copyright and
notices are preserved in `NOTICE.md`; the original PowerShell builders and the
WinUI application remain in this repository. The upstream checkout has no
standalone license file, so this fork does not assign a license to upstream
material. Microsoft Windows media, activation and redistribution remain subject
to Microsoft's terms. See `NOTICE.md` before redistributing anything.
