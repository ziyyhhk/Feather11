# Service and task risk matrix

> **Research snapshot.** The final implemented policy set lives in
> `src/Tiny11Builder.Core/FeatherCatalog.cs` and is summarized in
> `feather/docs/OPTIMIZATIONS.md`. Where this document differs (for example
> task ownership or option names), the code and the optimizer document are
> authoritative.

Research input for the Feather11 recipes and guard. This document evaluates
every service and scheduled task that Feather11 is considering disabling. It
does not change any recipe.

| Field | Value |
| --- | --- |
| Project | Feather11 (based on Tiny11 Builder) |
| Branch | `feather11` |
| Owners (roles) | Service Optimization Engineer (8), Scheduled Tasks Engineer (10), RAM Optimization Engineer (6), CPU Optimization Engineer (7) |
| Profiles covered | `Balanced`, `Low-RAM` (Feather profile names, not Windows power plans) |
| Contract | [`feather/config/feather-options.md`](../../config/feather-options.md) |
| Date | 2026-12-18 |
| Status | Research complete; recommendations are qualitative |

## 1. Method and sources

Feather11 only ever disables a service through the upstream `Service` +
`Disable` expert action, and only for services not on the protected list in
`feather-options.md` [FEATHER]. Startup types, purposes and breakage notes below
come from Microsoft documentation where it exists. Anything that could not be
confirmed against a Microsoft primary source in this pass is marked
`UNVERIFIED`.

Sources:

- [SG] Microsoft Learn - *Security guidelines for system services in Windows Server 2016*: <https://learn.microsoft.com/en-us/windows-server/security/windows-services/security-guidelines-for-disabling-system-services-in-windows-server>
- [DIAG] Microsoft Learn - *Configure Windows diagnostic data in your organization*: <https://learn.microsoft.com/en-us/windows/privacy/configure-windows-diagnostic-data-in-your-organization>
- [CONN] Microsoft Learn - *Manage connections from Windows 10 and Windows 11 Server/Enterprise editions operating system components to Microsoft services*: <https://learn.microsoft.com/en-us/windows/privacy/manage-connections-from-windows-operating-system-components-to-microsoft-services>
- [PORTS] Microsoft Learn - *Service overview and network port requirements for Windows*: <https://learn.microsoft.com/en-us/troubleshoot/windows-server/networking/service-overview-and-network-port-requirements>
- [WER] Microsoft Learn - *Windows Error Reporting*: <https://learn.microsoft.com/en-us/windows/win32/wer/windows-error-reporting>
- [SEARCH] Microsoft Learn - *Windows Search*: <https://learn.microsoft.com/en-us/windows/win32/search/windows-search>
- [SYSMAIN] Microsoft Learn - *SuperFetch(SysMain) service consumes CPU*: <https://learn.microsoft.com/en-us/troubleshoot/windows-client/performance/superfetch-sysmain-service-spikes-cpu>
- [RT] Microsoft Learn - *How to set up a Device for Real-Time Performance*: <https://learn.microsoft.com/en-us/windows/iot/iot-enterprise/soft-real-time/soft-real-time-device>
- [ADK] Microsoft Learn - *What's new in the Windows ADK and ADK tools* (mentions Retail Demo Experience, RDX): <https://learn.microsoft.com/en-us/windows-hardware/get-started/what-s-new-in-kits-and-tools>
- [FEATHER] Repository contract - `feather/config/feather-options.md`

Conventions used in this document:

- **No numbers are claimed for memory or CPU effect.** Every effect statement is
  a direction or a qualitative judgement ("frees a resident process", "stops
  periodic uploads"), never a measurement. Feather11 must not ship invented
  figures; real figures belong in a benchmark report with hardware and method.
- **`UNVERIFIED`** means the claim was not confirmed against a Microsoft
  primary source. Where useful, the closest documented fact is given instead.
- **`obs`** means the value was observed on the Windows 10 22H2 reference host
  used while writing this document. The host is not the target OS and its
  services are customized, so `obs` values are never treated as Windows 11
  defaults; they only confirm service and display names.
- **Startup types** are quoted from [SG] where Microsoft documents them.
  Windows 11 client defaults are marked `UNVERIFIED` unless a client source was
  found.
- **Restore commands** restore the documented startup class (`auto`, `demand`,
  `disabled`). `delayed-auto` is used where delayed start is the known default.
  `sc.exe` requires a space after `=`: `sc.exe config <name> start= auto`.
- Recommendation legend:
  - **Disable in Balanced** - disabled by both `Balanced` and `Low-RAM`.
  - **Low-RAM only** - `Balanced` keeps it, `Low-RAM` disables it.
  - **Keep** - not disabled in any shipped profile.

## 2. Section 1 - Services

Order: the services named in the task brief first, then services added by this
review.

| Service name | Display name | Purpose | Default start type | Dependencies | What breaks if disabled | Expected memory/CPU effect (qualitative) | Recommendation | Restore command |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `DiagTrack` | Connected User Experiences and Telemetry | Supports in-application and connected experiences; manages event-driven collection and transmission of diagnostic and usage data to Microsoft when diagnostics settings allow [SG][DIAG] | Automatic [SG] | None explicit (RPC is implicit); Windows 11 `UNVERIFIED` | Windows diagnostic data uploads, Feedback Hub diagnostic attachments, some support/diagnostic scenarios. Windows Update and Defender keep working, but Microsoft's minimum recommended diagnostic level for update troubleshooting is Required diagnostic data, so update-failure diagnostics stop being sent [DIAG] | Removes a resident telemetry collector and its periodic upload wake-ups. Idle CPU drops only around upload windows; memory win is small but real. Qualitative, not measured | Disable in Balanced (`feather-telemetry-off`) | `sc.exe config DiagTrack start= auto` |
| `dmwappushservice` | Device Management Wireless Application Protocol (WAP) Push message Routing Service | Routes WAP push messages [SG] | Manual [SG] | None explicit; `UNVERIFIED` | MDM/Intune management on client devices and Unified Write Filter [SG]. Nothing on an unmanaged home PC | Negligible: trigger-start and idle. Disabling removes occasional activations | Disable in Balanced (`feather-telemetry-off`) only on unmanaged devices; keep if MDM-enrolled | `sc.exe config dmwappushservice start= demand` |
| `MapsBroker` | Downloaded Maps Manager | Provides app access to downloaded maps; started on demand [SG] | Automatic [SG]; Windows 11 client value `UNVERIFIED` | None explicit; `UNVERIFIED` | Offline maps and apps that rely on downloaded maps [SG] | Negligible: on-demand service, only pays while maps are used | Keep when Maps is kept. Low-RAM only (and the upstream `maps` option) disables it only when the Maps apps are removed [FEATHER][SG] | `sc.exe config MapsBroker start= auto` |
| `RetailDemo` | Retail Demo Service | Runs the Retail Demo Experience (RDX) used on retail display devices; RDX tooling is documented in the ADK notes [ADK]. Exact service behavior `UNVERIFIED` | Manual (`obs`); Windows 11 `UNVERIFIED` | `UNVERIFIED` | Retail demo mode on store/display hardware. Nothing on a normal install | Negligible: only runs in demo scenarios | Low-RAM only (`feather-legacy-services`) | `sc.exe config RetailDemo start= demand` |
| `WMPNetworkSvc` | Windows Media Player Network Sharing Service | Shares Windows Media Player libraries to other devices over the network (DLNA/UPnP media sharing). Exact Microsoft wording `UNVERIFIED` | Manual (`obs`); Windows 11 `UNVERIFIED` | `UNVERIFIED` | Media sharing and "Play to" from the WMP library, media streaming options in Control Panel | Negligible: starts only when media sharing is used | Low-RAM only (`feather-legacy-services`) | `sc.exe config WMPNetworkSvc start= demand` |
| `Fax` | Fax | TAPI-compliant system service that provides fax capabilities through a local fax device or a shared network fax device [PORTS] | Manual (`obs`); Windows 11 `UNVERIFIED` | RPC; Telephony (`TapiSrv`) `UNVERIFIED` | Sending and receiving faxes through a fax modem or fax server | Negligible: on-demand | Low-RAM only (`feather-legacy-services`) | `sc.exe config Fax start= demand` |
| `RemoteRegistry` | Remote Registry | Lets remote users modify registry settings on this computer [SG] | Disabled on Windows 11 client (`UNVERIFIED`); Automatic on Windows Server 2016 [SG] | RPC (`UNVERIFIED` exact list) | Remote registry access, some remote inventory, monitoring and management tools, some enterprise agents | Negligible: already not running on a default client | Low-RAM only (`feather-legacy-services`); on client it is already disabled | `sc.exe config RemoteRegistry start= disabled` |
| `WSearch` | Windows Search | Provides content indexing, property caching and search results for files, email and other content [SG]; Windows desktop search platform [SEARCH] | Automatic (Delayed Start) on Windows 11 client (`UNVERIFIED`); Disabled on Windows Server 2016 [SG] | None explicit; `UNVERIFIED` | Index-backed search slows or goes incomplete: Explorer file/content search, Outlook search, Start menu and Settings results degrade. The project contract documents this degradation [FEATHER] | Largest of this set while indexing: removes indexer memory use, background CPU bursts and disk I/O. Qualitative | Low-RAM only (`feather-lowram-services`) | `sc.exe config WSearch start= delayed-auto` |
| `SysMain` | SysMain | "Maintains and improves system performance over time" [SG]; Superfetch analyzes usage patterns to preload memory. Microsoft's real-time device guidance disables it for predictable latency [RT]; a Microsoft article documents a CPU-spike scenario [SYSMAIN] | Automatic on Windows 11 client (`UNVERIFIED`); Manual on Windows Server 2016 [SG] | None explicit; `UNVERIFIED` | Prefetch/Superfetch and memory preloading. App launches can get slower, especially on hard disks; effect on SSDs is smaller (`UNVERIFIED`) | Frees resident memory and background prefetch I/O; removes CPU bursts in the documented scenario [SYSMAIN]. Qualitative | Low-RAM only (`feather-lowram-services`) | `sc.exe config SysMain start= auto` |
| `XblAuthManager` | Xbox Live Auth Manager | Provides authentication and authorization for Xbox Live [SG] | Manual [SG] | None explicit; `UNVERIFIED` | Xbox app and Game Pass sign-in, Store games that use Xbox Live, Minecraft sign-in. Microsoft's server guidance is "Should be disabled" [SG], but games on a desktop may need it | Negligible when the Xbox apps are unused; starts with them | Keep unless the Xbox apps are removed; then disable (upstream `xbox` option) [FEATHER] | `sc.exe config XblAuthManager start= demand` |
| `XblGameSave` | Xbox Live Game Save | Syncs save data for Xbox Live save-enabled games [SG] | Manual [SG] | Xbox Live stack (`UNVERIFIED`) | Cloud save upload/download for Xbox-enabled games | Negligible | Keep unless the Xbox apps are removed; then disable (upstream `xbox` option) | `sc.exe config XblGameSave start= demand` |
| `XboxGipSvc` | Xbox Accessory Management Service | Manages Xbox accessories/controllers. Exact Microsoft wording `UNVERIFIED` | Manual (`obs`); Windows 11 `UNVERIFIED` | None explicit; `UNVERIFIED` | Configuration of Xbox accessories; some controllers may stop being managed. Standard XInput controllers generally keep working (`UNVERIFIED`) | Negligible | Keep unless Xbox apps/accessories are unused; Low-RAM candidate only if no controller use | `sc.exe config XboxGipSvc start= demand` |
| `XboxNetApiSvc` | Xbox Live Networking Service | Networking for Xbox Live scenarios such as multiplayer and party chat. Exact Microsoft wording `UNVERIFIED` | Manual (`obs`); Windows 11 `UNVERIFIED` | Xbox Live stack (`UNVERIFIED`) | Multiplayer, party and networking features in Xbox-enabled titles | Negligible | Keep unless the Xbox apps are removed; then disable (upstream `xbox` option) | `sc.exe config XboxNetApiSvc start= demand` |
| `WerSvc` | Windows Error Reporting Service | Reports errors when programs stop working or responding, delivers solutions and generates logs for diagnostics [SG][WER] | Manual [SG] | None explicit; `UNVERIFIED` | Crash report upload, "look for a solution", Corporate Error Reporting, and result display for some diagnostic repairs [SG]. Microsoft recommends "Do not disable" [SG] | Negligible when idle; removes crash-handling bursts | Keep in Balanced; Low-RAM only if the user accepts losing crash reports (not shipped) | `sc.exe config WerSvc start= demand` |
| `wisvc` | Windows Insider Service | Supports Windows Insider Preview flighting [SG] | Manual [SG] | None explicit; `UNVERIFIED` | Insider Preview enrollment and builds | Negligible | Keep in Balanced (no-op on released builds); optional Low-RAM (not shipped) | `sc.exe config wisvc start= demand` |
| `lfsvc` | Geolocation Service | Monitors system location and manages geofences [SG] | Manual [SG] | None explicit; `UNVERIFIED` | Geolocation and geofence notifications for apps (Maps, Weather, browsers with location allowed, Find my device) [SG] | Negligible | Keep; Low-RAM only if location-dependent apps are removed (not shipped) | `sc.exe config lfsvc start= demand` |
| `PhoneSvc` | Phone Service | Manages telephony state on the device [SG] | Manual [SG] | None explicit; `UNVERIFIED` | Phone Link calls and modern VoIP apps [SG] | Negligible | Keep unless Phone Link is removed; Low-RAM candidate (not shipped) | `sc.exe config PhoneSvc start= demand` |
| `TrkWks` | Distributed Link Tracking Client | Maintains links between NTFS files within a computer or across computers [SG] | Automatic [SG] | RPC (`UNVERIFIED`) | Link tracking for shortcuts and moved files across volumes; some backup/restore link repair | Small constant background work; the win is small at best | Low-RAM candidate only (not shipped) | `sc.exe config TrkWks start= auto` |
| `WalletService` | WalletService | Hosts objects used by wallet clients [SG] | Manual [SG] | RPC (`UNVERIFIED`) | Legacy wallet clients; effectively nothing on current Windows | Negligible | Low-RAM candidate (legacy, not shipped) | `sc.exe config WalletService start= demand` |
| `diagnosticshub.standardcollector.service` | Microsoft (R) Diagnostics Hub Standard Collector Service | Collects real-time ETW events and processes them for diagnostics [SG] | Manual [SG] | None explicit; `UNVERIFIED` | Visual Studio diagnostic/profiling sessions and ETW-based tooling | Negligible unless profiling | Keep | `sc.exe config diagnosticshub.standardcollector.service start= demand` |
| `Spooler` | Print Spooler | Spools print jobs and handles interaction with printers [SG] | Automatic [SG] | RPC (`UNVERIFIED`) | Printing, print-to-PDF/XPS and printer discovery [SG] | Small resident cost | Keep - Feather11 targets general-purpose desktops. Microsoft says "OK to disable if not a print server or a DC" [SG] | `sc.exe config Spooler start= auto` |

Notes on Section 1:

- `DiagTrack` and `dmwappushservice` are the only services in the shipped
  telemetry option; the others map to `feather-legacy-services`,
  `feather-lowram-services`, the upstream `xbox` option or the upstream `maps`
  option [FEATHER].
- `WSearch` and `SysMain` are the Low-RAM levers. They are the two services
  where disabling changes day-to-day behavior the most, which is why the
  contract keeps them out of `Balanced`.
- `WerSvc`, `Spooler` and `diagnosticshub.standardcollector.service` are listed
  as "keep" rows on purpose: they are common debloat targets and Feather11
  should not disable them without an explicit opt-in.
- `MapsBroker` must only be disabled together with removal of the Maps apps.
  Disabling it while Maps stays installed breaks offline maps [SG].

## 3. Section 2 - Scheduled tasks

These tasks are disabled by `feather-tasks` (`Balanced` + `Low-RAM`) by editing
the task XML `Enabled` value; the task files are kept so the change is
reversible [FEATHER]. Only telemetry, CEIP, feedback, error-reporting and
compatibility-inventory tasks are included.

Task presence varies by build and edition. The recipe must treat a missing task
as a no-op, never an error. Frequencies are described qualitatively because the
exact triggers are build-specific and were `UNVERIFIED`.

| Task path | What it does | Frequency | Risk | Profile |
| --- | --- | --- | --- | --- |
| `\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser` | Runs `CompatTelRunner.exe` to inventory hardware, apps and drivers for upgrade compatibility and diagnostic data [CONN][DIAG]. This is the compatibility-inventory task. | Daily (`UNVERIFIED` trigger time) | Low-Medium. Windows Update and Defender are unaffected, but compatibility evaluation for feature updates may be incomplete or stale (`UNVERIFIED`). It is also a known CPU/disk burst source while it runs. | Balanced + Low-RAM (`feather-tasks`) |
| `\Microsoft\Windows\Application Experience\ProgramDataUpdater` | Support task for the compatibility appraiser data pipeline (`UNVERIFIED` detail) | Periodic (`UNVERIFIED`) | Low. | Balanced + Low-RAM (`feather-tasks`) |
| `\Microsoft\Windows\Application Experience\PcaPatchDbTask` | Program Compatibility Assistant database patch task (`UNVERIFIED` detail) | Periodic (`UNVERIFIED`) | Low. The PCA compatibility database may miss updates. | Balanced + Low-RAM (`feather-tasks`) |
| `\Microsoft\Windows\Application Experience\StartupAppTask` | Startup-app inventory/scan (`UNVERIFIED` detail) | At logon (`UNVERIFIED`) | Low. | Balanced + Low-RAM (`feather-tasks`) |
| `\Microsoft\Windows\Application Experience\AitAgent` | Legacy Application Impact Telemetry agent. Presence on Windows 11 is `UNVERIFIED`. | `UNVERIFIED` | Low. | Balanced + Low-RAM (`feather-tasks`) |
| `\Microsoft\Windows\Customer Experience Improvement Program\Consolidator` | Aggregates and uploads Customer Experience Improvement Program (CEIP) data | Daily (`UNVERIFIED`) | Low. Only CEIP participation is lost. | Balanced + Low-RAM (`feather-tasks`) |
| `\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip` | Collects USB device inventory for CEIP | Periodic (`UNVERIFIED`) | Low. | Balanced + Low-RAM (`feather-tasks`) |
| `\Microsoft\Windows\Feedback\Siuf\DmClient` | Feedback (SIUF) configuration/notification client | At logon or periodic (`UNVERIFIED`) | Low. Feedback prompts and configuration stop. | Balanced + Low-RAM (`feather-tasks`) |
| `\Microsoft\Windows\Feedback\Siuf\DmClientOnScenarioDownload` | Downloads feedback scenario definitions (`UNVERIFIED` detail) | On demand (`UNVERIFIED`) | Low. | Balanced + Low-RAM (`feather-tasks`) |
| `\Microsoft\Windows\Windows Error Reporting\QueueReporting` | Uploads queued Windows Error Reporting reports [WER] | Triggered or periodic (`UNVERIFIED`) | Low. Crash reports are not sent; the local queue can grow unless policy clears it (`UNVERIFIED`). | Balanced + Low-RAM (`feather-tasks`) |
| `\Microsoft\Windows\Autochk\Proxy` | CEIP data proxy for disk-check results | After a scheduled `chkdsk` (`UNVERIFIED`) | Low. | Balanced + Low-RAM (`feather-tasks`) |
| `\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector` | Collects disk diagnostic data for CEIP/SQM | Periodic (`UNVERIFIED`) | Low. SMART failure warnings use a different mechanism. | Balanced + Low-RAM (`feather-tasks`) |
| `\Microsoft\Windows\Device Information\Device` | Device census inventory (hardware and OS attributes) that feeds diagnostic data [DIAG] | Periodic (`UNVERIFIED`) | Low. | Balanced + Low-RAM (`feather-tasks`) |

Explicitly excluded - these are never disabled by `feather-tasks`:

- **UpdateOrchestrator**: `\Microsoft\Windows\UpdateOrchestrator\*` (for example
  Schedule Scan, USO_UxBroker, Reboot) - Windows Update orchestration.
- **Defender**: `\Microsoft\Windows\Windows Defender\*` - Defender scans and
  platform updates.
- **BitLocker**: `\Microsoft\Windows\BitLocker\*` - encryption maintenance.
- **WinRE**: `\Microsoft\Windows\WinREAgent\*` and recovery tasks.
- **Servicing**: `\Microsoft\Windows\Servicing\*` and
  `\Microsoft\Windows\WindowsUpdate\*`.
- **Automatic Maintenance**: `\Microsoft\Windows\Maintenance\*`,
  `\Microsoft\Windows\TaskScheduler\Idle Maintenance` and
  `\Microsoft\Windows\TaskScheduler\Regular Maintenance`.

Also out of scope by the task-type rule (not telemetry, CEIP, feedback, error
reporting or compatibility inventory): Defrag, WinSAT, power-efficiency
diagnostics, Delivery Optimization, File History, SettingSync, Maps and Speech
tasks. Sync and activity-history behavior is handled by
`feather-activity-history`, not `feather-tasks` [FEATHER].

## 4. Section 3 - Protected services

No Feather11 recipe, policy or script may stop, disable or reconfigure the
services below. They are enforced by `feather-guard validate-recipe` for the
`Balanced` and `Low-RAM` profiles [FEATHER]. None of them appear in Section 1
or Section 2 of this document.

| Category | Services (service names) | Why it must stay enabled |
| --- | --- | --- |
| Security / Defender | `WinDefend`, `WdFilter`, `WdNisSvc`, `SecurityHealthService`, `Sense`, firewall `mpssvc`, `BFE` | Antivirus, network inspection, security health and firewall. Disabling them removes malware protection or network filtering. |
| Windows Update / servicing | `wuauserv`, `UsoSvc`, `WaaSMedicSvc`, `BITS`, `TrustedInstaller`, `msiserver`, `sppsvc` | Update scan, download, install, servicing repair, MSI installs and software protection/licensing. |
| Recovery | `WinREAgent`, `VSS`, System Restore (`SystemRestore` as used by the contract) | Recovery environment staging, shadow copies and restore points. |
| Boot / core | `RpcSs`, `DcomLaunch`, `BrokerInfrastructure`, `SystemEventsBroker`, `gpsvc`, `ProfSvc`, `UserManager`, `Power`, `PlugPlay`, `CoreMessagingRegistrar`, `Themes` | Boot, COM/RPC, user logon, profiles, power, device enumeration, UI messaging and theming. |
| Networking | `Dhcp`, `Dnscache`, `NlaSvc`, `netprofm`, `Wcmsvc`, `Nsi` | Addressing, DNS caching, network location and awareness, connectivity and network notifications. |
| Audio / input | `Audiosrv`, `AudioEndpointBuilder`, `TabletInputService`, `camsvc` | Sound, audio endpoints, touch/pen input and camera infrastructure. |
| Notifications | `WpnService`, `WpnUserService` | Push notification platform and per-user notification delivery. |

Confirmation:

- **Defender is not touched.** No recipe disables `WinDefend`, `WdFilter`,
  `WdNisSvc`, `SecurityHealthService` or `Sense`, and none writes to the
  `Windows Defender` policy key [FEATHER].
- **Windows Update is not touched.** No recipe disables `wuauserv`, `UsoSvc`,
  `WaaSMedicSvc`, `BITS`, `TrustedInstaller`, `msiserver` or `sppsvc`, and none
  writes `WindowsUpdate` restriction policies [FEATHER].
- **Recovery is not touched.** `WinREAgent`, `VSS` and System Restore remain
  available.
- **Networking, audio, input and notifications are not touched.** All services
  listed above stay enabled.
- **Core boot services are not touched.** The boot/core list above stays
  enabled. No service in this document is required to start Windows.
- **Other protected configuration:** `Winlogon` and licensing/SPP keys are
  never written [FEATHER].

Beyond the contract list, no service in this document is boot-critical. The
services discussed here are all optional components, which is why they are
candidates at all.

## 5. Open questions and follow-ups

1. Verify Windows 11 client startup types on a real Windows 11 image
   (`Get-Service` / `services.msc`) before shipping. Only [SG] values are
   currently documented, and [SG] is Windows Server 2016 guidance.
2. `dmwappushservice`: add an MDM-enrollment check so the recipe skips managed
   devices [SG].
3. `MapsBroker`: keep the recipe rule "only with Maps removal" and assert it in
   the guard [SG].
4. `XboxGipSvc`: confirm whether common controllers still work when it is
   disabled before enabling the `xbox` option on gaming desktops.
5. `feather-tasks`: confirm which of the listed tasks exist on each supported
   build and make missing tasks a no-op.
6. `feather-lowram-services`: document `WSearch` and `SysMain` restore steps in
   the user-facing docs (already required by the contract).
