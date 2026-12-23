# v0.3.0 services and scheduled tasks

> **Research and proposal snapshot.** This document audits what Feather11
> disables today and proposes what v0.3.0 may add. It changes no recipe, no
> code, no test and no validator. The runtime source of truth stays
> `src/Tiny11Builder.Core/FeatherCatalog.cs` and `PolicyCatalog.cs`; where this
> document differs from them, the code is authoritative.

> **No RAM effect is measured in this document.** Every "frees", "small" or
> "negligible" statement is a *direction* inferred from a service's start class,
> purpose and svchost sharing, never a number. No VM was booted, no memory
> counter was sampled, and no MB figure or percentage appears below. Real
> figures require the procedure in `feather/docs/VM-TESTING.md` and
> `feather/scripts/Measure-FeatherVM.ps1` run on the same hardware.

| Field | Value |
| --- | --- |
| Project | Feather11 (Windows 11 image builder, fork of Tiny11 Builder) |
| Branch | `feather11-v0.3.0-optimization` |
| Role | Service and Scheduled-Task Engineer (subagent 3 of 10) |
| Profiles | `Balanced Gaming`, `Low-RAM Gaming`, `Privacy`, `Ultra experimental` (v0.3.0 names from the task brief) |
| Contract | [`feather/config/feather-options.md`](../../config/feather-options.md) |
| Runtime sources | `src/Tiny11Builder.Core/FeatherCatalog.cs`, `src/Tiny11Builder.Core/PolicyCatalog.cs` |
| Guard | [`feather/config/guard-policy.json`](../../config/guard-policy.json) |
| Supporting research | [`service-task-risk-matrix.md`](service-task-risk-matrix.md), [`ultra-services-review.md`](ultra-services-review.md), [`low-ram-memory-analysis.md`](low-ram-memory-analysis.md), [`OPTIMIZATIONS.md`](../OPTIMIZATIONS.md) |
| Date | 2026-12-23 |
| Status | Research complete. Static review only: no build, no VM run, no measurement. |

## 0. Scope, conventions and profiles

This document covers only **services** and **scheduled tasks**. Registry
policies that do not change a service start value are covered by
`privacy-policy-map.md`; the `GameDVR` policy written by the upstream `xbox`
option is mentioned only because it belongs to the gaming surface.

Sources reused from the service matrix and the ultra review: [SG] Microsoft
Learn - *Security guidelines for system services in Windows Server 2016*;
[DIAG] Microsoft Learn - *Configure Windows diagnostic data*; [CONN] Microsoft
Learn - *Manage connections from Windows operating system components to
Microsoft services*; [PORTS] Microsoft Learn - *Service overview and network
port requirements*; [WER] Microsoft Learn - *Windows Error Reporting*;
[SEARCH] Microsoft Learn - *Windows Search*; [SYSMAIN] Microsoft Learn -
*SuperFetch (SysMain) service consumes CPU*; [RT] Microsoft Learn - *How to set
up a Device for Real-Time Performance*; [ADK] Microsoft Learn - *What's new in
the Windows ADK*; [FEATHER] this repository's contract; [GUARD]
`feather/config/guard-policy.json`; [CAT] `FeatherCatalog.cs`; [POL]
`PolicyCatalog.cs`; [ULTRA] `ultra-services-review.md`; [MATRIX]
`service-task-risk-matrix.md`.

Conventions:

- **Startup types** are quoted from [SG] where Microsoft documents them.
  Windows 11 client defaults are `UNVERIFIED` unless a client source was found.
- **`obs`** means the value was observed on the customized writing host used by
  the earlier research documents (Windows 10, not the target OS). It confirms
  names and start classes only, never Windows 11 defaults.
- **`UNVERIFIED`** means the claim was not confirmed against a Microsoft
  primary source in this pass.
- **Start values** in the SYSTEM hive: `2` Automatic, `3` Manual,
  `4` Disabled. Feather only ever writes `Start` = `4` through a `Service` +
  `Disable` action.
- **Restore commands** assume an elevated prompt and the space after `=`:
  `sc.exe config <name> start= <auto|delayed-auto|demand|disabled>`. A disabled
  service needs a reboot (or at least a logon cycle for per-user services) to
  come back.
- **Default deny.** The checker rule in §4 is: a service or task change is
  accepted only if the exact tuple is in the allowlist. The denylist exists to
  give a clear rejection message for the dangerous categories.
- **No numbers.** Effect statements are directions, never measurements.

Profile mapping used in this document (from the v0.3.0 brief; the closest
shipped recipe is shown for reference):

| v0.3.0 profile | Closest shipped recipe today | Service/task options reachable |
| --- | --- | --- |
| `Balanced Gaming` | `feather11-balanced.json` | `feather-telemetry-off`, `feather-tasks`, upstream `maps` |
| `Low-RAM Gaming` | `feather11-low-ram.json` | the above plus `feather-legacy-services`, `feather-lowram-services`, `feather-lowram-tasks`, upstream `xbox` |
| `Privacy` | no separate recipe; upstream `privacy`/`ads` plus Feather telemetry/activity options | `feather-telemetry-off`, `feather-tasks`; no additional service disables are proposed |
| `Ultra experimental` | `feather11-ultra-lowram.json` | everything above plus `feather-ultra-services` |

## 1. Audit: what Feather11 disables today

### 1.1 Services

Every Feather service change is an offline write of
`{ControlSet}\Services\<name>` `Start` = `4` in the SYSTEM hive
([CAT]). No service is stopped, deleted or reconfigured at build time, so a
change takes effect on first boot and is reversible from an elevated prompt.

