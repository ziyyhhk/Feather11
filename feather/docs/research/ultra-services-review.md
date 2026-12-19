# Ultra services review - Feather11

> **Research snapshot.** This document proposes changes; it changes no recipe
> and no code. The runtime source of truth stays
> `src/Tiny11Builder.Core/FeatherCatalog.cs` and `PolicyCatalog.cs`. Where this
> document differs from them, the code is authoritative. Nothing here is
> measured.

| Field | Value |
| --- | --- |
| Project | Feather11 (Windows 11 image builder fork of Tiny11 Builder) |
| Branch | `feather11-lowram-v0.2.0` |
| Owner roles | Service Optimization Engineer (5), Startup Process Optimization Engineer (6), Scheduled Task Optimization Engineer (7), Windows Security Engineer (24) |
| Contract | [`feather/config/feather-options.md`](../../config/feather-options.md) |
| Baseline recipe | [`feather11-low-ram.json`](../../recipes/feather11-low-ram.json) - 37 options |
| Runtime sources | `src/Tiny11Builder.Core/FeatherCatalog.cs`, `src/Tiny11Builder.Core/PolicyCatalog.cs` |
| Supporting research | [`service-task-risk-matrix.md`](service-task-risk-matrix.md), [`privacy-policy-map.md`](privacy-policy-map.md), [`OPTIMIZATIONS.md`](../OPTIMIZATIONS.md) |
| Date | 2026-12-19 |
| Status | Research complete. Static review only: no build, no VM run, no numbers. |

## Method and conventions

The question is narrow: **which additional service or policy changes can
plausibly return RAM on a 2-4 GB machine, on top of the existing low-RAM
recipe, without turning into random debloat?** A name only enters the
recommended set if it has a stated purpose, a known dependency chain, a
described breakage, a qualitative memory direction, a risk level and a restore
command.

- **Only automatic services can return idle RAM.** A manual or trigger-start
  service has no process at idle, so disabling it changes behavior without
  changing idle memory. Those rows are kept and marked negligible.
- **svchost sharing matters.** Many services share one `svchost.exe` group.
  Disabling one service may free nothing if the group still runs for another,
  so every memory statement is a *direction*, never a size.
- **Per-user services** (`OneSyncSvc`, `UserDataSvc`, `CDPUserSvc`,
  `WpnUserService`) have a template service plus per-user instances named
  `<name>_<SID>`. An offline `Start=4` stops new instances at the next logon;
  running instances end at logoff or reboot.
- **`obs`** means the value was observed on the host used to write this
  document (Windows 10 Home Single Language, already customized). It is never
  treated as a Windows 11 default; it only confirms names, dependencies and
  start classes.
- **`UNVERIFIED`** means the claim was not confirmed against a Microsoft
  primary source in this pass.
- **Cost class**: **A** = automatic/resident (real cost), **M** =
  manual/trigger (negligible), **A/M** = automatic but per-user, shared or
  on-demand, **P** = protected (never touched).
- **No numbers are claimed.** "Frees memory" means the direction implied by
  removing a resident process, not a measured value.
- **Restore commands** use `sc.exe config <name> start= <auto|delayed-auto|demand|disabled>`
  (the space after `=` is required) from an elevated prompt. A disabled
  service needs a restart to come back.
- Service `Start` values: `2` Automatic, `3` Manual, `4` Disabled.

Sources reused from the service matrix: [SG] Microsoft Learn - *Security
guidelines for system services in Windows Server 2016*; [CONN] Microsoft Learn
- *Manage connections from Windows OS components to Microsoft services*;
[DIAG] Microsoft Learn - *Configure Windows diagnostic data*; [WER] Microsoft
Learn - *Windows Error Reporting*; [SEARCH] Microsoft Learn - *Windows Search*;
[RT] Microsoft Learn - *How to set up a Device for Real-Time Performance*;
[FEATHER] this repository's contract. Service descriptions in quotes come from
the service's own documented description ([SG] where it covers the service).

## Baseline - what the low-RAM recipe already handles

These are **out of scope** for this review because the low-RAM recipe already
selects the option that changes them:

| Area | Option | Effect |
| --- | --- | --- |
| Telemetry collector | `feather-telemetry-off` | `DiagTrack` disabled; diagnostic-data, feedback, WER, AppCompat inventory policies |
| Legacy optional services | `feather-legacy-services` | `RetailDemo`, `RemoteRegistry`, `WMPNetworkSvc`, `Fax`, `dmwappushservice` disabled |
| Largest low-RAM pair | `feather-lowram-services` | `WSearch` and `SysMain` disabled |
| Telemetry/CEIP tasks | `feather-tasks`, `feather-lowram-tasks` | Nine tasks disabled in place |
| Maps | upstream `maps` (selected) | `MapsBroker` disabled because the Maps apps are removed |
| Xbox | upstream `xbox` (selected) | `XblAuthManager`, `XblGameSave`, `XboxNetApiSvc` disabled because the Xbox apps are removed |
| Phone apps | upstream `phone` (selected) | Phone Link / CrossDevice apps removed (their `PhoneSvc` host is reviewed below) |
| Background execution | `feather-background-apps`, `feather-deny-background-apps` | Delivery Optimization peering, Edge background mode/startup boost, message sync, packaged-app background denial |
| Activity history / shell delays | `feather-activity-history`, `feather-shell-responsiveness` | Activity publication/upload, cross-device clipboard, startup/menu delays |

After this, the two largest remaining resident service costs are the print
spooler and the protected push-notification service. Most of the names left
are manual or trigger-start. That is why the recommended addition below is
small.

## 1. Candidate services

Order follows the brief: the named services first, then the extra services
this review judged relevant. Every restore command restores the documented
start class; where the Windows 11 client value is unverified, the command is
marked accordingly.

