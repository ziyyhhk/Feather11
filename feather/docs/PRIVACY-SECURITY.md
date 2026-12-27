# Feather11 Privacy & Security Configuration

This document describes the privacy settings applied by Feather11 and the security controls that are deliberately preserved. It is the reference for `src/Tiny11Builder.Core/FeatherCatalog.cs` and `src/Tiny11Builder.Core/PolicyCatalog.cs`.

## Privacy settings applied

The following privacy reductions are applied offline to the image. All are opt-in via Feather recipe options; the upstream Tiny11 presets never select them.

### Telemetry and diagnostics

| Setting | Registry path | Value | Effect |
|---|---|---|---|
| Diagnostic data level (`AllowTelemetry`) | `Policies\Microsoft\Windows\DataCollection` | `0` | Diagnostic data set to minimum policy value. On Enterprise/Education/Server this is honored as off; on Home/Pro it is equivalent to Required. |
| Feedback notifications | `Policies\Microsoft\Windows\DataCollection` | `DoNotShowFeedbackNotifications` = `1` | Stops Windows from prompting for feedback. Manual Feedback Hub use is unaffected. |
| Device name in telemetry | `Policies\Microsoft\Windows\DataCollection` | `AllowDeviceNameInTelemetry` = `0` | Device name is not attached to diagnostic data. |
| Max telemetry allowed (hardened) | `Policies\Microsoft\Windows\DataCollection` | `MaxTelemetryAllowed` = `0` | Caps diagnostic data at the lowest level. |
| Windows Error Reporting | `Policies\Microsoft\Windows\Windows Error Reporting` | `Disabled` = `1` | Crash/hang reports are not sent to Microsoft. |
| WER additional data (hardened) | `Policies\Microsoft\Windows\Windows Error Reporting` | `DontSendAdditionalData` = `1` | No additional data is attached to error reports. |
| WER UI (hardened) | `Policies\Microsoft\Windows\Windows Error Reporting` | `DontShowUI` = `1` | Error-reporting UI is suppressed. |
| WER consent (hardened) | `Software\Microsoft\Windows\Windows Error Reporting` | `Consent` = `1` | User is never prompted to send reports. |
| App Telemetry | `Policies\Microsoft\Windows\AppCompat` | `AITEnable` = `0` | App-usage telemetry collection is off. |
| Inventory Collector | `Policies\Microsoft\Windows\AppCompat` | `DisableInventory` = `1` | App/file/device/driver inventory for compatibility analysis is off. |
| Program Compatibility Assistant (hardened) | `Policies\Microsoft\Windows\AppCompat` | `DisablePCA` = `1` | PCA telemetry is off. |
| UAR auto-send (hardened) | `Policies\Microsoft\Windows\AppCompat` | `UARAutoSend` = `0` | Automatic compatibility-report sending is off. |
| DiagTrack service | `ControlSet001\Services\DiagTrack` | `Start` = `4` (disabled) | Diagnostic Usage Data service is disabled. Safe to disable per Microsoft IoT guidance. Windows Update and Defender keep working. |

### Activity history and cross-device sync

| Setting | Registry path | Value | Effect |
|---|---|---|---|
| Activity feed | `Policies\Microsoft\Windows\System` | `EnableActivityFeed` = `0` | Activity publishing and cloud sync are off. Task View still opens. |
| Publish user activities | `Policies\Microsoft\Windows\System` | `PublishUserActivities` = `0` | Apps and OS cannot publish user activities. |
| Upload user activities | `Policies\Microsoft\Windows\System` | `UploadUserActivities` = `0` | Published activities cannot be uploaded. |
| Cross-device clipboard | `Policies\Microsoft\Windows\System` | `AllowCrossDeviceClipboard` = `0` | Clipboard sync between devices is off. Local clipboard history is kept. |
| Publish user activities (user) | `Software\Microsoft\Windows\CurrentVersion\Privacy` | `PublishUserActivities` = `0` | Default-user scope for activity publishing. |
| Upload user activities (user) | `Software\Microsoft\Windows\CurrentVersion\Privacy` | `UploadUserActivities` = `0` | Default-user scope for activity upload. |
| Activity Feed enabled (hardened) | `Software\Microsoft\Windows\CurrentVersion\ActivityFeed` | `Enabled` = `0` | Default-user activity feed is off. |

