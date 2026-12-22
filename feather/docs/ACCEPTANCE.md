# Feather11 acceptance report

## v0.2.0 - Low-RAM continuation

Branch `feather11-lowram-v0.2.0`, based on the preserved `feather11` branch and
the `v0.1.0` release. No v0.2.0 release is published because the RAM criteria
are unproven.

| Field | Value |
| --- | --- |
| Development branch | `feather11-lowram-v0.2.0` |
| Ultra build | GitHub Actions `Feather11 Build` with `feather11-ultra-lowram` (run `51071753768`) |
| Tests | `Feather11 Tests` on the branch: upstream .NET suite, Feather suite, Rust (`feather-wiminfo`, `feather-memreport`), PowerShell validation, DISM servicing smoke test, workflow YAML |
| VM evidence | **NONE.** No Hyper-V host or self-hosted runner is available, and GitHub-hosted runners cannot run an interactive Windows desktop VM. |
| RAM measurements | **NOT TESTED** |
| Screenshots | **NOT COLLECTED** |

### Criteria from the v0.2.0 brief

| Criterion | Status | Evidence |
| --- | --- | --- |
| Existing v0.1.0 implementation preserved | **PASS** | `feather11` branch and `v0.1.0` release untouched; v0.2 work is additive on a new branch |
| New Ultra Low-RAM recipe created | **PASS** | `feather/recipes/feather11-ultra-lowram.json` |
| No destructive Core-style pruning | **PASS** | `Flavor: Regular`; guard and tests reject Core |
| Windows Defender preserved | **PASS (offline)** | No Defender policy write; protected-service tests; VM unverified |
| Windows Update preserved | **PASS (offline)** | No update restriction policy; `wuauserv` protected; VM unverified |
| Windows Recovery preserved | **PASS (offline)** | WinRE not removed; Regular flavor only |
| Essential drivers and services preserved | **PASS (offline)** | Protected-service and policy sweeps; no driver payload removal |
| Build and validation workflows pass | **PASS** | `Feather11 Tests` and the ultra `Feather11 Build` run |
| 2 GB VM install and boot tested | **NOT TESTED** | No VM host; see `VM-MATRIX.md` |
| 3 GB VM install and boot tested | **NOT TESTED** | Same |
| 4 GB VM install and boot tested | **NOT TESTED** | Same |
| Idle RAM measured | **NOT TESTED** | `RAM-BENCHMARKS.md` records NOT TESTED |
| Committed memory measured | **NOT TESTED** | Same |
| CPU idle usage measured | **NOT TESTED** | Same |
| Stock Windows 11 comparison completed | **PARTIAL** | Offline image audit comparison exists; the RAM comparison is NOT TESTED |
| Real screenshots collected | **NOT COLLECTED** | No booted VM; never fabricated |
| No fabricated measurements | **PASS** | Every RAM cell is NOT TESTED |
| Documentation updated | **PASS** | `LOW-RAM-REPORT.md`, `RAM-BENCHMARKS.md`, `VM-MATRIX.md`, `VM-TESTING.md`, this report |
| Existing branch and release remain intact | **PASS** | `feather11` and `v0.1.0` were not modified |

### Ultra offline result (run `51071753768`)

- ISO **6,330,802,176 bytes (5.90 GiB)**, SHA-256 `6230B1E8503E5D65AB7AA42BA35FA2BFB61B1594F5135EFB8A93F2C7AD3FB084`, Windows 11 Pro, boot files present.
- Applied footprint **14.04 GiB vs 14.84 GiB** stock (**-0.80 GiB, -5.4%**).
- Provisioned apps **27 vs 47**; automatic services **75 vs 81**; disabled services **28 vs 15**.
- `WinDefend` automatic and `wuauserv` manual; no Defender or Windows Update restriction values.
- Idle RAM, committed memory, CPU, boot time and screenshots: **NOT TESTED**.

### Why the VM criteria are not met

- GitHub-hosted runners are virtual machines without a usable nested
  virtualization path for an interactive Windows desktop guest.
- No self-hosted Hyper-V runner is configured, and the development machine must
  not host multi-GB VMs.
- `feather/scripts/Invoke-FeatherVmMatrix.ps1`,
  `feather/scripts/Get-FeatherVmScreenshot.ps1` and
  `.github/workflows/vm-test.yml` implement the reproducible 2/3/4/8 GB matrix
  and console screenshot capture. Attaching a Hyper-V runner is the only
  missing piece to produce the evidence.
