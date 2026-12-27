# Feather11 RAM Benchmark Strategy

Target idle RAM: 600 MB or less. Current ISO: ~5.89 GiB. Idle RAM is NOT TESTED in CI; all numbers require real VM runs per VM-TESTING.md.

## Measurement methodology

Follow `feather/docs/VM-TESTING.md` and run `feather/scripts/Measure-FeatherVM.ps1` inside the guest VM.

### Test matrix

1. Test at 4096 MB and 8192 MB RAM first (fixed, no dynamic memory).
2. Then test at 3072 MB and 2048 MB RAM to validate the 600 MB target under pressure.
3. Same source ISO, edition, build, hypervisor, vCPU (4, fixed), disk (64 GB fixed) for every run.
4. Interleave runs (Tiny11, Feather11, Tiny11, Feather11) to reduce host drift.

### Sampling window

- Warmup: 10 minutes after login before sampling begins (in addition to the post-install settling in VM-TESTING.md step 5).
- Sample: 10 minutes, every 5 seconds, after warmup.
- Measure at 5 min, 10 min and 15 min after login within the sampling window.
- Repeat each run after a reboot (run 1 and run 2); report the median of repeated runs.
- Do not interact with the VM during the run. Leave the console session connected and signed in; do not lock the screen or use RDP.

### Counters and metrics (sampled separately, never averaged together as one number)

| Metric | Source | What it tells you |
|---|---|---|
| Working set | `Get-Process` per-process `WorkingSet` + `Win32_PerfRawData_PerfOS_Memory` | Physical RAM actively used by each process |
| Available MBytes | `Get-Counter '\Memory\Available MBytes'` | Physical RAM the system can hand out right now (free + standby) |
| Committed Bytes | `Get-Counter '\Memory\Committed Bytes'` | Commit charge backed by RAM or pagefile |
| Standby/cache | `Win32_PerfRawData_PerfOS_Memory` (standby cache lists) | Cached file data, counts as available, not pressure |
| Memory compression | `Win32_PerfRawData_PerfOS_Memory` compressed bytes | Compressed pages in memory store |
| Paged pool | `Win32_PerfRawData_PerfOS_Memory` paged pool bytes | Kernel memory that can be paged out |
| Non-paged pool | `Win32_PerfRawData_PerfOS_Memory` non-paged pool bytes | Kernel memory that must stay in RAM |
| Process count | `Get-Process` count per sample | Number of resident processes |
| Running services | `Get-Service | Where Status -eq Running` | Resident services |

Read available and standby together: low available with large standby is mostly cache. A real improvement shows up as lower committed memory, lower active working set, or lower CPU -- not just more cache.

## RAM optimization strategy by category

### Startup apps

Stop processes from auto-starting at login and staying resident.

- `feather-ram-minimal-startup`: disables OneDrive auto-launch (`Policies\Microsoft\Windows\OneDrive\DisableFileSyncNGSC=1`) and the `Microsoft\Windows\OneDrive\OneDriveAutoLaunch` scheduled task.
- `feather-shell-instant`: suppresses search box suggestions, stops tracking recently used programs, disables OEM/subscribed content delivery.
- `feather-background-apps`: turns off Delivery Optimization peering, Edge background mode and startup boost.
- `feather-deny-background-apps`: force-denies background execution to packaged apps (`LetAppsRunInBackground=2`, `GlobalUserDisabled=1`).

### Background services

Disable optional services that run resident at idle, outside the protected list.

- `feather-lowram-services`: disables WSearch (indexing), SysMain (prefetch), DiagTrack and ~25 other optional services.
- `feather-legacy-services`: disables RetailDemo, RemoteRegistry, WMPNetworkSvc, Fax, dmwappushservice.
- `feather-ram-aggressive-services`: disables MapsBroker, Spooler, WalletService, XblAuthManager, XblGameSave, XboxNetApiSvc.
- No ProtectedService is ever touched (see `FeatherCatalog.ProtectedServices`).

### Scheduled tasks

Disable scheduled tasks that launch resident processes or run periodic background work.

- `feather-tasks`: disables CEIP, compatibility, error-reporting and autochk-proxy tasks.
- `feather-lowram-tasks`: disables feedback, disk-diagnostic and startup-app tasks.
- `feather-ram-minimal-startup`: disables OneDriveAutoLaunch.
- Task XML is rewritten in place with `Enabled=false`; files are kept for restore.

### Background Windows apps

Stop packaged apps from running background work.

- `feather-deny-background-apps`: `LetAppsRunInBackground=2` (force deny), `GlobalUserDisabled=1`.
- `feather-background-apps`: Edge background mode and startup boost off, message sync off.
- `feather-activity-history`: activity feed and cross-device clipboard sync off.

### Diagnostic activity

Reduce diagnostic telemetry and error-reporting processes.

- `feather-telemetry-off`: `AllowTelemetry=0`, Error Reporting off, AppCompat inventory off, DiagTrack disabled.
- `feather-privacy-hardened`: further reduces optional diagnostics and cloud content.
- `feather-tasks`: disables telemetry/CEIP/error-reporting scheduled tasks.

### Preinstalled apps

Remove promotional and optional apps that run background agents or startup entries.

