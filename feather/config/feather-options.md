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
| `feather-ultra-services` | Ultra Low-RAM only | Disable `TrkWks`, `PcaSvc` and `DPS`. These are the only automatic, unprotected services that survived the ultra review; every other candidate was judged negligible or required. | Service Engineer |
| `feather-gaming-tuned` | Gaming profiles | Ensure Game Mode, hide Game Bar tips and turn off background recording while keeping the Xbox stack, DirectX and Gaming Services. | Gaming Engineer |
| `feather-privacy-hardened` | Privacy-Hardened only | Opt-in set: location off, input personalization and speech model updates off, sensitive app-permission denies, setting sync off, Start recommendations and Windows tips off, Edge sync/suggestions/third-party cookies off, OneSettings downloads off. | Privacy Engineer |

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