| Service | Option (profiles) | Purpose | Start written / default | Dependents | What breaks | Rollback |
| --- | --- | --- | --- | --- | --- | --- |
| `DiagTrack` | `feather-telemetry-off` (Balanced Gaming, Low-RAM Gaming, Privacy, Ultra) | Connected User Experiences and Telemetry: manages event-driven collection and transmission of diagnostic and usage data [SG][DIAG] | `4` / Automatic [SG]; Win11 `UNVERIFIED` | None declared; RPC implicit (`UNVERIFIED`) | Diagnostic uploads, Feedback Hub attachments, update-failure diagnostics. Windows Update and Defender keep working; Microsoft's minimum recommended level for update troubleshooting is Required diagnostic data [DIAG] | `sc.exe config DiagTrack start= auto` |
| `RetailDemo` | `feather-legacy-services` (Low-RAM Gaming, Ultra) | Retail Demo Experience (RDX) for store/display devices [ADK] | `4` / Manual (`obs`); Win11 `UNVERIFIED` | `UNVERIFIED` | Retail demo mode only | `sc.exe config RetailDemo start= demand` |
| `RemoteRegistry` | `feather-legacy-services` (Low-RAM Gaming, Ultra) | Lets remote users modify registry settings [SG] | `4` / Disabled on Windows 11 client (`UNVERIFIED`); Automatic on Server 2016 [SG] | RPC (`UNVERIFIED`) | Remote registry access used by some inventory, monitoring and enterprise agents | `sc.exe config RemoteRegistry start= disabled` (use `demand` only if the image default was Manual) |
| `WMPNetworkSvc` | `feather-legacy-services` (Low-RAM Gaming, Ultra) | Shares Windows Media Player libraries over DLNA/UPnP | `4` / Manual (`obs`); Win11 `UNVERIFIED` | `UNVERIFIED` | Media sharing and "Play to" from the WMP library | `sc.exe config WMPNetworkSvc start= demand` |
| `Fax` | `feather-legacy-services` (Low-RAM Gaming, Ultra) | TAPI fax through a local or network fax device [PORTS] | `4` / Manual (`obs`); Win11 `UNVERIFIED` | RPC; Telephony (`TapiSrv`) `UNVERIFIED` | Sending and receiving faxes | `sc.exe config Fax start= demand` |
| `dmwappushservice` | `feather-legacy-services` (Low-RAM Gaming, Ultra) | WAP push message routing [SG] | `4` / Manual [SG] | None explicit; used by the MDM stack | MDM/Intune management and Unified Write Filter on **managed** devices [SG]; nothing on an unmanaged home PC | `sc.exe config dmwappushservice start= demand` |
| `WSearch` | `feather-lowram-services` (Low-RAM Gaming, Ultra) | Content indexing, property caching and search results [SG][SEARCH] | `4` / Automatic (Delayed) on Win11 (`UNVERIFIED`) | RPC implicit; consumed by Explorer, Outlook and shell search (`UNVERIFIED`) | Index-backed search degrades: Explorer, Outlook, Start and Settings results [FEATHER]. Start-menu search still opens | `sc.exe config WSearch start= delayed-auto`, then `Start-Service WSearch` and rebuild the index |
| `SysMain` | `feather-lowram-services` (Low-RAM Gaming, Ultra) | Maintains and improves performance over time [SG]; Superfetch preloads memory. Microsoft's real-time guidance disables it for predictable latency [RT] | `4` / Automatic | None declared | Prefetch/Superfetch and preloading; app launches slow down, most on hard disks | `sc.exe config SysMain start= auto` |
| `TrkWks` | `feather-ultra-services` (Ultra) | Distributed Link Tracking: keeps NTFS file links (shortcuts, OLE) consistent [SG] | `4` / Automatic [SG] | RPC (`UNVERIFIED`) | Shortcut/OLE link repair when files or volumes move; some backup link repair | `sc.exe config TrkWks start= auto` |
| `PcaSvc` | `feather-ultra-services` (Ultra) | Program Compatibility Assistant: watches installers/apps for known compatibility problems and applies mitigations | `4` / Manual (`obs`); Win11 `UNVERIFIED` | `RpcSs` (`obs`) | PCA mitigations and prompts for legacy installers/apps; old programs may need a manual compatibility mode | `sc.exe config PcaSvc start= demand` (use `auto` if that is the image default) |
| `DPS` | `feather-ultra-services` (Ultra) | Diagnostic Policy Service: problem detection, troubleshooting and resolution | `4` / Automatic (`obs`); delayed `UNVERIFIED` | RPC implicit; diagnostic hosts `WdiServiceHost`/`WdiSystemHost` are used by its scenarios | Windows troubleshooters (network/audio/update), problem reports and some support diagnostics. Event Viewer and manual logs remain | `sc.exe config DPS start= auto` (use `delayed-auto` if that is the image default) |
| `MapsBroker` | upstream `maps` (all three shipped recipes) | Downloaded Maps Manager: app access to offline maps, started on demand [SG] | `4` / Automatic [SG] | None explicit | Offline maps and map apps **if Maps were kept**. The `maps` option removes the Maps apps, so it is only valid together with that removal [FEATHER] | `sc.exe config MapsBroker start= auto` |
| `XblAuthManager` | upstream `xbox` (Low-RAM Gaming, Ultra) | Xbox Live authentication/authorization [SG] | `4` / Manual [SG] | Xbox Live stack (`UNVERIFIED`) | Xbox app and Game Pass sign-in, Store games that use Xbox Live, Minecraft sign-in | `sc.exe config XblAuthManager start= demand` |
| `XblGameSave` | upstream `xbox` (Low-RAM Gaming, Ultra) | Xbox Live save sync [SG] | `4` / Manual [SG] | Xbox Live stack (`UNVERIFIED`) | Cloud save upload/download for Xbox-enabled games | `sc.exe config XblGameSave start= demand` |
| `XboxNetApiSvc` | upstream `xbox` (Low-RAM Gaming, Ultra) | Networking for Xbox Live scenarios (multiplayer, party chat) | `4` / Manual (`obs`); Win11 `UNVERIFIED` | Xbox Live stack (`UNVERIFIED`) | Multiplayer, party and networking in Xbox-enabled titles | `sc.exe config XboxNetApiSvc start= demand` |