- Windows Setup enforces Microsoft's documented 4 GB minimum, so 2/3 GB runs
  need test media with the upstream `hardware-bypass` option, which no shipped
  Feather recipe selects.

---

## v0.1.0 - original release

This report records what was actually built, measured and not measured. It
never turns a target into a result.

| Field | Value |
| --- | --- |
| Project | Feather11 (`ziyyhhk/Feather11`), fork of `ntdevlabs/tiny11builder` |
| Acceptance build | GitHub Actions run `50310279525`, head `2ee2fa0` |
| Test run | `.github/workflows/test.yml` on `2ee2fa0`: all jobs green |
| Upstream pipeline | `.github/workflows/upstream-ci.yml` run `50298652200`: test + x64/arm64 packaging green |
| Build environment | GitHub-hosted `windows-2025`, 4 vCPU, 16 GB RAM, `D:` scratch |
| Source media | Microsoft's official Windows 11 ISO, Windows 11 Pro `10.0.26300.9457` x64 |
| Date | 2026-12-18 |

## Measured results (offline, before first boot)

Both images were applied and audited by the same script on the same runner.

| Metric | Microsoft source | Feather11 | Delta |
| --- | --- | --- | --- |
| Applied installed footprint (NTFS volume delta) | 14.84 GiB | **14.19 GiB** | **-0.65 GiB (-4.4%)** |
| Provisioned apps | 47 | **32** | **-15** |
| Services (total) | 660 | 660 | 0 |
| Services (automatic) | 81 | **79** | **-2** |
| Services (disabled) | 15 | **17** | +2 |
| Packages | 146 | 146 | 0 |
| Capabilities installed | 47 | 47 | 0 |
| Enabled features | 13 | 13 | 0 |
| Startup Run entries + Startup folder | 2 + 1 | 2 + 1 | 0 |

Verified configuration in the Feather image:

- `WinDefend` = automatic (2), `wuauserv` = manual (3), `Audiosrv`, `Dhcp`,
  `WpnService`, `WSearch`, `SysMain` = automatic (2).
- `DiagTrack` = disabled (4).
- `AllowTelemetry=0`, activity feed `0`, cross-device clipboard `0`,
  Delivery Optimization peering `0`, web search `1` (disabled),
  Edge background mode `0`, Edge startup boost `0`, consumer features `1`
  (disabled), Copilot `1` (disabled), Widgets `0` (disabled).
- No Defender restriction value and no Windows Update restriction value
  (`defenderDisabled` and `updateBlocked` are absent).

ISO produced by the acceptance build:

- **6,417,090,560 bytes (5.98 GiB)**, single-edition Windows 11 Pro.
- **SHA-256 `61CE7CA9929E85BE3CBBD12807E0C8E8C873150A0683030996D8F4B8C786CAE8`**.
- Boot files (`boot\etfsboot.com`, `efi\microsoft\boot\efisys.bin`, `bootmgr`,
  `sources\boot.wim`) present; the WIM edition was read back as Professional.
- The first full build (`50281658531`) produced a 6,345,447,424-byte ISO and
  the second (`50298525197`) a 6,417,092,608-byte ISO, all verified; ISOs are
  not byte-identical across runs because ISO metadata carries timestamps.

## Targets: met or not

| Target | Result |
| --- | --- |
| Idle RAM below 700 MB (primary) | **NOT TESTED.** A hosted runner cannot boot the image. No RAM claim is made. Use `feather/docs/VM-TESTING.md`. |
| Idle RAM below 500 MB (stretch) | **NOT TESTED**, same reason. |
| Measurably lower RAM than baseline (minimum milestone) | **NOT MEASURED.** Offline indicators only: 15 fewer provisioned apps, 2 fewer automatic services, telemetry service disabled. These are not RAM measurements. |
| Near-zero idle CPU | **NOT TESTED.** Offline policies reduce background activity; no CPU figure is claimed. |
| Installed system within 8 GB | **NOT MET** in the measured pre-first-boot image: 14.19 GiB. The serviceable image keeps WinSxS, Defender, WinRE, Edge/WebView2, WOW64, .NET, IMEs, speech and print drivers. Setup applies Compact OS (`Compact=true` in the answer file), which can lower the post-setup footprint, but that is **unverified** without a VM. |
| Smaller installation ISO | **Met in the sense that the ISO is 5.98 GiB** and contains one edition; there is no byte-for-byte upstream Tiny11 ISO comparison in this environment. |