- Recipe removes: Copilot, Outlook, Teams, Xbox, News/Weather, Office promos, Clipchamp, Solitaire, Phone, Feedback, DevHome, social apps, Maps, Quick Assist, OEM, media, camera, legacy, XPS, Work Folders, ads, Copilot, Widgets, search web, OneDrive, OOBE, recall.
- `feather-shell-instant`: disables ContentDeliveryManager (Spotlight, OEM preinstalled apps, silent installs).

### Optional components

Components whose runtime presence adds resident memory.

- `search`: disables web search and Cortana; local search and index remain (WSearch service still controlled separately).
- `edge`: Edge startup boost and background mode off; WebView2 preserved for compatibility.
- `widgets`: disables the widgets panel (supplemented by `feather-ram-reduce-shell-overhead`).

### Memory-heavy processes

Processes that contribute most to idle working set.

- `SearchIndexer.exe` (WSearch) -- disabled in Low-RAM via `feather-lowram-services`.
- `SysMain.exe` (Superfetch) -- disabled in Low-RAM via `feather-lowram-services`.
- `OneDrive.exe` -- disabled via `feather-ram-minimal-startup`.
- `SearchHost.exe`, `SearchIndexer.exe` -- reduced by disabling web search and search suggestions.
- `WidgetService.exe`, `WindowsCopilot.exe` -- reduced by `feather-ram-reduce-shell-overhead`.
- `svchost.exe` groups hosting disabled services -- reduced by service disables above.

### Shell overhead

Reduce resident shell components without removing visual effects.

- `feather-ram-reduce-shell-overhead`: disables Copilot (`TurnOffWindowsCopilot=1`) and widgets/feeds panel (`Feeds\PanelEnabled=0`).
- `feather-shell-instant`: removes startup delay, menu delay, search box suggestions, recent-program tracking.
- Visual effects and animations are preserved (rejected: removing shell animations or visual effects).

## Estimated RAM contribution by option

These are qualitative estimates, not measurements. Real numbers require VM runs per VM-TESTING.md.

| Option | Estimated contribution | Confidence |
|---|---|---|
| `feather-lowram-services` (WSearch + SysMain) | Highest: removes two of the largest resident services and their indexer/prefetch working sets | High |
| `feather-ram-minimal-startup` (OneDrive off) | Medium: removes OneDrive sync agent and its resident process | Medium |
| `feather-ram-aggressive-services` (6 optional services) | Medium: removes MapsBroker, Spooler, WalletService, Xbox Live services | Medium |
| `feather-ram-reduce-shell-overhead` (Copilot + widgets off) | Medium: removes Copilot and widgets shell components | Medium |
| `feather-ram-disable-hibernation` | Low for idle RAM (mostly disk/hiberfil); prevents hiberfil.sys from occupying RAM-backed store | Low |
| `feather-telemetry-off` + `feather-tasks` + `feather-lowram-tasks` | Low-Medium: removes telemetry collectors and periodic wake-ups | Medium |
| `feather-deny-background-apps` | Low-Medium: reduces background app activity | Medium |
| `feather-shell-instant` | Low: reduces shell startup overhead | Low |

## What must NOT be done

These are hard prohibitions. Violating any of them invalidates the benchmark and risks an unsupported, insecure or unbootable image.

- **No pagefile disable.** The pagefile is required for commit charge and crash dump handling. Disabling it can cause out-of-commit failures and does not reduce idle RAM.
- **No memory compression disable.** Memory compression reduces the in-RAM footprint of compressed pages; disabling it increases RAM usage.
- **No Defender disable.** `WinDefend`, `WdFilter`, `WdNisSvc`, `SecurityHealthService`, `Sense` are protected services and must remain enabled.
- **No essential memory management disable.** Do not disable SysMain in a way that breaks memory management; SysMain disable is a documented Low-RAM tradeoff, not a general recommendation.
- **No standby flush.** Flushing standby lists (e.g. `EmptyStandbyList`) provides no lasting benefit and wastes CPU; standby is cache, not pressure.
- **No essential process kill.** Do not kill system processes (csrss, wininit, services, smss, etc.); they restart and cause instability.
- **No driver removal.** Do not remove device drivers; this breaks hardware support and can prevent boot.
- **No Windows Update break.** `wuauserv`, `UsoSvc`, `WaaSMedicSvc`, `BITS`, `TrustedInstaller`, `msiserver`, `sppsvc` are protected and must remain functional.
- **No WinRE removal.** `WinREAgent` and the WinRE payload are protected; recovery must remain available.

## Feasibility assessment for 600 MB idle RAM

**Status: NOT TESTED. No numbers exist yet.**

The 600 MB target requires real VM measurement. The combination of `feather-lowram-services` (WSearch + SysMain off), `feather-ram-minimal-startup` (OneDrive off), `feather-ram-aggressive-services`, and `feather-ram-reduce-shell-overhead` removes the largest resident services, startup apps and shell components. Whether this reaches 600 MB at idle on 4 GB or 2 GB RAM can only be confirmed by following VM-TESTING.md and filling the results table with actual `Measure-FeatherVM.ps1` output.

If the target is not met, the next lever is additional service tuning within the protected-services constraint, or accepting a higher target. The recipe must never cross into prohibited changes to reach the number.