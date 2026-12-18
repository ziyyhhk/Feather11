# Privacy policy map

Registry map for the three Feather-owned privacy options. Owner: Privacy
Engineer (role 23), with Windows architecture review (role 3). This file is the
reference for the `PolicyCatalog.ForOption` entries and for the guard checks
that assert the final offline image state.

Contract: `feather/config/feather-options.md`. The upstream `privacy` and `ads`
options are applied first; the Feather values below are applied afterwards so
the final value is deterministic.

## Scope and conventions

- **Hive** is one of `SOFTWARE`, `SYSTEM` or `default user NTUSER.DAT`,
  matching `PolicyHive` in `src/Tiny11Builder.Core/PolicyCatalog.cs`.
- **Registry path** is relative to the hive root. `SOFTWARE` +
  `Policies\Microsoft\Windows\DataCollection` means
  `HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection` at runtime;
  `default user NTUSER.DAT` + `Software\Microsoft\Messaging` means
  `HKCU\Software\Microsoft\Messaging` in a new profile.
- Every value in this map is `REG_DWORD`. No `REG_SZ` values are used.
- Offline hive files: `Windows\System32\config\SOFTWARE`,
  `Windows\System32\config\SYSTEM`, `Users\Default\NTUSER.DAT`.
- The SYSTEM hive is addressed through `ControlSet001`. Check
  `Select\Current` before writing; `ControlSet001` is current on stock media.
- Service `Start` values: `2` Automatic, `3` Manual, `4` Disabled
  (`SERVICE_DISABLED`, documented in the Win32 `CreateService` reference).
- Machine policy (`HKLM\...\Policies`) wins over user policy. Values in the
  default-user hive only reach profiles created after deployment.

## feather-telemetry-off

Purpose: reduce optional diagnostics without touching Windows Update,
Defender or the protected services. Upstream `privacy` writes
`AllowTelemetry=1`; this option must end with `0`.

| Option | Setting | Hive | Registry path | Value name | Type | Value | What Microsoft documents it does | Risk/tradeoff | How to restore |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `feather-telemetry-off` | Diagnostic data level (Allow Diagnostic Data) | SOFTWARE | `Policies\Microsoft\Windows\DataCollection` | `AllowTelemetry` | REG_DWORD | `0` | `0` = diagnostic data off (Security): no Windows diagnostic data is sent. Microsoft documents `0` as honored only on Enterprise, Education and Server editions; on Home/Pro it is equivalent to `1` (Required). Required data is Microsoft's documented minimum for Windows Update. | On a Pro-based image this is not actually off: Required diagnostic data still uploads. On Enterprise it removes update-failure and troubleshooting diagnostics. Windows Update and Defender keep working either way. | Delete the value (default: Required with user control) or set `1`. |
| `feather-telemetry-off` | Feedback notifications | SOFTWARE | `Policies\Microsoft\Windows\DataCollection` | `DoNotShowFeedbackNotifications` | REG_DWORD | `1` | "Do not show feedback notifications": Windows stops prompting for feedback. Manual feedback through Feedback Hub is unaffected. | Feedback prompts disappear. No functional loss. | Delete the value. |
| `feather-telemetry-off` | Windows Error Reporting | SOFTWARE | `Policies\Microsoft\Windows\Windows Error Reporting` | `Disabled` | REG_DWORD | `1` | "Disable Windows Error Reporting": WER collects information about issues Windows detects, reports it to Microsoft and offers known solutions. The WER guidance shows this value at `0` when WER is enabled. | Crashes and hangs are no longer reported or matched to Microsoft solutions. Local troubleshooting relies on event logs and dumps you collect yourself. | Delete the value (or set `0`). |
| `feather-telemetry-off` | Application Telemetry | SOFTWARE | `Policies\Microsoft\Windows\AppCompat` | `AITEnable` | REG_DWORD | `0` | "Turn off Application Telemetry": stops collection of anonymous usage data for Windows components by apps. Also off when the Customer Experience Improvement Program is off. | App-compat/usage diagnostics are lost. No end-user feature is removed. | Delete the value (default on) or set `1`. |
| `feather-telemetry-off` | Inventory Collector | SOFTWARE | `Policies\Microsoft\Windows\AppCompat` | `DisableInventory` | REG_DWORD | `1` | "Turn off Inventory Collector": stops inventorying apps, files, devices and drivers for Microsoft compatibility analysis; also disables PCA installation-data collection. | Program Compatibility Assistant receives less data. No user feature is removed. | Delete the value (default on) or set `0`. |
| `feather-telemetry-off` | Connected User Experiences and Telemetry service | SYSTEM | `ControlSet001\Services\DiagTrack` | `Start` | REG_DWORD | `4` | DiagTrack is Automatic by default and manages event-driven collection and transmission of diagnostic and usage data. Microsoft's Windows IoT Enterprise service guidance marks it "OK to disable". | Stops all diagnostic upload, including Required data: Feedback Hub, diagnostic troubleshooting and Windows Update for Business reports lose their data, and some enterprise agents that expect the service log errors. Windows Update, Defender and notifications keep working. | Set `Start` to `2` (Automatic, the documented default). Do not delete `Start`. |
| `feather-legacy-services` | Device Management WAP Push message Routing service | SYSTEM | `ControlSet001\Services\dmwappushservice` | `Start` | REG_DWORD | `4` | `dmwappushservice` is Manual by default and routes wireless application push messages. Microsoft's IoT Enterprise guidance lists it with "no guidance" on disabling. | MDM/Intune enrollment and device sync can fail (Microsoft's Intune troubleshooting notes the service is required). Consumer PCs without MDM are unaffected. | Set `Start` to `3` (Manual, the documented default). |