| Service name | Display name | Purpose | Default start type | Dependencies | What breaks if disabled | Memory direction (cost class) | Recommendation | Restore command |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `CDPSvc` | Connected Devices Platform Service | Connected Devices Platform: discovery and connectivity for Nearby Sharing, Phone Link/cross-device experiences and shell app actions. Per-user companion `CDPUserSvc_<SID>` | `Automatic (Delayed)` (`obs`); Windows 11 client `UNVERIFIED` | `ncbservice` (`obs`); RPC implicit | Nearby Sharing, Phone Link/device linking, shared experiences and apps that use the CDP APIs; per-user CDP instances lose their host | **A/M** - automatic-delayed, shared svchost. Direction: frees a modest resident process only if the group goes idle. Not a clear win | **Keep** - shared shell platform, broad and hard-to-predict breakage | `sc.exe config CDPSvc start= delayed-auto` |
| `PcaSvc` | Program Compatibility Assistant Service | Watches installers and programs for known compatibility problems, applies compatibility mitigations and reports them | Manual (`obs`), frequently running through app-compat triggers; Windows 11 `UNVERIFIED` | `RpcSs` (`obs`) | PCA mitigations and prompts for legacy installers/apps; some old programs may need a manual compatibility mode | **A/M** - resident while app-compat activity runs. Direction: frees a small resident process | **Ultra-only** - low visible loss on a minimal machine | `sc.exe config PcaSvc start= auto` (use `demand` if the image default is Manual) |
| `TrkWks` | Distributed Link Tracking Client | Maintains links between NTFS files within a computer or across computers (shortcuts, OLE links) | Automatic [SG] | `RpcSs` (`obs`) | Link tracking/repair when files or volumes move; some backup/restore link repair | **A** - automatic resident. Direction: frees a small resident process and its background work | **Ultra-only** - near-invisible loss | `sc.exe config TrkWks start= auto` |
| `WalletService` | WalletService | Hosts objects used by wallet clients [SG] | Manual [SG] | RPC implicit; none listed (`obs`) | Legacy wallet clients; effectively nothing on current Windows | **M** - no idle process. Direction: none measurable | **Keep** | `sc.exe config WalletService start= demand` |
| `wisvc` | Windows Insider Service | Supports Windows Insider Preview flighting [SG] | Manual [SG] | `rpcss` (`obs`) | Insider Preview enrollment and builds | **M** - no idle process | **Keep** - already a no-op on released builds | `sc.exe config wisvc start= demand` |
| `diagnosticshub.standardcollector.service` | Microsoft (R) Diagnostics Hub Standard Collector Service | Collects real-time ETW events and processes them for diagnostics [SG] | Manual [SG] | None listed (`obs`) | Visual Studio diagnostics/profiling and ETW-based tooling | **M** - no idle process | **Keep** | `sc.exe config diagnosticshub.standardcollector.service start= demand` |
| `lfsvc` | Geolocation Service | Monitors system location and manages geofences [SG] | Manual [SG]; `Disabled` (`obs`) on the customized writing host, not a default | `RpcSs` (`obs`) | Geolocation and geofences for Maps, Weather, browsers with location allowed, Find my device [SG] | **M** - trigger-start. Direction: negligible unless a location app runs | **Keep** - no idle RAM win; location on/off is a privacy choice (section 3) | `sc.exe config lfsvc start= demand` |
| `WbioSrvc` | Windows Biometric Service | Brokers fingerprint/face hardware for Windows Hello and apps | Manual (`obs`); Windows 11 `UNVERIFIED` | `RpcSs` (`obs`); biometric driver stack | Windows Hello biometric sign-in, fingerprint readers in apps | **M** - trigger-start; pays only when biometrics are used | **Keep** - a sign-in method, not a RAM lever | `sc.exe config WbioSrvc start= demand` |
| `SensrSvc` | Sensor Service | Manages sensors: orientation, ambient light and others | Manual (`obs`) | None listed (`obs`); sensor drivers | Auto-rotate on convertibles/tablets, adaptive brightness, sensor apps | **M** - trigger-start | **Keep** | `sc.exe config SensrSvc start= demand` |
| `PhoneSvc` | Phone Service | Manages telephony state on the device [SG] | Manual [SG] | `RpcSs` (`obs`) | Phone Link calls and modern VoIP apps [SG]. The `phone` option already removed Phone Link/CrossDevice, so mostly VoIP remains | **M** - no idle process | **Keep** | `sc.exe config PhoneSvc start= demand` |
| `Spooler` | Print Spooler | Spools print jobs and handles interaction with printers [SG] | Automatic [SG] | `RPCSS` (`obs`); print drivers | Printing, print-to-PDF/XPS, printer discovery and apps that enumerate printers. Print-driver removal is forbidden by the contract | **A** - automatic resident; the largest remaining candidate. Direction: frees a real resident process | **Keep** by default - printing is a core desktop function. An explicit opt-in disable is defensible only when the user confirms the machine never prints | `sc.exe config Spooler start= auto` |
| `DPS` | Diagnostic Policy Service | Problem detection, troubleshooting and resolution for Windows components | Automatic (`obs`); Windows 11 `UNVERIFIED` | None explicit (`obs`); RPC implicit | Windows troubleshooters (network/audio/update), problem reports and some support diagnostics. Event Viewer and manual logs remain | **A** - automatic resident. Direction: frees a small resident process | **Ultra-only** - only diagnostics are lost | `sc.exe config DPS start= auto` (`delayed-auto` if the image default is delayed) |
| `WdiServiceHost` | Diagnostic Service Host | Hosts diagnostics that must run as LocalService | Manual (`obs`) | None listed (`obs`); used by DPS scenarios | Diagnostics that run in LocalService | **M** - starts only when a diagnostic runs | **Keep** | `sc.exe config WdiServiceHost start= demand` |
| `WdiSystemHost` | Diagnostic System Host | Hosts diagnostics that must run as LocalSystem | Manual (`obs`) | None listed (`obs`) | Diagnostics that require SYSTEM | **M** - starts only when a diagnostic runs | **Keep** | `sc.exe config WdiSystemHost start= demand` |
| `OneSyncSvc` | Sync Host | Synchronizes mail, contacts, calendar and other user data; per-user `OneSyncSvc_<SID>` | `Automatic (Delayed)` (`obs`), per user; Windows 11 `UNVERIFIED` | Per-user profile; related `UnistoreSvc`/`UserDataSvc` | Mail/Calendar/People sync and apps that depend on it; Microsoft states dependent apps will not work properly when it is not running | **A/M** - automatic-delayed, per user. Direction: frees a per-user host when it would run | **Keep** - broad app-data breakage; background denial already limits its work. Defensible only on a machine with no sync apps | `sc.exe config OneSyncSvc start= delayed-auto` (template; running per-user instances end at logoff) |
| `UserDataSvc` | User Data Access | Gives apps access to structured user data (contacts, calendar, messages); per user | Manual (`obs`) | `UnistoreSvc` (`obs`) | UWP apps that read user data | **M** - demand, per user | **Keep** | `sc.exe config UserDataSvc start= demand` |
| `WpnService` | Windows Push Notifications System Service | Hosts the notification platform and the connection to the Windows Push Notification Service | Automatic (`obs`); protected | `rpcss` (`obs`); per-user `WpnUserService` | All push notifications, live tiles, notification delivery and some app updates | **P** - protected and automatic | **Never** - on the contract's protected list (notifications) | Not changed. Emergency only: `sc.exe config WpnService start= auto` and `sc.exe config WpnUserService start= auto` |
| `PrintNotify` | PrintNotify | Printer extensions and notifications | Manual (`obs`) | `RpcSs` (`obs`) | Printer status/notification extensions while printing | **M** - runs only around printing | **Keep** | `sc.exe config PrintNotify start= demand` |
| `DoSvc` | Delivery Optimization | Downloads Windows Update, Store and other content; peering is already off via `feather-background-apps` | Manual (`obs`); Windows 11 `UNVERIFIED` | `rpcss` (`obs`) | Windows Update and Store downloads (slower or fallback), app installs | **A/M** - starts for downloads, not a steady idle service. Direction: not worth the update risk | **Keep / never as a RAM lever** - it is the update download path | `sc.exe config DoSvc start= demand` (or the image default) |
| `ShellHWDetection` | Shell Hardware Detection | Provides notifications and AutoPlay for hardware events (removable media, devices) | Automatic (`obs`) | `RpcSs` (`obs`) | AutoPlay, removable-device notifications and some USB/device handling | **A** - automatic resident. Direction: frees a small process | **Keep** - small win, real device breakage | `sc.exe config ShellHWDetection start= auto` |

