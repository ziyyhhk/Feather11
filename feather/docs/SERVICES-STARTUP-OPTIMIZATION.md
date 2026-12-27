# Feather11 — Services & Startup Optimization

Strategy for minimizing background services and startup entries in Feather11 images while keeping Windows 11 stable and gaming-compatible. Every change is opt-in via a Feather recipe option, applied offline to the image hive, and reversible. Source of truth: `src/Tiny11Builder.Core/FeatherCatalog.cs`.

## Registry Start values

Service startup is controlled through the `Service(name, start)` helper, which writes `Start` under `{ControlSet}\Services\{name}` in the offline SYSTEM hive (`src/Tiny11Builder.Core/OfflineRegistry.cs`).

| Value | Meaning |
| --- | --- |
| 2 | Automatic |
| 3 | Manual |
| 4 | Disabled |

All Feather service disables use **4 (Disabled)**. No Feather service is set to Manual or Automatic; services that must run (Windows Update, Defender, audio, networking, RPC, servicing) keep their defaults and are guarded anyway.

## Guard rails (never touched)

**ProtectedServices** — never disabled by Feather11: WinDefend, WdFilter, WdNisSvc, SecurityHealthService, Sense, wuauserv, UsoSvc, WaaSMedicSvc, BITS, TrustedInstaller, msiserver, sppsvc, WinREAgent, VSS, RpcSs, RpcEptMapper, DcomLaunch, BrokerInfrastructure, SystemEventsBroker, gpsvc, ProfSvc, UserManager, Power, PlugPlay, CoreMessagingRegistrar, Themes, CryptSvc, Schedule, LSM, SamSs, StateRepository, AppXSvc, ClipSVC, Winmgmt, Dhcp, Dnscache, NlaSvc, netprofm, Wcmsvc, Nsi, Audiosrv, AudioEndpointBuilder, TabletInputService, camsvc, WpnService, WpnUserService, EventLog, mpssvc, BFE.

In particular Windows Update (`wuauserv`, `UsoSvc`, `WaaSMedicSvc`, `BITS`) and Defender (`WinDefend` and drivers) are never disabled, in any profile.

**ProtectedRegistryFragments** — Defender, Windows Update, Winlogon, SoftwareProtectionPlatform, licensing, Component Based Servicing and installer policy areas are off-limits to Feather policy writes.

## 1. Service disables — `feather-lowram-services` (Start = 4)

Low-RAM profile only. Start-menu search still opens without `WSearch` (indexed local results degrade) and prefetching stops without `SysMain`. Each disable is reversible with `sc config <name> start= auto` (or `demand`).

### Safe — applied by default in the low-RAM profile

| Service | Role | Risk if disabled |
| --- | --- | --- |
| WSearch | Windows Search indexing | Degraded local indexed search; search still opens |
| SysMain | Superfetch/prefetching | Slightly slower app launch; no idle RAM impact |
| DiagTrack | Connected user experiences / telemetry | None beyond telemetry loss |
| ALG | Application layer gateway (FTP/SIP/ICMP helpers) | Legacy; unused on typical desktops |
| AJRouter | QoS RSVP/AV router | Legacy; unused without QoS hardware |
| Browser | Computer Browser (LAN browsing) | Legacy; off by default on modern networks |
| diagnosticshub.standardcollector.service | Diagnostics Hub standard collector | None |
| DPS | Diagnostic Policy Service | Diagnostics may not auto-recover |
| FontCache | Windows Font Cache | Minor font load delay; apps use GDI+ fallback |
| lfsvc | Geolocation Location Service | Location-aware apps lose geolocation |
| lmhosts | LMHosts remote name resolution | Legacy NetBIOS name resolution |
| NetTcpPortSharing | WCF port sharing | Unused outside WCF hosting |
| PcaSvc | Program Compatibility Assistant | Compatibility prompts suppressed |
| PerfHost | Performance counter host | Perf counters unavailable |
| PhoneSvc | Phone linking service | Phone Link features affected |
| PrintNotify | Printer notifications | Printer UI notifications lost |
| QWAVE | QoS Wave Audio | Legacy QoS |
| RemoteAccess | Routing and remote access | RRAS/VPN server role (not client VPN) |
| SCardSvr | Smart card service | Smart-card auth unavailable |
| stisvc | Shell Hardware Detection / still imaging | Camera/scanner hardware events lost |
| TrkWks | Distributed Link Tracking Client | Offline file link tracking lost |
| WerSvc | Windows Error Reporting | Error reports not collected |
| wisvc | Windows Insider Service | Insider builds unaffected (not enrolled) |
| WpcMonSvc | Parental controls monitoring | Family features unavailable |
| WPDBusEnum | Portable device enumerator | MTP phone/media transfer affected |
| XboxGipSvc | Xbox Game Invite | Xbox social invites unavailable |

