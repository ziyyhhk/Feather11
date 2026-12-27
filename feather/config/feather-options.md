# Feather11 option specification

This file is the contract shared by the Feather11 recipes, the C# policy
catalog and the PowerShell validation scripts. Option IDs are
consumed by the upstream `BuildRecipe.SelectedOptions` field, so they must be
stable, lower-case and unique.

## Feather-owned options

| Option ID | Profiles | Purpose | Owner |
| --- | --- | --- | --- |
| `feather-telemetry-off` | Balanced, Low-RAM | Reduce optional diagnostics: telemetry policy, feedback notifications, Error Reporting, Application Compatibility inventory and `DiagTrack`. Required security and update diagnostics are not blocked. | Privacy Engineer |
| `feather-background-apps` | Balanced, Low-RAM | Turn off Delivery Optimization peering, Edge background mode / startup boost, and message sync. | CPU Engineer |
| `feather-deny-background-apps` | Low-RAM only | Force-deny background execution to packaged apps and turn off the user background-apps setting. Microsoft documents that Search and some apps may not behave as expected, so it is not in Balanced. | RAM Engineer |
| `feather-activity-history` | Balanced, Low-RAM | Stop activity-history publication/upload and cross-device clipboard sync. | Privacy Engineer |
| `feather-shell-responsiveness` | Balanced, Low-RAM | Remove artificial shell delays (startup delay, menu delay) and Store suggestions in Open-with / new-app alerts. | UI Responsiveness Engineer |
| `feather-tasks` | Balanced, Low-RAM | Disable a reviewed allowlist of telemetry, CEIP and error-reporting scheduled tasks by editing their XML `Enabled` value. Files are kept so the change is reversible. | Scheduled Tasks Engineer |
| `feather-legacy-services` | Low-RAM | Disable legacy optional services that have no consumer on a Feather11 install (retail demo, remote registry, media sharing, fax, WAP push). | Service Engineer |
| `feather-lowram-services` | Low-RAM only | Disable Search indexing and SysMain. Start-menu search and prefetching degrade; documented and reversible. | RAM Engineer |
| `feather-lowram-tasks` | Low-RAM only | Disable feedback, disk-diagnostic and CEIP tasks in addition to `feather-tasks`. | Scheduled Tasks Engineer |
| `feather-game-mode-optimized` | Balanced, Low-RAM | Turn Game Mode on so Windows prioritizes the foreground game and limits background activity during play. No services are touched. | Gaming Engineer |
| `feather-game-dvr-off` | Balanced, Low-RAM | Turn Game DVR recording off by policy and per-user default. Game Bar stays installed; only capture is disabled. | Gaming Engineer |
| `feather-background-recording-off` | Balanced, Low-RAM | Turn off background recording (historical video / save historical video) while keeping manual capture available. | Gaming Engineer |
| `feather-gpu-scheduling` | Balanced, Low-RAM | Enable hardware-accelerated GPU scheduling (`HwSchMode=2`). Honored only on WDDM 2.7+ drivers; ignored otherwise. | Gaming Engineer |
| `feather-disable-overlays` | Balanced, Low-RAM | Turn off Game Bar startup panel/tips, Nexus integration and auto Game Mode by default. Third-party overlays (Steam, Discord, NVIDIA/AMD/Intel) are per-app user settings. | Gaming Engineer |
| `feather-gaming-power-plan` | Balanced only | Disable Connected/Modern Standby for lower wake latency and select the High Performance power scheme at first boot. Skipped in Low-RAM because it changes sleep/standby behavior on mobile hardware. | Gaming Engineer |

## Upstream options that Feather11 improves (same ID)

- `search`: adds `DisableWebSearch`, `ConnectedSearchUseWeb` and
  `AllowCortana`. Local search and the search index remain functional.
- `edge`: adds `StartupBoostEnabled=0` and `BackgroundModeEnabled=0` while
  keeping Edge and WebView2 installed for application compatibility.
- `xbox`: disables Xbox services and Game DVR only when the Xbox apps are
  selected for removal.
- `maps`: disables `MapsBroker` only when the Maps apps are removed.
- `privacy`, `ads`, `copilot`, `widgets`, `oobe`: unchanged upstream behavior;
  Feather options are applied afterwards so the final value is deterministic.

## Never permitted in shipped Feather11 recipes

These are rejected by the Feather tests and the PowerShell validator for the
Balanced and Low-RAM profiles:

- `Flavor: Core` or `CoreAcknowledged: true`
- `remove-wow64`, `remove-desktop-netfx`, `remove-ime-files`,
  `remove-speech-files`, `remove-print-drivers`
- `edge-files` (removes WebView2) and `onedrive-files`
- `device-encryption` (weakens default disk encryption)
- `hardware-bypass` (not a performance optimization)
- Any `ExpertActions` entry that removes a package, app, feature, capability,
  system app, component payload or file. Only `Service` + `Disable` is allowed.

`reserved-storage` and `remove-extra-media` are permitted only in an explicitly
named experimental recipe, never in the default profiles.

## Protected Windows functionality

Every Feather change must leave these working. The guard and tests treat them
as protected:

- Windows Update and servicing: `wuauserv`, `UsoSvc`, `WaaSMedicSvc`, `BITS`,
  `TrustedInstaller`, `msiserver`, `sppsvc`
- Security: `WinDefend`, `WdFilter`, `WdNisSvc`, `SecurityHealthService`,
  `Sense`, `EventLog`, firewall (`mpssvc`, `BFE`)
- Recovery: `WinREAgent`, WinRE payload, `VSS`, `SystemRestore`
- Boot and core: `RpcSs`, `DcomLaunch`, `BrokerInfrastructure`,
  `SystemEventsBroker`, `gpsvc`, `ProfSvc`, `UserManager`, `Power`, `PlugPlay`,
  `CoreMessagingRegistrar`, `Themes`
- Networking: `Dhcp`, `Dnscache`, `NlaSvc`, `netprofm`, `Wcmsvc`, `Nsi`
- Audio/input: `Audiosrv`, `AudioEndpointBuilder`, `TabletInputService`,
  `camsvc`
- Notifications: `WpnService`, `WpnUserService`

No policy may write to `Windows Defender`, `WindowsUpdate` (restriction
policies), `Winlogon`, licensing/SPP keys, or the services above.