Notes on section 1:

- **Automatic vs manual decides the list.** Of the required names only
  `TrkWks`, `Spooler`, `DPS`, `WpnService`, `OneSyncSvc` and `CDPSvc` are
  automatic on the writing host. `Spooler` (printing) and `WpnService`
  (protected) stay; `OneSyncSvc` and `CDPSvc` have broad app/shell consumers;
  `TrkWks` and `DPS` are the two clean wins, and `PcaSvc` joins them because it
  is resident while app-compat work runs.
- **`lfsvc`, `WbioSrvc`, `SensrSvc`, `WalletService`, `wisvc`,
  `diagnosticshub.standardcollector.service`, `PhoneSvc`, `WdiServiceHost`,
  `WdiSystemHost`, `PrintNotify` and `UserDataSvc` are kept even though a
  debloat script would happily disable them.** They are manual or trigger
  start: at idle they hold no memory, so disabling them is behavior change
  without a RAM return.
- `W32Time`, `bthserv` and `WlanSvc` were checked as adjacent names and are
  kept or rejected for the same reasons: `W32Time` and `bthserv` are manual
  (time sync, Bluetooth), and `WlanSvc` is automatic but is the Wi-Fi stack
  (networking - always rejected, section 4).
- Observed start types come from one customized Windows 10 host. **Windows 11
  client defaults are `UNVERIFIED`**; confirm them on the target image before
  shipping, and make the restore command match the image default.
- `WpnService` is the only name here that is contract-protected. It is listed
  so the "never" is explicit, not because it was a serious candidate.

## 2. Recommended `feather-ultra-services` policy set

Status: **proposal only.** If adopted, this would be a new Feather option
(`feather-ultra-services`) selected by an Ultra profile that builds on
`feather11-low-ram.json`. It is written through the same `Service` +
`Disable` path as `feather-legacy-services` and `feather-lowram-services`:
`{ControlSet}\Services\<name>` `Start` = `4` in the SYSTEM hive
(`FeatherCatalog.PoliciesForOption`). This document does not add the option to
the contract, the C# catalog, the tests, the validator or any recipe.

An empty set is a valid answer: after the low-RAM recipe the remaining
automatic services are small. The three entries below are the smallest set I
can defend with a named purpose each. If any entry is contested, drop it
rather than add another.

| Service | Start written | Why it is in the set | Breakage accepted | Risk | Restore |
| --- | --- | --- | --- | --- | --- |
| `TrkWks` | `4` (Disabled) | Automatic NTFS link-tracking work with near-invisible user impact | Shortcut/OLE link repair on moves; some backup link repair | Low | `sc.exe config TrkWks start= auto` |
| `PcaSvc` | `4` (Disabled) | Resident compatibility assistant; only legacy-app mitigations and prompts are lost | Old installers/apps may need a manual compatibility mode | Low-Medium | `sc.exe config PcaSvc start= auto` (or `demand` if that is the image default) |
| `DPS` | `4` (Disabled) | Automatic diagnostics host; only troubleshooters and problem reports are lost | Windows troubleshooters (network/audio/update) and problem reports do not run; Event Viewer remains | Low | `sc.exe config DPS start= auto` (or `delayed-auto` if that is the image default) |