From `feather-legacy-services` (also Start = 4): RetailDemo, RemoteRegistry, WMPNetworkSvc, Fax, dmwappushservice — legacy retail/media/fax/WAP push services.

### Cautious — applied, but evaluate per hardware

| Service | Why cautious |
| --- | --- |
| MSDTC | Distributed transactions; some enterprise/server apps depend on it |
| seclogon | Secondary Logon; "Run as administrator" installers/elevation use it |
| SEMgrSvc | Session/enumeration manager; device session helpers may rely on it |
| SharedAccess | Internet Connection Sharing / hosted network; breaks ICS and soft-AP |
| SCardSvr | Smart cards; only matters if smart-card auth is used |
| WPDBusEnum | MTP/portable devices; only matters if phones are transferred over USB |

### Experimental

None. No service is disabled at the experimental level in the shipped recipes. Deliberately excluded candidates (e.g. AppMgmt, SessionLayer, UmRdlp) were rejected because there is no clear idle-RAM evidence and the breakage risk is unexplored.

## 2. Startup entries — `feather-startup-minimal`

Strips auto-start entries from the Run and RunOnce buckets:

- `HKLM\Software\Microsoft\Windows\CurrentVersion\Run`
- `HKLM\Software\Microsoft\Windows\CurrentVersion\RunOnce`
- `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` (Default user hive)
- `HKCU\Software\Microsoft\Windows\CurrentVersion\RunOnce` (Default user hive)
- Same four paths under `HKLM\Software\Wow6432Node\...` (32-bit application view)

All values under each bucket are cleared offline, so third-party updaters, OEM helpers and vendor tray apps do not launch at sign-in. Windows components do not rely on these buckets for boot.

Safety: **cautious**. Clearing the buckets is blunt — any ISV/OEM auto-start entry is removed, including ones a user may want (vendor control panels, GPU utilities, chat apps). Re-enable per-app in Settings > Apps > Startup after deployment, or restore values from the source image.

**Startup folder cleanup (not performed by the builder).** Remove shortcuts from:
- `%ALLUSERSPROFILE%\Microsoft\Windows\Start Menu\Programs\Startup` (`shell:common startup`)
- `%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup` (`shell:startup`)

per user profile after deployment. `RunOnceEx` is not targeted by Feather; handle manually if present.

## 3. Scheduled tasks disabled in place

Task XML is rewritten with `Enabled=false`; the file is retained and restorable by flipping `Enabled` back to `true`. Task folder allowlist excludes UpdateOrchestrator, Windows Defender, BitLocker, WinRE, Servicing, Maintenance, SystemRestore and Backup prefixes.

### `feather-tasks` (Balanced and Low-RAM)

| Task | Reason |
| --- | --- |
| Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser | Compatibility telemetry / upgrade rollout scoring |
| Microsoft\Windows\Application Experience\ProgramDataUpdater | Application-experience data collection |
| Microsoft\Windows\Customer Experience Improvement Program\Consolidator | CEIP upload |
| Microsoft\Windows\Customer Experience Improvement Program\UsbCeip | USB CEIP inventory |
| Microsoft\Windows\Windows Error Reporting\QueueReporting | Queued error-report upload |
| Microsoft\Windows\Autochk\Proxy | Disk-check telemetry upload |

### `feather-lowram-tasks` (Low-RAM only)

| Task | Reason |
| --- | --- |
| Microsoft\Windows\Feedback\Siuf\DmClient | Feedback Hub scenario collection |
| Microsoft\Windows\Feedback\Siuf\DmClientOnScenarioDownload | Feedback Hub scenario download |
| Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector | Disk diagnostic telemetry |
| Microsoft\Windows\Application Experience\StartupAppTask | Application-experience startup tracking |
| Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticResolver | Disk diagnostic resolver |

Safety: **safe**. All are telemetry/feedback/diagnostic tasks; none affect boot, updates, Defender or recovery.

## 4. Restoration

- Services: `sc config <name> start= auto` (e.g. `sc config WSearch start= auto`), then `sc start <name>` if needed.
- Scheduled tasks: set `<Enabled>true</Enabled>` in `C:\Windows\System32\Tasks\<task path>`.
- Run/RunOnce values: restore from the source image or re-add values; per-app startup is managed in Settings > Apps > Startup.
- Profile: rebuild with `feather11-balanced.json` instead of a low-RAM recipe to keep the full automatic service set.

## Safety assessment

| Area | Level | Notes |
| --- | --- | --- |
| feather-lowram-services | Safe (default set) / Cautious (MSDTC, seclogon, SEMgrSvc, SharedAccess, SCardSvr, WPDBusEnum) | No protected service touched; Update and Defender untouched |
| feather-startup-minimal | Cautious | Blunt bucket clear; reversible per-app |
| feather-tasks / feather-lowram-tasks | Safe | Telemetry/feedback only; XML retained |
| Startup folder cleanup | Manual | Not automated by the builder |
