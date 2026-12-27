# Feather11 acceptance report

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
| Measurably lower RAM than baseline (minimum milestone) | **NOT MEASURED.** Offline indicators only: fewer provisioned apps, fewer automatic services, telemetry service disabled. These are not RAM measurements. |
| Near-zero idle CPU | **NOT TESTED.** Offline policies reduce background activity; no CPU figure is claimed. |
| Installed system within 8 GB | **NOT MET** in the measured pre-first-boot image: 14.19 GiB. The serviceable image keeps WinSxS, Defender, WinRE, Edge/WebView2, WOW64, .NET, IMEs, speech and print drivers. Setup applies Compact OS (`Compact=true` in the answer file), which can lower the post-setup footprint, but that is **unverified** without a VM. |
| Smaller installation ISO | **Met in the sense that the ISO is 5.98 GiB** and contains one edition; there is no byte-for-byte upstream Tiny11 ISO comparison in this environment. |

## Recipe profiles

Four additional recipes ship alongside `feather11-balanced` and `feather11-low-ram`. Each is validated by `BuildRecipe.ValidateOptions()` (SchemaVersion=1, Flavor=Regular, CoreAcknowledged=false, Mode=Custom, empty ExpertActions, no forbidden options, `cleanup` present, CompactInstallation=true, KeepWorkingFiles=false, no duplicate options).

| Recipe | Intent | Default? | Key distinction |
| --- | --- | --- | --- |
| `feather11-balanced` | General serviceable image | Yes (workflow) | Keeps NetFx3 setup payload; no `feather-deny-background-apps`; no `feather-lowram-services`; no `media` |
| `feather11-low-ram` | Low-RAM serviceable | No | Omits NetFx3 setup payload; enables `feather-deny-background-apps` and `feather-lowram-services`; no `media` |
| `feather11-gaming-balanced` | Gaming Balanced | **Yes (workflow default)** | Keeps Xbox/Game Bar, Edge/WebView2 and Media Player for game compatibility; shell-instant and Thorium defaults; balanced NetFx3 handling |
| `feather11-gaming-low-ram` | Gaming Low-RAM | No | Keeps Xbox/Game Bar and Edge/WebView2; low-ram services and tasks; denies background apps; omits NetFx3 setup payload |
| `feather11-ultra-low-ram` | Ultra-Low-RAM Experimental | No | Removes media, utilities and Xbox in addition to the low-ram set; most aggressive footprint; experimental, not a default |
| `feather11-privacy-hardened` | Privacy-Hardened | No | Disables OneDrive sync by policy; retains Edge/WebView2 and Media Player; full telemetry/activity-history denial; balanced NetFx3 handling |

No profile selects any forbidden option (`remove-wow64`, `remove-desktop-netfx`, `remove-ime-files`, `remove-speech-files`, `remove-print-drivers`, `edge-files`, `onedrive-files`, `device-encryption`, `hardware-bypass`). Defender (`WinDefend`), Windows Update (`wuauserv`), WinRE and BitLocker remain protected by the Feather service guard in every profile.

## Acceptance criteria table mapping

| Criterion | Status | Evidence | Applies to profiles |
| --- | --- | --- | --- |
| Recipe schema valid (`SchemaVersion=1`, `Flavor=Regular`, `CoreAcknowledged=false`, `Mode=Custom`, empty `ExpertActions`) | **PASS** | `BuildRecipe.Read` + `ValidateOptions()`; unit test `Shipped_recipes_are_serviceable_and_never_use_forbidden_removals` | All six recipes |
| No forbidden options selected | **PASS** | ForbiddenOptions list; unit test `Shipped_recipes_are_serviceable_and_never_use_forbidden_removals` | All six recipes |
| `cleanup` option present | **PASS** | Unit test `Shipped_recipes_are_serviceable_and_never_use_forbidden_removals` | All six recipes |
| `CompactInstallation=true`, `KeepWorkingFiles=false` | **PASS** | Unit test `Shipped_recipes_are_serviceable_and_never_use_forbidden_removals` | All six recipes |
| No duplicate options | **PASS** | `ValidateOptions()` distinctness check | All six recipes |
| Protected services never targeted | **PASS** | `FeatherCatalog.ProtectedServices`; unit tests `Feather_policies_never_target_protected_services`, `Upstream_and_feather_service_writes_never_target_protected_services` | All recipes via option policies |
| Protected registry never targeted | **PASS** | `FeatherCatalog.ProtectedRegistryFragments`; unit test `Feather_policies_never_target_protected_registry_areas` | All recipes via option policies |
| No conflicting duplicate policies | **PASS** | Unit test `Feather_policies_have_no_conflicting_duplicates` | All recipes via option policies |
| Guard policy JSON matches C# protected sets | **PASS** | `feather/config/guard-policy.json`; unit test `Guard_policy_json_matches_the_csharp_protected_sets` | All recipes |
| Workflow recipe choices include all profiles | **PASS** | `.github/workflows/build.yml` `workflow_dispatch` recipe input | All six recipes |
| Installed storage footprint measured | **PASS** | 14.19 GiB vs 14.84 GiB baseline (balanced) | `feather11-balanced` measured; others by offline audit |
| Privacy configuration implemented | **PASS** | Offline audit values (telemetry, activity feed, clipboard, Delivery Optimization, Edge, Copilot, Widgets) | All profiles; strongest in `feather11-privacy-hardened` |
| Windows Update preserved | **PASS (offline)** | `wuauserv` manual, no restriction policy | All profiles |
| Windows Security / Defender preserved | **PASS (offline)** | `WinDefend` automatic, no Defender restriction policy | All profiles |
| Gaming compatibility preserved | **PASS (design)** | Xbox, Edge/WebView2 and Media Player retained in gaming profiles | `feather11-gaming-balanced`, `feather11-gaming-low-ram` |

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