### Cloud content and consumer features

| Setting | Registry path | Value | Effect |
|---|---|---|---|
| Disable Windows consumer features | `Policies\Microsoft\Windows\CloudContent` | `DisableWindowsConsumerFeatures` = `1` | Consumer-oriented features and content are off. |
| Disable consumer account state content | `Policies\Microsoft\Windows\CloudContent` | `DisableConsumerAccountStateContent` = `1` | Account-state content is off. |
| Disable cloud-optimized content | `Policies\Microsoft\Windows\CloudContent` | `DisableCloudOptimizedContent` = `1` | Cloud-optimized suggestions are off. |
| Disable Windows Spotlight | `Software\Policies\Microsoft\Windows\CloudContent` | `DisableWindowsSpotlightFeatures` = `1` | Windows Spotlight is off. |
| Disable third-party suggestions | `Software\Policies\Microsoft\Windows\CloudContent` | `DisableThirdPartySuggestions` = `1` | Third-party content suggestions are off. |
| Disable tailored experiences (user) | `Software\Policies\Microsoft\Windows\CloudContent` | `DisableTailoredExperiencesWithDiagnosticData` = `1` | Tailored experiences based on diagnostic data are off. |
| Disable tailored experiences (hardened, machine) | `Policies\Microsoft\Windows\CloudContent` | `DisableTailoredExperiencesWithDiagnosticData` = `1` | Machine-wide tailored experiences are off. |
| Content delivery (all subscribed content) | `Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager` | Multiple = `0` | Subscribed content, preinstalled apps, silent installs, soft landing, system-pane suggestions are off. |
| Push to install | `Policies\Microsoft\PushToInstall` | `DisablePushToInstall` = `1` | Automatic app push installation is off. |
| Teams auto-install | `Policies\Microsoft\Teams` | `DisableInstallation` = `1` | Teams is not auto-installed. |
| Windows Mail | `Policies\Microsoft\Windows\Windows Mail` | `PreventRun` = `1` | Windows Mail is prevented from running. |

### Background apps and search

| Setting | Registry path | Value | Effect |
|---|---|---|---|
| Delivery Optimization download mode | `Policies\Microsoft\Windows\DeliveryOptimization` | `DODownloadMode` = `0` | Peer-to-peer peering is off; updates still download over HTTP. |
| Edge background mode | `Policies\Microsoft\Edge` | `BackgroundModeEnabled` = `0` | Edge does not stay alive after the last window closes. |
| Edge startup boost | `Policies\Microsoft\Edge` | `StartupBoostEnabled` = `0` | Edge does not pre-launch at sign-in. |
| Message sync | `Policies\Microsoft\Windows\Messaging` | `AllowMessageSync` = `0` | Cloud message sync is off. |
| Messaging cloud sync (user) | `Software\Microsoft\Messaging` | `CloudServiceSyncEnabled` = `0` | Default-user messaging cloud sync is off. |
| Search box suggestions | `Software\Policies\Microsoft\Windows\Explorer` | `DisableSearchBoxSuggestions` = `1` | Web suggestions in the Start/search box are off. |
| Cloud search | `Policies\Microsoft\Windows\Windows Search` | `AllowCloudSearch` = `0` | Cloud search results are off. |
| Web search | `Policies\Microsoft\Windows\Windows Search` | `DisableWebSearch` = `1` | Web results in Windows Search are off. |
| Connected search (web) | `Policies\Microsoft\Windows\Windows Search` | `ConnectedSearchUseWeb` = `0` | Web-connected search is off. |
| Connected search (metered) | `Policies\Microsoft\Windows\Windows Search` | `ConnectedSearchUseWebOverMeteredConnection` = `0` | Web search over metered connections is off. |
| Cortana | `Policies\Microsoft\Windows\Windows Search` | `AllowCortana` = `0` | Cortana is disabled in search. |

### Copilot and widgets