## Acceptance criteria from the brief

| Criterion | Status | Evidence |
| --- | --- | --- |
| Repository forked and named Feather11 | **PASS** | `https://github.com/ziyyhhk/Feather11`, fork of `ntdevlabs/tiny11builder` |
| Original Tiny11 architecture understood | **PASS** | `feather/docs/ARCHITECTURE.md`; upstream app, Core engine, PowerShell builders and tests retained |
| Unnecessary components safely identified | **PASS** | Shipped recipes never use Core pruning; `feather/docs/OPTIMIZATIONS.md`, research reports |
| RAM optimizations implemented and measured | **PARTIAL** | Implemented and visible offline; RAM **NOT TESTED** |
| CPU optimizations implemented and measured | **PARTIAL** | Implemented; idle CPU **NOT TESTED** |
| Installed storage footprint measured | **PASS** | 14.19 GiB vs 14.84 GiB baseline |
| Privacy configuration implemented | **PASS** | Offline audit values above |
| Windows Update preserved | **PASS (offline)** | `wuauserv` manual, no restriction policy; VM test pending |
| Windows Security preserved | **PASS (offline)** | `WinDefend` automatic, no Defender restriction policy |
| Windows Defender preserved | **PASS (offline)** | Same |
| Essential Windows functionality preserved | **PARTIAL** | Shell/network/audio/input services intact by design; interactive behavior **NOT TESTED** |
| Modern Windows 11 interface retained | **PASS (design)** | No shell package removal, animations untouched; visual check **NOT TESTED** |
| GitHub Actions build implemented | **PASS** | `build.yml`, `test.yml`, `benchmark.yml`, `audit.yml`, `cleanup.yml`, `release.yml`, `upstream-ci.yml` |
| ISO successfully generated in GitHub Actions | **PASS** | Run `50310279525`, 6,417,090,560 bytes |
| ISO integrity verified | **PASS** | SHA-256, boot files and WIM edition verified |
| Automated tests executed | **PASS** | Upstream .NET suite, Feather suite, Rust tests, 64 PowerShell assertions, DISM smoke test, YAML check |
| Benchmark report generated | **PASS (offline)** | `benchmark.json` + baseline + comparison in run `50310279525` |
| Temporary cloud build files cleaned up | **PASS** | `always()` runner cleanup; `cleanup.yml` pruned 887 MB of old artifacts |
| No unnecessary local development files required | **PASS** | Everything ran on hosted runners; local clone is text-only |
| GitHub Release published | **PASS** | `https://github.com/ziyyhhk/Feather11/releases/tag/v0.1.0` |

## What could not be done, and why

- **No VM boot or interactive testing.** GitHub-hosted runners do not provide a
  reliable nested Windows desktop VM. Idle RAM, idle CPU, boot time, OOBE,
  audio, sleep/resume and app compatibility are therefore **NOT TESTED**.
  `feather/docs/VM-TESTING.md` and `Measure-FeatherVM.ps1` are the reproducible
  external procedure.
- **No 8 GB installed image.** As above; reaching it would require removing
  servicing, security, recovery, language/input or compatibility payloads that
  the brief requires keeping. That trade was refused rather than hidden.
- **`benchmark.yml` was not executed end-to-end** because no ISO artifact was
  retained (multi-GB artifact storage is opt-in). Its measurement core is the
  same `Invoke-FeatherAudit.ps1` executed by `audit.yml` and the build.
- **Scheduled-task count in the audit is not measured** on an applied image
  because `Windows\System32\Tasks` is ACL-protected. The task-disabling
  mechanism is covered by unit tests (UTF-16/UTF-8/BOM-less round trips,
  atomic replace, allowlist checks).
- **Upstream license.** Tiny11 Builder has no standalone license file, so
  redistribution rights for the upstream code remain unresolved. See
  `NOTICE.md`. No ISO is published publicly for the same reason: Microsoft's
  terms govern modified Windows images.

## Engineering team

The 40 assigned responsibilities and their evidence are mapped in
`feather/docs/TEAM.md`.