Notes:

- If WER is ever re-enabled for troubleshooting, Microsoft documents the
  companion value `DontSendAdditionalData=1` under the same key. It is not
  applied here because `Disabled=1` already stops WER.
- The per-user feedback alternative (`Software\Microsoft\Siuf\Rules` with
  `PeriodInNanoSeconds=0` and `NumberOfSIUFInPeriod=0` in NTUSER.DAT) is
  documented but redundant with `DoNotShowFeedbackNotifications`; it is not
  applied.
- Disabling `DiagTrack` overlaps `AllowTelemetry=0`. Both are in the option
  contract. If strict Required-level telemetry is ever wanted, keep DiagTrack
  enabled and use `AllowTelemetry=1` instead.

## feather-background-apps

Purpose: turn off Delivery
Optimization peering, Edge background mode/startup boost and message sync.

| Option | Setting | Hive | Registry path | Value name | Type | Value | What Microsoft documents it does | Risk/tradeoff | How to restore |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `feather-deny-background-apps` | Let Windows apps run in the background | SOFTWARE | `Policies\Microsoft\Windows\AppPrivacy` | `LetAppsRunInBackground` | REG_DWORD | `2` | App Privacy "Force Deny": Windows apps cannot run in the background. Microsoft notes that some apps, including Cortana and Search, might not function as expected. | Packaged apps lose background tasks: mail/message sync, live tiles, background updates and some app notifications. Foreground use still works. | Delete the value (User in control) or set `0`. |
| `feather-background-apps` | Delivery Optimization download mode | SOFTWARE | `Policies\Microsoft\Windows\DeliveryOptimization` | `DODownloadMode` | REG_DWORD | `0` | "Download Mode" HTTP Only (`0`) disables peer-to-peer caching while Delivery Optimization still downloads over HTTP from the original source or Microsoft Connected Cache. Default is LAN peering (`1`). Simple (`99`) also disables peering but turns off Delivery Optimization cloud services; Bypass (`100`) is deprecated on Windows 11. | No LAN peer sharing, so multi-PC networks use more internet bandwidth. Delivery Optimization still downloads updates. | Delete the value (default `1`) or set `1`. |
| `feather-background-apps` | Edge background mode | SOFTWARE | `Policies\Microsoft\Edge` | `BackgroundModeEnabled` | REG_DWORD | `0` | "Continue running background apps after Microsoft Edge closes": disabled. Edge processes do not stay alive after the last window closes. Edge 77+. | Background extensions and web apps stop; Edge cold start is slower. | Delete the value (default off, user-settable) or set `1`. |
| `feather-background-apps` | Edge startup boost | SOFTWARE | `Policies\Microsoft\Edge` | `StartupBoostEnabled` | REG_DWORD | `0` | "Enable startup boost": disabled. Edge does not start processes at sign-in or restart in the background after the last window closes. Edge 88+. | Slower first Edge launch. | Delete the value or set `1`. |
| `feather-background-apps` | Message Service cloud sync | SOFTWARE | `Policies\Microsoft\Windows\Messaging` | `AllowMessageSync` | REG_DWORD | `0` | "Allow Message Service Cloud Sync": disabled. Text/MMS messages are not synchronized through the cloud. | Messages no longer sync across devices or with Phone Link. | Delete the value. |
| `feather-background-apps` | Messaging app cloud sync (user) | default user NTUSER.DAT | `Software\Microsoft\Messaging` | `CloudServiceSyncEnabled` | REG_DWORD | `0` | Documented as the way to "turn off Messaging cloud sync". Microsoft notes there is no Group Policy for this key. | Same as above for the user-scoped Messaging component. | Delete the value (or set `1`). |