Notes for §1.1:

- `XboxGipSvc` (Xbox accessory management) is **not** touched by the `xbox`
  option; only the three services above are ([POL]).
- The `xbox` option also writes `GameDVR` policy values ([POL]). Those are not
  services, but they belong to the same gaming surface and are restored with
  the same option.
- `feather-background-apps` turns Delivery Optimization peering off
  (`DODownloadMode=0`); it does **not** disable `DoSvc`, which remains the
  update/Store download path.
- `feather-deny-background-apps` is a policy change, not a service change.
- No service in this table is on the protected list in
  `feather-options.md` [FEATHER].

### 1.2 Scheduled tasks

Tasks are disabled **in place** by rewriting the XML `Settings/Enabled` value
to `false`; the file is kept, the original encoding is preserved and the
rewrite is verified before it replaces the file ([CAT]). A missing task is a
logged no-op, never an error. Frequencies are qualitative because exact
triggers are build-specific and `UNVERIFIED` [MATRIX].

| Task | Option (profiles) | Trigger | Dependents | What breaks | Rollback |
| --- | --- | --- | --- | --- | --- |
| `\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser` | `feather-tasks` (Balanced Gaming, Low-RAM Gaming, Ultra) | Daily (`UNVERIFIED` time) | Upgrade-rollout compatibility scoring and diagnostic data [CONN][DIAG] | Compatibility evaluation for feature updates may be incomplete or stale (`UNVERIFIED`). Windows Update and Defender are unaffected | Set `<Enabled>true</Enabled>` or `schtasks /Change /TN "..." /ENABLE` |
| `\Microsoft\Windows\Application Experience\ProgramDataUpdater` | `feather-tasks` | Periodic (`UNVERIFIED`) | Compatibility-appraiser data pipeline | Appraiser data collection | Same |
| `\Microsoft\Windows\Customer Experience Improvement Program\Consolidator` | `feather-tasks` | Daily (`UNVERIFIED`) | CEIP upload | CEIP participation only | Same |
| `\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip` | `feather-tasks` | Periodic (`UNVERIFIED`) | CEIP | USB device inventory for CEIP | Same |
| `\Microsoft\Windows\Windows Error Reporting\QueueReporting` | `feather-tasks` | Triggered or periodic (`UNVERIFIED`) | WER upload queue [WER] | Crash reports are not sent; the local queue can grow unless policy clears it (`UNVERIFIED`) | Same |
| `\Microsoft\Windows\Autochk\Proxy` | `feather-tasks` | After a scheduled `chkdsk` (`UNVERIFIED`) | CEIP | Upload of disk-check results | Same |
| `\Microsoft\Windows\Feedback\Siuf\DmClient` | `feather-lowram-tasks` (Low-RAM Gaming, Ultra) | Logon or periodic (`UNVERIFIED`) | Feedback Hub (SIUF) | Feedback prompts and scenario configuration stop | Same |
| `\Microsoft\Windows\Feedback\Siuf\DmClientOnScenarioDownload` | `feather-lowram-tasks` | On demand (`UNVERIFIED`) | Feedback Hub | Feedback scenario downloads | Same |
| `\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector` | `feather-lowram-tasks` | Periodic (`UNVERIFIED`) | CEIP/SQM | Disk diagnostic telemetry. SMART failure warnings use a different mechanism | Same |

### 1.3 Findings

1. **The task catalog is a subset of the reviewed set.** `feather-tasks`
   ships 6 of the 12 tasks reviewed in [MATRIX] §3. The four reviewed but
   unshipped ones are `PcaPatchDbTask`, `StartupAppTask`, `AitAgent` and
   `Device Information\Device`; §2.2.1 proposes adding them in v0.3.0.
2. **`dmwappushservice` sits in the legacy option, not telemetry.** On an
   MDM-enrolled device it must stay enabled [SG], and a build-time recipe
   cannot detect enrollment. Low-RAM-only is the conservative placement; the
   user-facing docs must say "restore it before enrolling in Intune".
3. **The Xbox trio is a gaming dependency.** `XblAuthManager`,
   `XblGameSave` and `XboxNetApiSvc` are disabled whenever `xbox` is selected,
   which today means Low-RAM Gaming and Ultra. If a profile is named "Gaming",
   this contradicts the name. `XboxGipSvc` is never touched.
4. **`MapsBroker` is disabled in every shipped recipe** because all three
   select `maps`. The rule "only together with Maps removal" is satisfied by
   the option's app removal, but it is not asserted by the guard by name.
5. **Every shipped recipe has `ExpertActions: []`.** All service changes come
   from the catalog, so there is no ad-hoc service disable to audit.
6. **All changes are offline and reversible.** No service is stopped or
   deleted; no task file is removed. Every item above has a one-line rollback.
7. **No current target is boot-critical or protected.** Every service in §1.1
   is optional by design; the protected list in [FEATHER]/[GUARD] is untouched.

## 2. v0.3.0 candidate additions

Field legend used for every candidate: purpose, default start (or task
trigger), dependencies, what breaks, gaming impact, security impact,
servicing impact, expected memory direction (qualitative), profile, restore
command and decision.

### 2.1 Recommended: extend `feather-tasks` with four reviewed tasks

These four tasks are already in the [MATRIX] §3 reviewed set for
`Balanced + Low-RAM` but are not in [CAT]. Adding them aligns code with the
research. Shared fields for all four:

- **Security impact:** none. They are not a security-update channel.
- **Servicing impact:** none. Windows Update, Defender and CBS are untouched.
- **Gaming impact:** none expected. No game or anti-cheat component depends on
  them (`UNVERIFIED` but no documented dependency).
- **Profile:** `Balanced Gaming` + `Low-RAM Gaming` (plus `Ultra experimental`
  through the same option). Not `Privacy`-specific.
- **Restore command:** set `<Enabled>true</Enabled>` in the task XML, or
  `schtasks /Change /TN "<path>" /ENABLE`.
- **Mechanism:** same verified in-place XML edit as today; missing task =
  no-op.

| Task | Purpose | Default trigger | Dependencies | What breaks | Expected memory direction |
| --- | --- | --- | --- | --- | --- |
| `\Microsoft\Windows\Application Experience\PcaPatchDbTask` | Program Compatibility Assistant database patching (`UNVERIFIED` detail) | Periodic (`UNVERIFIED`) | PCA database consumed by `PcaSvc` | The PCA database may miss updates; new-app mitigations may be stale | Negligible at idle; removes a periodic transient process |
| `\Microsoft\Windows\Application Experience\StartupAppTask` | Startup-app inventory/scan (`UNVERIFIED` detail) | At logon (`UNVERIFIED`) | Task Scheduler; app-compat inventory | Startup inventory data used by compatibility/diagnostics may be stale (`UNVERIFIED`) | Negligible at idle; removes a logon-time transient |
| `\Microsoft\Windows\Application Experience\AitAgent` | Legacy Application Impact Telemetry agent; may not exist on Windows 11 | `UNVERIFIED` | AIT telemetry | AIT telemetry only; the AIT policy is already `AITEnable=0` under `feather-telemetry-off` | Negligible; often a no-op because the task is absent |
| `\Microsoft\Windows\Device Information\Device` | Device census inventory (hardware/OS attributes) feeding diagnostic data [DIAG] | Periodic (`UNVERIFIED`) | None known | Device census data missing from diagnostics only | Negligible at idle; removes a periodic transient |

**Decision: accept for v0.3.0.** Risk is Low for all four, the breakage is
inventory-only, and the restore is one XML value.

### 2.2 Recommended opt-in: `feather-no-print` (Spooler)

Only as a named, explicitly confirmed option for `Ultra experimental`. It is
**not** part of any default profile.

| Field | Detail |
| --- | --- |
| Purpose | Print Spooler: spools print jobs and handles interaction with printers [SG] |
| Default start | Automatic [SG] |
| Dependencies | RPC implicit; print drivers; `PrintNotify` for status extensions; IPP/HTTP printing (`UNVERIFIED`) |
| What breaks | All printing, print-to-PDF/XPS, printer discovery and apps that enumerate printers. Adding a printer later requires restoring the service and rebooting |
| Gaming impact | None on gameplay, rendering, controllers or anti-cheat (`UNVERIFIED`, but no documented dependency). Launcher support tools that enumerate printers are cosmetic |
| Security impact | No security control is lost. It reduces the Spooler attack surface (the print path has historically carried remote-code-execution vulnerabilities, `UNVERIFIED` count) |
| Servicing impact | Windows Update and Defender are unaffected; print-driver updates cannot install while it is disabled |
| Expected memory direction | Frees a resident Automatic service (direction only; svchost sharing may hide part of it) |
| Profile | `Ultra experimental`, opt-in with explicit confirmation that the machine never prints |
| Restore command | `sc.exe config Spooler start= auto` |
| Decision | **Accept only as opt-in.** Never in Balanced Gaming, Low-RAM Gaming or Privacy |

### 2.3 Deferred: `WerSvc`

| Field | Detail |
| --- | --- |
| Purpose | Windows Error Reporting: reports errors, delivers solutions and generates logs [SG][WER] |
| Default start | Manual [SG] |
| Dependencies | RPC implicit; none declared. `QueueReporting` is already disabled by `feather-tasks` |
| What breaks | Crash-report upload, "look for a solution", Corporate Error Reporting and result display for some repair flows. The WER policy is already `Disabled=1` under `feather-telemetry-off` |
| Gaming impact | Games and launchers lose crash reporting; anti-cheat does not depend on it (`UNVERIFIED`) |
| Security impact | None. Some crash telemetry useful for exploit triage is lost |
| Servicing impact | None |
| Expected memory direction | Negligible: manual/trigger start, no idle process |
| Profile | `Low-RAM Gaming` only, if ever adopted |
| Restore command | `sc.exe config WerSvc start= demand` |
| Decision | **Defer.** Negligible RAM direction, real support value. Not part of v0.3.0 |

### 2.4 Evaluated and rejected

Each entry below has the full field set; all are rejected for every v0.3.0
profile unless stated otherwise.

**`XboxGipSvc` - rejected (gaming dependency).** Purpose: manages Xbox
accessories/controllers (`UNVERIFIED` wording). Default start: Manual (`obs`);
Win11 `UNVERIFIED`. Dependencies: Xbox stack (`UNVERIFIED`). What breaks:
accessory configuration; some controllers may stop being managed, and standard
XInput behavior is `UNVERIFIED`. Gaming impact: direct and unacceptable - this
is exactly the "gaming dependency" category. Security impact: none. Servicing
impact: none. Expected memory direction: negligible (manual, starts only with
the accessories). Profile: none. Restore:
`sc.exe config XboxGipSvc start= demand`.