| Setting | Registry path | Value | Effect |
|---|---|---|---|
| Turn off Windows Copilot | `Policies\Microsoft\Windows\WindowsCopilot` | `TurnOffWindowsCopilot` = `1` | Copilot is disabled. |
| Turn off Windows Copilot (user) | `Software\Policies\Microsoft\Windows\WindowsCopilot` | `TurnOffWindowsCopilot` = `1` | Default-user Copilot is off. |
| Disable AI data analysis | `Policies\Microsoft\Windows\WindowsAI` | `DisableAIDataAnalysis` = `1` | AI data analysis is off. |
| Disable AI data analysis (user) | `Software\Policies\Microsoft\Windows\WindowsAI` | `DisableAIDataAnalysis` = `1` | Default-user AI data analysis is off. |
| Show Copilot button | `Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced` | `ShowCopilotButton` = `0` | Copilot button is hidden. |
| Allow news and interests | `Policies\Microsoft\Dsh` | `AllowNewsAndInterests` = `0` | Widgets/news-and-interests feed is off. |

### Advertising and personalization

| Setting | Registry path | Value | Effect |
|---|---|---|---|
| Advertising ID disabled | `Policies\Microsoft\Windows\AdvertisingInfo` | `DisabledByGroupPolicy` = `1` | Advertising ID is off by policy. |
| Advertising ID enabled (user) | `Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo` | `Enabled` = `0` | Default-user advertising ID is off. |
| Tailored experiences | `Software\Microsoft\Windows\CurrentVersion\Privacy` | `TailoredExperiencesWithDiagnosticDataEnabled` = `0` | Tailored experiences are off. |
| Online speech acceptance | `Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy` | `HasAccepted` = `0` | Online speech services are not accepted. |
| Input personalization (TIPC) | `Software\Microsoft\Input\TIPC` | `Enabled` = `0` | Typing/ink personalization is off. |
| Restrict implicit ink | `Software\Microsoft\InputPersonalization` | `RestrictImplicitInkCollection` = `1` | Implicit ink collection is restricted. |
| Restrict implicit text | `Software\Microsoft\InputPersonalization` | `RestrictImplicitTextCollection` = `1` | Implicit text collection is restricted. |
| Harvest contacts | `Software\Microsoft\InputPersonalization\TrainedDataStore` | `HarvestContacts` = `0` | Contact harvesting for input personalization is off. |

### Scheduled tasks (feather-tasks / feather-lowram-tasks)

The following tasks are disabled in place (XML retained, `Enabled=false`, restorable):

- Microsoft Compatibility Appraiser, ProgramDataUpdater (compat telemetry)
- CEIP Consolidator, USB CeIP (customer experience upload)
- QueueReporting (error-report upload)
- Autochk Proxy (disk-check telemetry)
- Siuf DmClient, Siuf DmClientOnScenarioDownload (feedback scenarios)
- DiskDiagnosticDataCollector, DiskDiagnosticResolver (disk diagnostics)
- StartupAppTask (application-experience startup tracking)

## Security preserved

The following security controls are intentionally left intact and are protected by the `ProtectedServices` and `ProtectedRegistryFragments` guards in `FeatherCatalog.cs`. No Feather policy disables them or writes to their registry areas.

| Control | Protected as | Reason |
|---|---|---|
| Microsoft Defender Antivirus | `ProtectedServices` (`WinDefend`, `WdFilter`, `WdNisSvc`, `SecurityHealthService`, `Sense`) + `ProtectedRegistryFragments` (`Policies\Microsoft\Windows Defender`, `Microsoft\Windows Defender`) | Malware protection is not optional diagnostics. Disabling it is a security regression. |
| Windows Update servicing | `ProtectedServices` (`wuauserv`, `UsoSvc`, `WaaSMedicSvc`, `BITS`, `TrustedInstaller`, `msiserver`, `sppsvc`) + `ProtectedRegistryFragments` (`Policies\Microsoft\Windows\WindowsUpdate`, `Microsoft\Windows\WindowsUpdate`, `Microsoft\Windows\CurrentVersion\WindowsUpdate`) | Security patches require servicing. Required diagnostic data is the documented minimum when Windows Update is used. |
| Windows Firewall | `ProtectedServices` (`mpssvc`, `BFE`) | Network protection must keep working. |
| SmartScreen | intact (no Feather policy touches it) | Reputation-based protection against malicious downloads/sites. |
| Secure Boot | intact (no Feather policy touches it) | Boot integrity; required for TPM/Windows 11 security baseline. |
| TPM | intact (no Feather policy touches it) | Hardware-backed key storage and measured boot. |
| WinRE | `ProtectedServices` (`WinREAgent`, `VSS`) | Windows Recovery Environment is required for system recovery. |
| VBS / HVCI | intact where supported by hardware | Memory integrity and hypervisor-protected code integrity are not disabled by any Feather option. |