## feather-activity-history

Purpose: stop activity-history publication/upload and cross-device clipboard
sync. Four machine values live under the OS Policies key and two more are written
to the default-user hive.

| Option | Setting | Hive | Registry path | Value name | Type | Value | What Microsoft documents it does | Risk/tradeoff | How to restore |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `feather-activity-history` | Activity feed | SOFTWARE | `Policies\Microsoft\Windows\System` | `EnableActivityFeed` | REG_DWORD | `0` | OS Policies "Enables Activity Feed": activities cannot be published and ActivityFeed disables cloud sync. Applies to Windows 10 1709+ and Windows 11. | Timeline/activity history is gone and cross-device resume is lost. Task View still opens. | Delete the value (default `1`). |
| `feather-activity-history` | Publish User Activities | SOFTWARE | `Policies\Microsoft\Windows\System` | `PublishUserActivities` | REG_DWORD | `0` | OS Policies "Allow publishing of User Activities": apps and the OS cannot publish user activities. Windows 10 1709+ and Windows 11. | No activity cards are generated. | Delete the value (default `1`). |
| `feather-activity-history` | Upload User Activities | SOFTWARE | `Policies\Microsoft\Windows\System` | `UploadUserActivities` | REG_DWORD | `0` | OS Policies "Allow upload of User Activities": published activities cannot be uploaded. Windows 10 1803+ and Windows 11. Deletion of activities is independent of this setting. | No cross-device activity upload. | Delete the value (default `1`). |
| `feather-activity-history` | Cross-device clipboard | SOFTWARE | `Policies\Microsoft\Windows\System` | `AllowCrossDeviceClipboard` | REG_DWORD | `0` | "Allow Clipboard synchronization across devices": clipboard contents cannot synchronize between devices. Windows 10 1809+ and Windows 11. Sync normally requires a Microsoft account or Microsoft Entra account. | Clipboard sync across devices is lost. Local clipboard and clipboard history keep working. | Delete the value (default `1`). |

## Deliberately not changed

- **Microsoft Defender Antivirus** (`WinDefend`, `WdFilter`, `WdNisSvc`,
  `SecurityHealthService`, `Sense`): malware protection is not optional
  diagnostics. Disabling it would be a security regression, not an
  optimization, and the guard protects these services. Defender's own product
  telemetry is separate from Windows diagnostic data.
- **Windows Update** (`wuauserv`, `UsoSvc`, `WaaSMedicSvc`, `BITS`,
  `TrustedInstaller`, `msiserver`, `sppsvc`): servicing must keep working.
  Microsoft documents Required diagnostic data as the minimum recommended
  level when Windows Update is used, and the guard rejects Windows Update
  restriction policies. Cutting update traffic leaves the machine unpatched.