Guard check: none of the three appears in
`feather/config/guard-policy.json` `protectedServices`, and each change is a
`Service` `Start` value - the only ExpertAction kind and mode the guard allows.
All three are reversible from an elevated prompt.

What is deliberately **not** in the set: `Spooler` (printing), `OneSyncSvc`
(app-data sync), `CDPSvc` (shared shell platform), `DoSvc` (update path),
`ShellHWDetection` (devices), and every manual/trigger service above.

## 3. Ultra-only policy candidates

The existing policy surface is already dense: `feather-telemetry-off`,
`feather-background-apps`, `feather-deny-background-apps`,
`feather-activity-history`, `feather-shell-responsiveness` plus the upstream
`ads`, `privacy`, `copilot`, `widgets`, `search`, `edge`, `oobe`, `maps`,
`xbox` and `onedrive` options. The question is whether anything left has a
defensible *RAM* purpose.

| Candidate | Hive / registry path | Value name and data | Default | Assessment / tradeoff | Decision |
| --- | --- | --- | --- | --- | --- |
| Store automatic updates | SOFTWARE `Policies\Microsoft\WindowsStore` | `AutoDownload` REG_DWORD `2` (off; `4` = on) | `4` (enabled) | Stops background app downloads/installs and their transient CPU/disk/RAM spikes. Remaining Store apps, including security fixes, update only when the user opens the Store. ADMX mapping to be re-verified before shipping (`UNVERIFIED`) | **Opt-in only, not in the default set.** The effect is transient, not idle RAM, and stale apps are a security cost |
| Location | SOFTWARE `Policies\Microsoft\Windows\LocationAndSensors` | `DisableLocation` REG_DWORD `1` | `0` | Disables location for Find My Device, Maps, Weather, browsers and automatic time zone. `lfsvc` is trigger-start, so the idle RAM change is negligible | **Reject as a RAM change.** It is a legitimate privacy/functional choice, and the privacy map already documents it as deliberately not changed |
| Feedback leftovers | default user NTUSER.DAT `Software\Microsoft\Siuf\Rules` | `NumberOfSIUFInPeriod` REG_DWORD `0`, `PeriodInNanoSeconds` REG_DWORD `0` | Not set | Redundant: `DoNotShowFeedbackNotifications=1` and the SIUF tasks are already applied | **Reject - redundant** |
| Search leftovers | SOFTWARE `Policies\Microsoft\Windows\Windows Search` | `AllowSearchToUseLocation` REG_DWORD `0` (example) | Not set | Local search already loses its index (`WSearch` disabled in low-RAM), web search is already off, and removing the search UI breaks the Start menu. This value is a privacy nicety with no RAM effect | **Reject - no additional RAM lever** |
| Suggestions / tips leftovers | SOFTWARE `Policies\Microsoft\Windows\CloudContent` | `DisableSoftLanding` REG_DWORD `1` (example) | Not set | Mostly duplicate of the `ads` option's CloudContent values; the background activity is already off | **Reject - duplicate** |
| Delivery Optimization leftovers | SOFTWARE `Policies\Microsoft\Windows\DeliveryOptimization` | `DODownloadMode` already `0` | `1` | Already handled by `feather-background-apps`; further values would not reduce idle RAM | **Reject - already handled** |

Conclusion: **no additional policy is recommended for the default Ultra
set.** The only candidate with a real resource purpose is Store automatic
updates, and it is a transient-spike tradeoff rather than an idle-RAM change,
so it stays an explicit opt-in. If a future Ultra recipe wants a single
policy, that is the one to document in the recipe, with the security caveat.

## 4. Rejected list

These are rejected for every profile, not only Ultra. The first nine rows are
the mandatory categories; the last rows are names this review examined and
kept for other reasons.