**`CDPSvc` - rejected (shared shell platform).** Purpose: Connected Devices
Platform discovery/connectivity for Nearby Sharing, Phone Link and shell app
actions; per-user companion `CDPUserSvc_<SID>`. Default start: Automatic
(Delayed) (`obs`); Win11 `UNVERIFIED`. Dependencies: `ncbservice` (`obs`), RPC.
What breaks: Nearby Sharing, device linking and apps that use the CDP APIs.
Gaming impact: cross-device/companion features may degrade (`UNVERIFIED`).
Security impact: none. Servicing impact: none. Expected memory direction:
modest resident process only if the shared group goes idle - not a clear win.
Profile: none. Restore: `sc.exe config CDPSvc start= delayed-auto`.

**`OneSyncSvc` - rejected (broad app-data breakage).** Purpose: syncs mail,
contacts, calendar and other user data; per-user `OneSyncSvc_<SID>`. Default
start: Automatic (Delayed), per user (`obs`). Dependencies: user profile;
related `UnistoreSvc`/`UserDataSvc`. What breaks: Mail/Calendar/People sync and
dependent apps, which Microsoft documents as not working properly without it.
Gaming impact: possibly the Xbox app's account data (`UNVERIFIED`). Security
impact: none. Servicing impact: none. Expected memory direction: frees a
per-user host when it would run. Profile: none. Restore:
`sc.exe config OneSyncSvc start= delayed-auto` (template; running instances end
at logoff).

**`ShellHWDetection` - rejected (devices and AutoPlay).** Purpose:
notifications and AutoPlay for hardware events (removable media, devices).
Default start: Automatic (`obs`). Dependencies: RPC. What breaks: AutoPlay,
removable-device notifications and some USB/device handling. Gaming impact:
controller/headset detection could be affected - unacceptable. Security
impact: AutoPlay is an attack surface, so disabling is mildly positive, but
device handling loss outweighs it. Servicing impact: none. Expected memory
direction: frees a small resident process. Profile: none. Restore:
`sc.exe config ShellHWDetection start= auto`.

**`WdiServiceHost` and `WdiSystemHost` - rejected (manual, no idle cost).**
Purpose: host diagnostics that must run as LocalService/SYSTEM. Default start:
Manual (`obs`). Dependencies: used by `DPS` scenarios. What breaks:
diagnostics requiring those accounts fail. Gaming impact: none. Security
impact: none. Servicing impact: none. Expected memory direction: negligible -
no idle process; disabling changes behavior without returning RAM. Profile:
none. Restore: `sc.exe config WdiServiceHost start= demand` and
`sc.exe config WdiSystemHost start= demand`.

**`DoSvc` - rejected (update path).** Purpose: Delivery Optimization
downloads for Windows Update, Store and other content. Default start: Manual
(`obs`); Win11 `UNVERIFIED`. Dependencies: RPC; update stack. What breaks:
update and Store downloads (fallback behavior `UNVERIFIED`). Gaming impact:
game and Store updates - unacceptable. Security impact: negative, an unpatched
machine is a hazard. Servicing impact: high. Expected memory direction: not a
steady idle service; no meaningful idle win. Profile: none - never a RAM lever.
Restore: `sc.exe config DoSvc start= demand` (or the image default).

**`WalletService` - rejected.** Purpose: hosts objects used by wallet clients
[SG]. Default: Manual [SG]. Dependencies: RPC. What breaks: legacy wallet
clients, effectively nothing. Gaming/security/servicing impact: none. Memory
direction: none at idle. Profile: none. Restore:
`sc.exe config WalletService start= demand`.

**`wisvc` - rejected.** Purpose: Windows Insider flighting [SG]. Default:
Manual [SG]. What breaks: Insider enrollment/builds. Gaming/security/servicing
impact: none (a no-op on released builds). Memory direction: none at idle.
Profile: none. Restore: `sc.exe config wisvc start= demand`.

**`PhoneSvc` - rejected.** Purpose: telephony state [SG]. Default: Manual
[SG]. What breaks: Phone Link calls and modern VoIP apps; the `phone` option
already removes Phone Link. Gaming impact: voice chat in apps that use it
(`UNVERIFIED`). Memory direction: none at idle. Profile: none. Restore:
`sc.exe config PhoneSvc start= demand`.

**`lfsvc` - rejected.** Purpose: geolocation and geofences [SG]. Default:
Manual [SG]. What breaks: Maps/Weather/browser location and Find my device.
Privacy impact: location is a privacy choice, not a RAM lever, and it is
already documented in the privacy map. Memory direction: none at idle.
Profile: none. Restore: `sc.exe config lfsvc start= demand`.

**`WbioSrvc` - rejected (sign-in).** Purpose: brokers fingerprint/face for
Windows Hello. Default: Manual (`obs`). What breaks: biometric sign-in and
fingerprint readers in apps. This is an authentication category. Memory
direction: none at idle. Profile: none. Restore:
`sc.exe config WbioSrvc start= demand`.

**`SensrSvc` - rejected.** Purpose: sensor management (orientation, ambient
light). Default: Manual (`obs`). What breaks: auto-rotate on convertibles,
adaptive brightness, sensor apps. Memory direction: none at idle. Profile:
none. Restore: `sc.exe config SensrSvc start= demand`.

**`PrintNotify` - rejected.** Purpose: printer extensions/notifications.
Default: Manual (`obs`). What breaks: printer status extensions while
printing. Memory direction: none at idle. Profile: none. Restore:
`sc.exe config PrintNotify start= demand`.

**`UserDataSvc` - rejected.** Purpose: app access to structured user data
(contacts, calendar, messages); per user. Default: Manual (`obs`). What
breaks: UWP apps that read user data. Memory direction: none at idle. Profile:
none. Restore: `sc.exe config UserDataSvc start= demand`.

**`diagnosticshub.standardcollector.service` - rejected.** Purpose: collects
and processes ETW events for diagnostics [SG]. Default: Manual [SG]. What
breaks: Visual Studio profiling and ETW tooling. Memory direction: none at
idle. Profile: none. Restore:
`sc.exe config diagnosticshub.standardcollector.service start= demand`.

