# Feather11 optimizations

Every change below is optional, declarative and reversible. The runtime source
of truth is `src/Tiny11Builder.Core/FeatherCatalog.cs`; the registry-level
effects are documented in `research/privacy-policy-map.md` and
`research/service-task-risk-matrix.md`.

**No performance number is claimed here.** Idle RAM, CPU and boot time require
a booted VM (`VM-TESTING.md`). CI measures only what can be measured offline
(`BENCHMARKING.md`).

## Profiles

| Option | Balanced | Low-RAM | What it does |
| --- | --- | --- | --- |
| `feather-telemetry-off` | yes | yes | `AllowTelemetry=0`, feedback prompts off, Error Reporting off, AppCompat inventory/AIT/UAR off, `DiagTrack` disabled |
| `feather-background-apps` | yes | yes | Delivery Optimization peering off (`DODownloadMode=0`), Edge background mode and startup boost off, message sync off |
| `feather-deny-background-apps` | no | yes | `LetAppsRunInBackground=2`, `GlobalUserDisabled=1` (Microsoft documents possible Search side effects) |
| `feather-activity-history` | yes | yes | Activity feed publish/upload off, cross-device clipboard off |
| `feather-shell-responsiveness` | yes | yes | `StartupDelayInMSec=0`, `MenuShowDelay=200` |
| `feather-tasks` | yes | yes | Disables CEIP, compatibility, error-reporting and autochk-proxy tasks in place |
| `feather-legacy-services` | no | yes | Retail demo, remote registry, media sharing, fax and WAP push disabled |
| `feather-lowram-services` | no | yes | Search indexing (`WSearch`) and `SysMain` disabled |
| `feather-lowram-tasks` | no | yes | Feedback and disk-diagnostic tasks disabled |
| `feather-ultra-services` | no | no (Ultra only) | `TrkWks`, `PcaSvc` and `DPS` disabled |
| `feather-gaming-tuned` | no | no | Game Mode on, Game Bar tips off, background recording off; Xbox stack kept |
| `feather-privacy-hardened` | no | no | Location, input personalization, speech model updates, sensitive app permissions, setting sync, Start recommendations, Edge sync/cookies and OneSettings off |

Additionally the recipes select upstream options that remove promotional and
optional apps, suppress ads/Copilot/Widgets, turn off web search while keeping
local search, trim Edge promotional UI, skip the OOBE privacy screen, and run
supported component cleanup.

## Why these are safe (and where they are not)

- **Telemetry.** Required security and update traffic is not blocked; Windows
  Update and Defender are untouched. `AllowTelemetry=0` is fully honored only
  on Enterprise/Education; Pro/Home fall back to Required. The service disable
  is separately documented and restorable with
  `sc config DiagTrack start= auto`.
- **Background apps.** Foreground apps, notifications and the push service
  remain. Users can re-enable background permissions in Settings. Some Store
  apps may not update in the background.
- **Activity history / clipboard.** Local clipboard history stays; only
  cross-device sync is disabled.
- **Scheduled tasks.** The task XML is edited, not deleted, and keeps its
  UTF-16 encoding. Restore by setting `<Enabled>true</Enabled>`.
- **Low-RAM services.** Start-menu search still opens, but indexed local
  results degrade without `WSearch`, and prefetching stops without `SysMain`.
  These are the deliberate low-RAM tradeoffs and are not in Balanced.
- **Legacy services.** Fax and media sharing are unused on most systems but
  real on some hardware. Restore commands are in the service matrix.

## Storage

- One edition is exported, compact installation is requested in the answer
  file, and the final install image uses recovery compression.
- The engineering target is an installed system that fits in 8 GiB where
  technically feasible. The audit measures the pre-first-boot applied
  footprint; Compact OS can make the post-setup footprint smaller, but that can
  only be confirmed in a VM. Feather11 does not claim the target is met without
  a measurement.
- Superseded components are cleaned with `/StartComponentCleanup` **without**
  `/ResetBase`, so installed updates can still be uninstalled.
- The Low-RAM recipe omits the optional `.NET 3.5` setup payload from the ISO;
  Balanced keeps it so .NET 3.5 can be enabled later from the same media.
- No WinSxS folder is deleted by hand and no language, font, driver or
  recovery payload is removed by the shipped recipes.

## Rejected on purpose

| Change | Why rejected |
| --- | --- |
| Core pruning / `/ResetBase` | Irreversible; breaks servicing and recovery |
| Defender, firewall or Windows Update removal | Security and supportability |
| `edge-files` (WebView2) | Breaks many applications |
| WOW64, .NET, IME, speech, print-driver removal | Compatibility and accessibility |
| `device-encryption` disable | Weakens default disk encryption |
| `hardware-bypass` in shipped recipes | Not a performance optimization |
| Reserved-storage removal by default | Updates can fail when space is short |
| Removing shell animations or visual effects | The goal is a modern, usable Windows 11 |
| Random service disabling | No evidence, high risk |

## How to restore

- Services: `sc config <name> start= <auto|demand|disabled>`.
- Tasks: set `<Enabled>true</Enabled>` in
  `C:\Windows\System32\Tasks\<task path>`.
- Policies: delete the value or set it to the Windows default; each value is
  listed in the privacy map with its restore action.
- Apps: reinstall from the Microsoft Store.
- Rebuild a different profile: use `feather11-balanced.json` instead of the
  low-RAM recipe.

## Verification

- `tests/Feather11.Tests` asserts protected services, protected registry areas,
  deterministic policies, no conflicts, reversible task edits and recipe
  safety.
- `feather/scripts/Test-FeatherRepository.ps1` validates the recipes and the
  guard policy.
- The offline audit records the actual final values from the built image.