## What cannot be disabled safely

The following are explicitly protected and must remain enabled:

- **Defender** — malware protection. The guard rejects any write to Defender services or registry.
- **Windows Update** — security patches. Required diagnostic data is the documented minimum for servicing; update restriction policies are rejected by the guard.
- **Windows Firewall** — network protection. `mpssvc`/`BFE` are protected services.
- **WinRE** — system recovery. `WinREAgent`/`VSS` are protected services.
- **TPM / Secure Boot** — hardware root of trust and boot integrity. No Feather option touches them.

## feather-privacy-hardened option

New FeatherCatalog option `feather-privacy-hardened` (in `src/Tiny11Builder.Core/FeatherCatalog.cs:244`).

**Purpose:** Additional privacy telemetry reductions beyond `feather-telemetry-off`, `feather-activity-history`, `feather-background-apps`, and the upstream `ads`/`privacy` options. All changes are registry-policy only; no services are touched and no protected registry fragments are written.

**Policies applied:**

| Category | Setting | Registry path | Value |
|---|---|---|---|
| Diagnostics | `MaxTelemetryAllowed` | `Policies\Microsoft\Windows\DataCollection` | `0` |
| Error reporting | `DontSendAdditionalData` | `Policies\Microsoft\Windows\Windows Error Reporting` | `1` |
| Error reporting | `DontShowUI` | `Policies\Microsoft\Windows\Windows Error Reporting` | `1` |
| Error reporting | `Consent` | `Software\Microsoft\Windows\Windows Error Reporting` | `1` |
| AppCompat inventory | `DisablePCA` | `Policies\Microsoft\Windows\AppCompat` | `1` |
| AppCompat inventory | `UARAutoSend` | `Policies\Microsoft\Windows\AppCompat` | `0` |
| Activity history | `Enabled` | `Software\Microsoft\Windows\CurrentVersion\ActivityFeed` | `0` |
| Cloud content | `DisableTailoredExperiencesWithDiagnosticData` | `Policies\Microsoft\Windows\CloudContent` | `1` |

**Safety:** None of these policies target `ProtectedServices` or `ProtectedRegistryFragments`. Defender, Windows Update, firewall, SmartScreen, WinRE, TPM, Secure Boot, and VBS/HVCI are unaffected.

## feather11-privacy-hardened recipe

The recipe `feather/recipes/feather11-privacy-hardened.json` combines the base privacy options with `feather-privacy-hardened`. Selected privacy-related Feather options:

- `feather-telemetry-off`, `feather-background-apps`, `feather-deny-background-apps`, `feather-activity-history`, `feather-tasks`, `feather-privacy-hardened`
- Upstream: `ads`, `privacy`, `copilot`, `widgets`, `search`, `onedrive`, `edge`, `oobe`

## What remains enabled and why

| Control | Why it stays on |
|---|---|
| Microsoft Defender | Malware protection is a security requirement, not telemetry. Disabling it would be a regression. |
| Windows Update | Security patches keep the system safe. Required diagnostic data is the documented minimum when updating. |
| WinRE | Recovery environment is needed to repair or restore the system after failure. |
| Windows Firewall | Network-level protection against inbound/outbound threats. |
| SmartScreen | Reputation-based protection for downloads and sites. |
| Secure Boot / TPM | Hardware root of trust and measured boot; required by the Windows 11 security baseline. |
| VBS / HVCI | Memory integrity and code integrity where hardware supports it. |

## Guard contract

`ProtectedServices` and `ProtectedRegistryFragments` in `FeatherCatalog.cs` form a minimum guard: no Feather option may disable a protected service or write to a protected registry area. The privacy-hardened option was verified against this guard — it writes only to non-protected `SOFTWARE` policy keys and default-user keys, and registers no service changes.