**`W32Time`, `bthserv`, `WlanSvc` - rejected (protected function).** These are
time sync, Bluetooth and Wi-Fi respectively. Even where a debloat script would
disable them, they belong to the protected categories in §3 and are never
candidates. Restore if ever found disabled:
`sc.exe config W32Time start= demand`,
`sc.exe config bthserv start= demand`,
`sc.exe config WlanSvc start= auto`.

**`MapsBroker` without `maps`, and the Xbox trio without `xbox` - rejected.**
Disabling them while their apps stay installed breaks offline maps and
Xbox/Game Pass sign-in respectively. Restore:
`sc.exe config MapsBroker start= auto`,
`sc.exe config XblAuthManager start= demand`,
`sc.exe config XblGameSave start= demand`,
`sc.exe config XboxNetApiSvc start= demand`.

## 3. Explicitly protected functionality

These components must keep working in every profile. The list below is
organized by the categories named in the v0.3.0 brief; it is a minimum for the
checker, not an exhaustive definition of "protected" [FEATHER][GUARD].

| Category | Services / surfaces that must stay enabled | Why |
| --- | --- | --- |
| Defender | `WinDefend`, `WdFilter`, `WdNisSvc`, `SecurityHealthService`, `Sense`, `MdCoreSvc`, `wscsvc`; Defender policy keys | Malware protection, network inspection, security status |
| Firewall | `mpssvc`, `BFE` | Inbound/outbound network filtering |
| SmartScreen | No dedicated service. Protect the `smartscreen.exe` payload and the SmartScreen policy values under `Policies\Microsoft\Windows\System` and the Explorer `SmartScreenEnabled` values | Reputation-based blocking of apps and downloads; disabling the policy is a security regression |
| Windows Update | `wuauserv`, `UsoSvc`, `WaaSMedicSvc`, `BITS`, `DoSvc`; UpdateOrchestrator, WindowsUpdate and Servicing tasks; WindowsUpdate policy keys | Security patches and feature servicing |
| TrustedInstaller | `TrustedInstaller` (and the component store it services) | Update installation and servicing repair |
| Windows Installer | `msiserver`; `Policies\Microsoft\Windows\Installer` | MSI installs, app updates and repairs |
| WinRE / VSS | `WinREAgent`, `VSS`, `swprv`, `SDRSVC`, System Restore, the WinRE payload and recovery partition | Recovery from a bad update or driver; shadow copies and restore points |
| Plug and Play | `PlugPlay`, `DeviceAssociationService`, `DeviceInstall`, `WudfSvc`, `DsmSvc`; the driver store | Device enumeration, pairing, driver install and user-mode drivers |
| Audio | `Audiosrv`, `AudioEndpointBuilder`; Bluetooth audio services under Bluetooth | Sound for every app and for accessibility |
| Networking | `Dhcp`, `Dnscache`, `NlaSvc`, `netprofm`, `Wcmsvc`, `Nsi`, `WlanSvc`, `NcbService`, `LanmanServer`, `LanmanWorkstation`, `WinHttpAutoProxySvc`, `iphlpsvc`, `PolicyAgent`, `IKEEXT` | Connectivity; updates, Defender, Marketplace and activation all depend on it |
| Bluetooth | `bthserv`, `BTAGService`, `BthAvctpSvc`, `BluetoothUserService` (per-user) | Bluetooth input, audio and headsets |
| Graphics | `DispBrokerDesktopSvc`, `Themes`; the DWM process; GPU vendor display-driver services (names vary, e.g. `NVDisplay.ContainerLocalSystem`, `AMD External Events Utility`) | Display, composition and driver-managed surfaces |
| Storage | `storSvc`, `defragsvc`, `vds`, `VSS`; storage drivers (`disk`, `stornvme`, `storahci`, `volmgr`, `partmgr`) | Disks, volumes, filesystems and maintenance |
| Authentication / certificates | `SamSs`, `LSM`, `KeyIso`, `CryptSvc`, `CertPropSvc`, `VaultSvc`, `NgcSvc`, `NgcCtnrSvc`, `WbioSrvc`, `Netlogon`, `gpsvc`, `ProfSvc`, `UserManager`, `RpcSs`, `RpcEptMapper`, `DcomLaunch` | Sign-in, credentials, certificates, profiles and COM/RPC |
| Licensing / activation | `sppsvc`, `ClipSVC`, `LicenseManager`, `AppXSvc`, `InstallService`; SPP/SL/Licensing registry keys | Windows stays activated and Store/AppX installs work |
| Gaming / anti-cheat | `XboxGipSvc`, `GamingServices`, `GamingServicesNet`; anti-cheat services such as `EasyAntiCheat`, `BEService`, `vgc`, `vgk`, `PnkBstrA`, `PnkBstrB`. `XblAuthManager`, `XblGameSave`, `XboxNetApiSvc` are protected in any Gaming profile | Controllers, Game Pass, save sync, multiplayer and anti-cheat protected games |
| Notifications | `WpnService`, `WpnUserService` | Push platform and toasts |
| Core boot / shell | `RpcSs`, `RpcEptMapper`, `DcomLaunch`, `BrokerInfrastructure`, `SystemEventsBroker`, `Power`, `PlugPlay`, `CoreMessagingRegistrar`, `EventLog`, `Schedule`, `LSM`, `SamSs`, `StateRepository`, `AppXSvc`, `ClipSVC`, `Winmgmt`, `Themes` | Boot, logon, COM/RPC, servicing and the shell |

SmartScreen has no service to disable; protecting its policy surface is the
only meaningful check. The same applies to the graphics stack, where the
vulnerable surface is driver services whose names vary by vendor: the checker
should reject any service name that belongs to a display driver package rather
than trying to enumerate every vendor name.