| Category | Services / areas | Why it is always rejected |
| --- | --- | --- |
| Defender / security | `WinDefend`, `WdFilter`, `WdNisSvc`, `SecurityHealthService`, `Sense`, `mpssvc`, `BFE`; Defender policy keys | Malware and network protection. Disabling is a security regression, not an optimization, and the guard forbids it |
| Windows Update / servicing | `wuauserv`, `UsoSvc`, `WaaSMedicSvc`, `BITS`, `TrustedInstaller`, `msiserver`, `sppsvc`; `DoSvc` as the download path; UpdateOrchestrator and servicing tasks | An unpatched machine is a security and support hazard. The guard forbids the services and the WindowsUpdate policy keys |
| WinRE / recovery | `WinREAgent`, `VSS`, System Restore, the WinRE payload | No recovery from a bad update or driver. The contract forbids removing it |
| Audio | `Audiosrv`, `AudioEndpointBuilder` | Core functionality for every app; the cost is small and always needed |
| Networking | `Dhcp`, `Dnscache`, `NlaSvc`, `netprofm`, `Wcmsvc`, `Nsi`, `WlanSvc`, `LanmanServer`, `LanmanWorkstation` | Connectivity, updates, Defender and activation all depend on it |
| Input / accessibility | `TabletInputService`, text-input services, touch keyboard/pen services, `camsvc` | Touch, pen, keyboard and camera are core input; accessibility must not be traded for RAM |
| Notifications | `WpnService`, `WpnUserService` | Protected. Apps and the shell depend on the push platform; disabling breaks notifications without a meaningful RAM win |
| Boot / core | `RpcSs`, `RpcEptMapper`, `DcomLaunch`, `BrokerInfrastructure`, `SystemEventsBroker`, `gpsvc`, `ProfSvc`, `UserManager`, `Power`, `PlugPlay`, `CoreMessagingRegistrar`, `Themes`, `EventLog`, `Schedule`, `LSM`, `SamSs`, `CryptSvc`, `StateRepository`, `AppXSvc`, `ClipSVC`, `Winmgmt` | Boot, logon, COM/RPC, servicing and the shell. Disabling bricks the image or breaks servicing |
| Licensing / activation | `sppsvc`; `SoftwareProtectionPlatform`, `SPP`, `SL` and `Licensing` registry keys | Activation must keep working. The guard forbids writes to these keys |
| Kept, not rejected as a feature | `Spooler`, `OneSyncSvc`, `CDPSvc`, `ShellHWDetection`, `lfsvc`, `WbioSrvc`, `SensrSvc`, `PhoneSvc`, `WalletService`, `wisvc`, `diagnosticshub.standardcollector.service`, `WdiServiceHost`, `WdiSystemHost`, `PrintNotify`, `UserDataSvc`, `W32Time`, `bthserv` | Automatic-but-costly or manual/trigger services with a real consumer. Disabling them changes behavior without returning idle RAM, or breaks printing/sync/devices/sign-in |

The protected list in `feather/config/feather-options.md` is a minimum, not an
exhaustive definition (the same comment is in `FeatherCatalog.cs`). This
review rejects anything that serves the same function even when it is not
literally listed, such as `WlanSvc` for networking or `DoSvc` for updates.

## 5. Measurement status

**No RAM effect is measured in this document.** Every "frees" or "negligible"
statement is a direction derived from the service's start class and purpose,
not a number. Idle RAM, process working set and boot time can only be measured
on a booted VM (`feather/docs/VM-TESTING.md`) with the reporting script
(`feather/scripts/Measure-FeatherVM.ps1`). The numbers for this proposal come
from a future VM run that compares the Ultra image with the Low-RAM image on
the same hardware; until that run exists this document claims no MB figure and
no percentage. The expected direction is a small idle-RAM reduction from
`TrkWks`, `PcaSvc` and `DPS`; the magnitude may be within VM noise.

## Open questions

1. Confirm the Windows 11 client default start types for `PcaSvc`, `DPS`,
   `CDPSvc`, `OneSyncSvc` and `DoSvc` on a real image before shipping, and
   align each restore command with the image default.
2. Decide whether `DPS` and `PcaSvc` are acceptable losses for the target user,
   or whether `TrkWks` alone is the whole set.
3. If the option is accepted: add `feather-ultra-services` to the contract,
   `FeatherCatalog.cs`, the guard tests, the PowerShell validator and an Ultra
   recipe - none of which this document changes.
4. Re-verify the Microsoft Store `AutoDownload` ADMX mapping before any
   opt-in policy is shipped.
5. Run the VM comparison and record real idle-RAM figures with hardware and
   method.