- **Location**: a user-consent setting used by Find My Device, Maps, search and
  automatic time zone. Turning it off is a functional choice, not a
  performance one, and per-app consent in Settings is the documented control.
- **Windows Search index**: the local index powers Start menu and File
  Explorer search and is not an upload of diagnostic data. The separate
  `feather-lowram-services` option disables Search indexing in the Low-RAM
  profile only, with the documented degradation.
- **Push notifications** (`WpnService`, `WpnUserService`): protected shell
  infrastructure that apps depend on. Disabling it breaks notifications
  without removing telemetry.
- **Audio** (`Audiosrv`, `AudioEndpointBuilder`): core functionality with no
  privacy benefit.
- **Networking** (`Dhcp`, `Dnscache`, `NlaSvc`, `netprofm`, `Wcmsvc`, `Nsi`):
  connectivity, updates, Defender and activation all depend on it. No privacy
  benefit from touching it.
- **Licensing/SPP** (`sppsvc`, SPP registry keys): activation must keep
  working, and the guard forbids writes. Tampering is a legal and functional
  hazard, not a privacy control.

These are the same lines the guard enforces in
`feather/config/feather-options.md` ("Protected Windows functionality" and
"Never permitted").

## Edition and build support differences

- **AllowTelemetry off**: documented only for Enterprise, Education and
  Server. Home and Pro treat `0` as `1` (Required). Expect a Pro-based
  Feather11 image to keep Required-level diagnostic data even with this map
  applied.
- **Group Policy vs registry**: Pro and above have the GP editor; Home does
  not. The registry values are still authored offline for all editions, and
  the edition-specific notes above still apply.
- **App Privacy / Activity / Clipboard**: documented for Windows 11
  (21H2+) and the Windows 10 versions listed in the tables.
- **Edge policies**: only apply while Microsoft Edge is installed
  (Feather keeps Edge and WebView2 for application compatibility) and depend
  on the Edge version (77+ / 88+). They do not affect WebView2 apps.
- **Messaging policies**: inert if the Messaging/Phone Link apps are removed.
- **Services**: the "OK to disable" / "no guidance" ratings come from
  Microsoft's Windows IoT Enterprise guidance. The service names and defaults
  are the same on client Windows 11; ARM64 and AMD64 images use the same
  registry layout.
- **Activity history UI**: the policies are the supported control even where a
  given build's Settings page changes. The values are harmless if the feature
  is absent.

## Sources

- Configure Windows diagnostic data in your organization:
  https://learn.microsoft.com/en-us/windows/privacy/configure-windows-diagnostic-data-in-your-organization
- Manage connections from Windows OS components to Microsoft services:
  https://learn.microsoft.com/en-us/windows/privacy/manage-connections-from-windows-operating-system-components-to-microsoft-services
- Privacy Policy CSP (EnableActivityFeed, PublishUserActivities,
  UploadUserActivities, AllowCrossDeviceClipboard):
  https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-privacy
- System Policy CSP (AllowTelemetry):
  https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-system
- ADMX_AppCompat Policy CSP (AITEnable, DisableInventory):
  https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-admx-appcompat
- Delivery Optimization reference (DODownloadMode values):
  https://learn.microsoft.com/en-us/windows/deployment/update/waas-delivery-optimization-reference
- Microsoft Edge policies (BackgroundModeEnabled, StartupBoostEnabled):
  https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies
- Guidance on configuring system services (Windows IoT Enterprise):
  https://learn.microsoft.com/en-us/windows/iot/iot-enterprise/optimize/services
- Windows Error Reporting and Windows diagnostics enablement guidance:
  https://learn.microsoft.com/en-us/troubleshoot/windows-client/system-management-components/windows-error-reporting-diagnostics-enablement-guidance
- CreateServiceW (`SERVICE_DISABLED` = 4):
  https://learn.microsoft.com/en-us/windows/win32/api/winsvc/nf-winsvc-createservicew