## 4. Guard lists for automated checks

The checker rule is **default deny**: only the exact `(option, target,
change)` tuples in §4.4 are accepted. §4.1-§4.3 make the dangerous cases
explicit so the rejection message is useful.

### 4.1 Service denylist - reject in every profile and every option

| Category | Services |
| --- | --- |
| Security / Defender | `WinDefend`, `WdFilter`, `WdNisSvc`, `SecurityHealthService`, `Sense`, `MdCoreSvc`, `wscsvc` |
| Firewall | `mpssvc`, `BFE` |
| Update / servicing | `wuauserv`, `UsoSvc`, `WaaSMedicSvc`, `BITS`, `TrustedInstaller`, `msiserver`, `sppsvc`, `DoSvc` |
| Recovery | `WinREAgent`, `VSS`, `swprv`, `SDRSVC` |
| Boot / core | `RpcSs`, `RpcEptMapper`, `DcomLaunch`, `BrokerInfrastructure`, `SystemEventsBroker`, `Power`, `PlugPlay`, `CoreMessagingRegistrar`, `Themes`, `EventLog`, `Schedule`, `LSM`, `SamSs` |
| Authentication / certificates | `gpsvc`, `ProfSvc`, `UserManager`, `CryptSvc`, `KeyIso`, `CertPropSvc`, `VaultSvc`, `NgcSvc`, `NgcCtnrSvc`, `Netlogon`, `WbioSrvc` |
| Networking | `Dhcp`, `Dnscache`, `NlaSvc`, `netprofm`, `Wcmsvc`, `Nsi`, `WlanSvc`, `NcbService`, `LanmanServer`, `LanmanWorkstation`, `WinHttpAutoProxySvc`, `iphlpsvc`, `PolicyAgent`, `IKEEXT` |
| Audio / input | `Audiosrv`, `AudioEndpointBuilder`, `TabletInputService`, `camsvc` |
| Bluetooth | `bthserv`, `BTAGService`, `BthAvctpSvc`, `BluetoothUserService` |
| Devices / graphics / storage | `DeviceAssociationService`, `DeviceInstall`, `WudfSvc`, `DsmSvc`, `DispBrokerDesktopSvc`, `storSvc`, `defragsvc`, `vds` |
| Licensing / Store | `ClipSVC`, `LicenseManager`, `AppXSvc`, `InstallService` |
| Notifications | `WpnService`, `WpnUserService` |
| Gaming / anti-cheat | `XboxGipSvc`, `GamingServices`, `GamingServicesNet`, `EasyAntiCheat`, `BEService`, `vgc`, `vgk`, `PnkBstrA`, `PnkBstrB` |

Flat list for the checker (case-insensitive, exact names):

```
WinDefend WdFilter WdNisSvc SecurityHealthService Sense MdCoreSvc wscsvc
mpssvc BFE
wuauserv UsoSvc WaaSMedicSvc BITS TrustedInstaller msiserver sppsvc DoSvc
WinREAgent VSS swprv SDRSVC
RpcSs RpcEptMapper DcomLaunch BrokerInfrastructure SystemEventsBroker Power PlugPlay
CoreMessagingRegistrar Themes EventLog Schedule LSM SamSs
gpsvc ProfSvc UserManager CryptSvc KeyIso CertPropSvc VaultSvc NgcSvc NgcCtnrSvc Netlogon WbioSrvc
Dhcp Dnscache NlaSvc netprofm Wcmsvc Nsi WlanSvc NcbService LanmanServer LanmanWorkstation
WinHttpAutoProxySvc iphlpsvc PolicyAgent IKEEXT
Audiosrv AudioEndpointBuilder TabletInputService camsvc
bthserv BTAGService BthAvctpSvc BluetoothUserService
DeviceAssociationService DeviceInstall WudfSvc DsmSvc DispBrokerDesktopSvc
storSvc defragsvc vds
ClipSVC LicenseManager AppXSvc InstallService
WpnService WpnUserService
XboxGipSvc GamingServices GamingServicesNet
EasyAntiCheat BEService vgc vgk PnkBstrA PnkBstrB
```

Additional pattern rule for third-party services (the checker should reject a
match unless the recipe has an explicit, documented exception):

```
(?i)(anti.?cheat|easyanticheat|battleye|beservice|vanguard|^vg[ck]$|punkbuster|pnkbstr)
(?i)(nvidia|nvdisplay|amd.*(display|event)|igfx|intel.*(display|graphics))
```

### 4.2 Conditional denylist - reject unless the exact condition holds

| Service | Allowed only when | Still forbidden |
| --- | --- | --- |
| `MapsBroker` | upstream `maps` is selected **and** the Maps apps are removed | any recipe that keeps Maps |
| `XblAuthManager`, `XblGameSave`, `XboxNetApiSvc` | upstream `xbox` is selected **and** the Xbox apps are removed **and** the profile is not a Gaming profile (or the recipe documents that Xbox/Game Pass games are not used) | `Balanced Gaming`, `Low-RAM Gaming` as named profiles; any recipe with controllers/Game Pass in scope |
| `Spooler` | the proposed `feather-no-print` opt-in is selected in `Ultra experimental` with explicit confirmation | every default profile |
| `WerSvc` | a future named opt-in exists (none in v0.3.0) | all v0.3.0 profiles |

### 4.3 Task denylist

Tasks are default-deny: only the allowlist in §4.4 may be edited, and only
`Settings/Enabled` may be set to `false`. The patterns below must always be
rejected, even if a future allowlist tries to include them:

```
\Microsoft\Windows\UpdateOrchestrator\*
\Microsoft\Windows\WindowsUpdate\*
\Microsoft\Windows\Servicing\*
\Microsoft\Windows\Windows Defender\*
\Microsoft\Windows\BitLocker\*
\Microsoft\Windows\WinREAgent\*
\Microsoft\Windows\SystemRestore\*
\Microsoft\Windows\Maintenance\*
\Microsoft\Windows\TaskScheduler\Idle Maintenance
\Microsoft\Windows\TaskScheduler\Regular Maintenance
\Microsoft\Windows\CertificateServicesClient\*
\Microsoft\Windows\Time Synchronization\*
\Microsoft\Windows\Device Install\*
\Microsoft\Windows\Plug and Play\*
\Microsoft\Windows\Defrag\*
\Microsoft\Windows\Chkdsk\*
\Microsoft\Windows\MemoryDiagnostic\*
\Microsoft\Windows\Speech\*
```

Note that `\Microsoft\Windows\Autochk\Proxy` is allowed while
`\Microsoft\Windows\Chkdsk\*` is denied: only the CEIP upload proxy is in scope,
never the disk check itself.

### 4.4 Allowlist of permitted Feather changes (v0.3.0)

Only these exact tuples are accepted. Every service change is
`{ControlSet}\Services\<name>` `Start` = `4` in the SYSTEM hive; every task
change is an in-place `Settings/Enabled` = `false` with the file kept.

```
# Services - shipped today
feather-telemetry-off      DiagTrack               Start=4
feather-legacy-services    RetailDemo              Start=4
feather-legacy-services    RemoteRegistry          Start=4
feather-legacy-services    WMPNetworkSvc           Start=4
feather-legacy-services    Fax                     Start=4
feather-legacy-services    dmwappushservice        Start=4
feather-lowram-services    WSearch                 Start=4
feather-lowram-services    SysMain                 Start=4
feather-ultra-services     TrkWks                  Start=4
feather-ultra-services     PcaSvc                  Start=4
feather-ultra-services     DPS                     Start=4
maps (upstream)            MapsBroker              Start=4   # only with Maps app removal
xbox (upstream)            XblAuthManager          Start=4   # only with Xbox app removal, not in a Gaming profile
xbox (upstream)            XblGameSave             Start=4   # same condition
xbox (upstream)            XboxNetApiSvc           Start=4   # same condition

# Services - proposed for v0.3.0 (not permitted until the option is accepted)
feather-no-print           Spooler                 Start=4   # Ultra experimental opt-in only

# Tasks - shipped today
feather-tasks  \Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser
feather-tasks  \Microsoft\Windows\Application Experience\ProgramDataUpdater
feather-tasks  \Microsoft\Windows\Customer Experience Improvement Program\Consolidator
feather-tasks  \Microsoft\Windows\Customer Experience Improvement Program\UsbCeip
feather-tasks  \Microsoft\Windows\Windows Error Reporting\QueueReporting
feather-tasks  \Microsoft\Windows\Autochk\Proxy
feather-lowram-tasks  \Microsoft\Windows\Feedback\Siuf\DmClient
feather-lowram-tasks  \Microsoft\Windows\Feedback\Siuf\DmClientOnScenarioDownload
feather-lowram-tasks  \Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector

# Tasks - proposed for v0.3.0
feather-tasks  \Microsoft\Windows\Application Experience\PcaPatchDbTask
feather-tasks  \Microsoft\Windows\Application Experience\StartupAppTask
feather-tasks  \Microsoft\Windows\Application Experience\AitAgent
feather-tasks  \Microsoft\Windows\Device Information\Device
```

### 4.5 Checker rules

1. Reject any `Service` action whose mode is not `Disable` or whose service is
   not an exact allowlist entry for the selected option ([GUARD] already
   enforces the kind/mode part).
2. Reject any service `Start` value other than `4`, any service deletion or
   rename, and any runtime stop/start command in a recipe or script.
3. Reject any task edit that deletes, renames or moves the task file, changes
   a trigger, action or principal, or sets anything other than
   `Settings/Enabled` = `false`. Missing tasks stay a no-op.
4. Reject `MapsBroker` unless the Maps apps are removed, and the Xbox trio
   unless the Xbox apps are removed and the profile is not a Gaming profile.
5. Reject any policy write under the protected registry fragments in [GUARD],
   including the SmartScreen values named in §3.
6. Treat a name match case-insensitively; service names are unique but casing
   varies between documentation and the hive.

## 5. Measurement status

**No RAM effect is measured in this document.** Nothing here is a benchmark:
the expected directions (a freed resident process for `TrkWks`/`PcaSvc`/`DPS`
and `Spooler`; negligible for manual/trigger services and task edits) come
from start classes and svchost sharing, not from counters. Idle RAM, process
working set, commit and boot time can only be measured on a booted VM with
`feather/docs/VM-TESTING.md` and `Measure-FeatherVM.ps1`, comparing a Feather
image with a baseline on the same hardware. Until that run exists, this
document claims no MB figure and no percentage for any service or task above.

## 6. Open questions

1. Confirm Windows 11 client default start types for all eleven Feather
   services before shipping restore commands; most current values come from
   Server 2016 guidance [SG] or a Windows 10 host (`obs`).
2. Decide the Gaming-profile naming versus the `xbox` option: either keep
   `xbox` out of profiles called Gaming, or add an explicit acknowledgement
   that Xbox/Game Pass games are not used.
3. Accept or reject the four task additions in §2.1 (recommended) and the
   `Spooler` opt-in in §2.2.
4. Decide whether `dmwappushservice` stays Low-RAM-only or gains a documented
   MDM caveat in the user-facing guide (it cannot be detected offline).
5. Re-check `PcaSvc` and `DPS` image defaults (`sc qc`) so the restore commands
   match the shipped image.
6. Run the VM comparison (Ultra vs Low-RAM) and record real figures with
   hardware and method before any memory claim is published.
