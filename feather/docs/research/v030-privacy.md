# v0.3.0 privacy hardening

> **Research snapshot.** This document proposes changes; it changes no recipe,
> no code and no contract. The runtime source of truth stays
> `src/Tiny11Builder.Core/FeatherCatalog.cs` and `PolicyCatalog.cs`. Where this
> document differs from them, the code is authoritative. No build and no VM run
> was performed for this document, and no privacy or network number is claimed.

| Field | Value |
| --- | --- |
| Project | Feather11 (Windows 11 image builder fork of Tiny11 Builder) |
| Branch | `feather11-v0.3.0-optimization` |
| Owner roles | Privacy Engineer (23), Windows Architecture Review (3), Windows Security Engineer (24) |
| Contract | [`feather/config/feather-options.md`](../../config/feather-options.md) |
| Runtime sources | `src/Tiny11Builder.Core/FeatherCatalog.cs`, `src/Tiny11Builder.Core/PolicyCatalog.cs` |
| Supporting research | [`privacy-policy-map.md`](privacy-policy-map.md), [`OPTIMIZATIONS.md`](../OPTIMIZATIONS.md), [`service-task-risk-matrix.md`](service-task-risk-matrix.md) |
| Date | 2026-12-23 |
| Status | Research proposal. Only Microsoft-documented settings. No numbers. |

## Method and conventions

This document defines a proposed **Privacy-Hardened** profile: an opt-in
recipe built on Balanced that selects the existing privacy-relevant options
plus a proposed `feather-privacy-hardened` option. It is a proposal, not a
shipped profile. "All profiles" means a value proposed for every shipped
Feather11 recipe.

- **Hive** is `SOFTWARE` (HKLM), `SYSTEM` (HKLM) or `default user NTUSER.DAT`
  (HKCU in profiles created after deployment), matching `PolicyHive` in
  `PolicyCatalog.cs` and the privacy map.
- Every proposed value is `REG_DWORD` unless the table says otherwise. `Start`
  service values: `2` Automatic, `3` Manual, `4` Disabled.
- Only policies that Microsoft publishes on Microsoft Learn or in ADMX are
  proposed. A Settings-app toggle whose backing registry value Microsoft does
  not publish is mentioned as a user control, never proposed as an image
  value.
- `UNVERIFIED` means the claim was not confirmed against a Microsoft primary
  source in this pass. The closest documented fact is given instead.
- Each proposed value lists what still connects afterwards, a risk line for
  **Store / Xbox / sign-in / update / gaming**, a restore action and whether it
  belongs in the Privacy-Hardened profile or in all profiles.
- No setting here blocks Microsoft endpoints at the firewall, and none of them
  guarantees zero telemetry. Section 1 explains why.

## 1. Required Windows traffic versus optional telemetry

Windows traffic is not one stream. Three buckets matter:

### 1.1 The two buckets

| Bucket | Examples | Controlled by | Feather11 position |
| --- | --- | --- | --- |
| Servicing, security and identity traffic that Windows needs to stay patched, protected and activated | Windows Update metadata and payloads (`wuauserv`, `UsoSvc`, BITS/`DoSvc`); Defender platform, signatures and cloud protection (`WinDefend`, `WdNisSvc`); SmartScreen reputation lookups; certificate/root trust updates (`CryptSvc`); licensing/activation (`sppsvc`); time sync (`w32time`); network connectivity probes (NCSI); push notifications (`WpnService`, protected); Microsoft account/Entra sign-in when the user signs in | Windows services and the user's account choices | **Kept.** Feather11 does not block, remove or restrict these. The guard protects the services and the WindowsUpdate/Defender policy keys. |
| Store, app and game traffic the user can choose to avoid | Store app installs and updates; Xbox Live sign-in, Game Pass and game saves; Edge updates and browsing; OneDrive and Microsoft 365 apps | User apps and sign-in choices | **Reduced only where the user opts out.** Removing apps or not signing in reduces it; Feather11 does not claim it is gone while the apps are used. |
| Optional diagnostic and usage collection | Usage and performance events; inking/typing samples; app inventory; error reports and dumps; feedback prompts; advertising ID use; tailored experiences; activity history; search/web suggestions | Diagnostic-data policies, `DiagTrack`, WER, AppCompat, CloudContent, activity policies | **Reduced.** This is what the `privacy`, `ads`, `copilot`, `widgets`, `search`, `edge`, `oobe`, `feather-telemetry-off` and `feather-activity-history` options target. |

Windows always has some of the first bucket. Even an image at the lowest
diagnostic level contacts Microsoft to update, protect and license itself, and
contacts DNS and NTP. A privacy-hardened image reduces the third bucket; it
does not disconnect Windows.

### 1.2 Diagnostic data behavior by edition

`AllowTelemetry` (`SOFTWARE\Policies\Microsoft\Windows\DataCollection`) levels:
`0` Security (diagnostic data off), `1` Required, `2` Enhanced, `3` Optional.

| Edition | Is `0` honored? | Effective level | What is sent |
| --- | --- | --- | --- |
| Enterprise, Education, Server | Yes, documented | Security (`0`) | The minimum set Microsoft describes for the Security level: basic device and quality data needed to keep Windows secure and up to date. Optional events, samples and inventory are not sent. |
| Home, Pro | No, documented | Required (`1`) | Required diagnostic data: basic device info, quality data (updates, Defender), and the events Microsoft documents as needed to keep the device secure and up to date. `0` is treated as `1`. |
| IoT Enterprise / IoT Enterprise LTSC | `UNVERIFIED` | Likely Security (`0`), Enterprise-based | Same as Enterprise is expected, but not confirmed in this pass. |

Consequences:

- On a Pro- or Home-based Feather11 image, `AllowTelemetry=0` is not actually
  "off": Required diagnostic data still exists at the policy level.
- Disabling `DiagTrack` stops the main diagnostic collector from uploading,
  including Required-level data through that channel (the privacy map
  documents the restore command). Other components have their own channels:
  WER is separately disabled by `feather-telemetry-off`, and Defender,
  SmartScreen, update and activation traffic are not diagnostic data.
- `feather-telemetry-off` disables WER, AppCompat telemetry/inventory and the
  Steps Recorder user-action record (`DisableUAR=1`, documented as "Turn off
  Steps Recorder"), which are the documented optional collectors available on
  client editions.

### 1.3 What this document does not claim

- No single value, and no combination in this document, disables all Microsoft
  connections.
- Zero telemetry is not guaranteed. On Home/Pro, Required-level data exists by
  edition; on Enterprise/Education, Security-level data is the documented
  minimum, not zero.
- Blocking endpoints is out of scope (section 3.15). The documented controls
  reduce collection and upload; they do not turn Windows into an offline OS.

## 2. Baseline already applied in v0.3.0

These values are already written by the current options (upstream
`PolicyCatalog.ForOption` and `FeatherCatalog.PoliciesForOption`); the
Privacy-Hardened profile inherits them.

| Area | Existing option(s) | Final values already applied |
| --- | --- | --- |
| Diagnostic data | `feather-telemetry-off` | DataCollection: `AllowTelemetry=0`, `DoNotShowFeedbackNotifications=1`, `AllowDeviceNameInTelemetry=0`; WER `Disabled=1`; AppCompat `AITEnable=0`, `DisableInventory=1`, `DisableUAR=1`; `DiagTrack` `Start=4` |
| Advertising ID | `privacy` | AdvertisingInfo `DisabledByGroupPolicy=1`; HKCU AdvertisingInfo `Enabled=0` |
| Tailored experiences | `ads`, `privacy` | CloudContent `DisableTailoredExperiencesWithDiagnosticData=1`; HKCU Privacy `TailoredExperiencesWithDiagnosticDataEnabled=0` |
| Feedback prompts | `feather-telemetry-off` | `DoNotShowFeedbackNotifications=1` |
| Activity history, clipboard | `feather-activity-history` | System `EnableActivityFeed=0`, `PublishUserActivities=0`, `UploadUserActivities=0`, `AllowCrossDeviceClipboard=0`; HKCU Privacy `PublishUserActivities=0`, `UploadUserActivities=0` |
| Message cloud sync | `feather-background-apps` | Messaging `AllowMessageSync=0`; HKCU Messaging `CloudServiceSyncEnabled=0` |
| Speech, inking, typing | `privacy` | OnlineSpeechPrivacy `HasAccepted=0`; TIPC `Enabled=0`; InputPersonalization `RestrictImplicitInkCollection=1`, `RestrictImplicitTextCollection=1`; TrainedDataStore `HarvestContacts=0` |
| Cloud content, promotions | `ads` | CloudContent machine `DisableWindowsConsumerFeatures=1`, `DisableConsumerAccountStateContent=1`, `DisableCloudOptimizedContent=1`; user `DisableWindowsSpotlightFeatures=1`, `DisableThirdPartySuggestions=1`, `DisableTailoredExperiencesWithDiagnosticData=1`; 13 ContentDeliveryManager suggestion values `0`; `ShowSyncProviderNotifications=0`; `DisablePushToInstall=1`; Teams `DisableInstallation=1`; Mail `PreventRun=1` |
| Widgets | `widgets` | Dsh `AllowNewsAndInterests=0` |
| Copilot, Recall | `copilot` | WindowsCopilot `TurnOffWindowsCopilot=1` (machine and user); WindowsAI `DisableAIDataAnalysis=1` (machine and user); Explorer Advanced `ShowCopilotButton=0` |
| Search | `search` | Explorer `DisableSearchBoxSuggestions=1`; Windows Search `AllowCloudSearch=0`, `EnableDynamicContentInWSB=0`, `DisableWebSearch=1`, `ConnectedSearchUseWeb=0`, `ConnectedSearchUseWebOverMeteredConnection=0`, `AllowCortana=0` |
| Edge background | `edge`, `feather-background-apps` | Edge `HideFirstRunExperience=1`, `HubsSidebarEnabled=0`, `ShowRecommendationsEnabled=0`, `UserFeedbackAllowed=0`, `SpotlightExperiencesAndRecommendationsEnabled=0`, `StartupBoostEnabled=0`, `BackgroundModeEnabled=0` |
| OOBE | `oobe` | OOBE `DisablePrivacyExperience=1`; `ScoobeSystemSettingEnabled=0`; `TaskbarMn=0`; Windows Chat `ChatIcon=3` |
| Delivery Optimization | `feather-background-apps` | `DODownloadMode=0` (HTTP only, no peering) |
| Scheduled tasks | `feather-tasks`, `feather-lowram-tasks` | Nine CEIP, compatibility, error-reporting, autochk and feedback tasks disabled in place |

## 3. Proposed values

Every subsection states whether it adds a value or documents existing
coverage. Values marked **Privacy-Hardened** would be written by the proposed
`feather-privacy-hardened` option; values marked **All profiles** would join
an existing option in every recipe.

### 3.1 Diagnostic data

Already applied: `AllowTelemetry=0`, feedback off, device name off, WER off,
AppCompat telemetry/inventory/Steps Recorder off, `DiagTrack` disabled.

Proposed additions: two with no user-facing feature loss (all profiles) and
one Privacy-Hardened value with a documented reporting tradeoff.

| Setting | Hive / path / name / type = value | Documented effect | What still connects | Store / Xbox / sign-in / update / gaming | Restore | Where |
| --- | --- | --- | --- | --- | --- | --- |
| Limit diagnostic log collection | SOFTWARE `Policies\Microsoft\Windows\DataCollection` `LimitDiagnosticLogCollection` REG_DWORD = `1` | Documented `System/LimitDiagnosticLogCollection`: limits the diagnostic logs collected when a problem is detected. Windows 11 / Server 2022+. | Windows Update, Defender, SmartScreen, WNS, Store, activation. Only extra troubleshooting logs are not collected. | None. Support cases have fewer logs. | Delete the value (not configured). | All profiles (`feather-telemetry-off`) |
| Limit dump collection | SOFTWARE `Policies\Microsoft\Windows\DataCollection` `LimitDumpCollection` REG_DWORD = `1` | Documented `System/LimitDumpCollection`: limits the dumps collected for diagnostic purposes. Windows 11 / Server 2022+. | Same as above. Kernel and app crashes are not uploaded (WER is already disabled); local manual dump collection is unaffected. | None. Crash investigation by Microsoft has less data. | Delete the value (not configured). | All profiles (`feather-telemetry-off`) |
| Disable OneSettings downloads | SOFTWARE `Policies\Microsoft\Windows\DataCollection` `DisableOneSettingsDownloads` REG_DWORD = `1` | Documented "Disable OneSettings Downloads": Windows does not download OneSettings configuration from the OneSettings service. | Update, Defender, SmartScreen, WNS, Store and activation keep their own channels. No OneSettings configuration refresh. | Update: still works, but feature-rollout configuration may be delayed. Store/Xbox/sign-in/gaming: none documented. Windows Update for Business reports and Autopatch alerts lose data (Microsoft documents not enabling this when those are needed). | Delete the value (not configured). | Privacy-Hardened |

Context: `AllowTelemetry=0` is already written by all profiles, but on
Home/Pro it is equivalent to Required (section 1.2). No value in this table
changes that edition behavior, and none is claimed to.

### 3.2 Advertising ID

Already covered by `privacy`: `DisabledByGroupPolicy=1` (machine) and
`Enabled=0` (user). No new value is proposed.

What still connects: Store apps can still show contextual or promoted
content; the Store is still an ad-bearing surface. Microsoft-account ad
personalization (account.microsoft.com) lives outside the image. Risk: none
for Store purchases, Xbox, sign-in, update or gaming.

### 3.3 Tailored experiences

Already covered by `ads` and `privacy` (`DisableTailoredExperiencesWithDiagnosticData=1`
machine policy, `TailoredExperiencesWithDiagnosticDataEnabled=0` user).
No new value is proposed. Diagnostic data is not used to tailor tips, ads or
recommendations; suggestions that remain are not diagnostic-data-driven.

### 3.4 Feedback prompts

Already covered by `DoNotShowFeedbackNotifications=1`. The per-user SIUF
alternative (`Software\Microsoft\Siuf\Rules`, `PeriodInNanoSeconds=0`,
`NumberOfSIUFInPeriod=0`) is documented but redundant; the privacy map already
rejects it, and this review agrees. Feedback Hub still works when opened
manually. Risk: none.

### 3.5 Activity history

Already covered by `feather-activity-history` (activity feed, publish, upload,
cross-device clipboard; user-level publish/upload). No new value is proposed.
Timeline is gone in Windows 11; Task View and the local clipboard history keep
working. Cross-device resume and clipboard sync are lost. Risk: none for
Store, Xbox, sign-in, update or gaming.

### 3.6 Location permissions

Location is deliberately unchanged today (privacy map). The Privacy-Hardened
profile proposes to turn it off, because it is a privacy choice rather than a
performance one. All rows are Privacy-Hardened.

| Setting | Hive / path / name / type = value | Documented effect | What still connects | Store / Xbox / sign-in / update / gaming | Restore | Where |
| --- | --- | --- | --- | --- | --- | --- |
| Turn off location | SOFTWARE `Policies\Microsoft\Windows\LocationAndSensors` `DisableLocation` REG_DWORD = `1` | Documented "Turn off location": disables the location service and sensor for all users and apps. | IP-address-based approximate location is still visible to any online service. Network, update, Defender and WNS traffic are unchanged. | Store/Xbox/update: none. Sign-in: none. Gaming: games that use geolocation lose it. Find My Device, Maps, Weather, browser geolocation and automatic time zone stop working (time zone can be set manually). | Delete the value or set `0`. | Privacy-Hardened |
| Turn off location scripting | SOFTWARE `Policies\Microsoft\Windows\LocationAndSensors` `DisableLocationScripting` REG_DWORD = `1` | Documented "Turn off location scripting": scripts (for example PowerShell) cannot retrieve location. | As above. | None. | Delete the value or set `0`. | Privacy-Hardened |
| Turn off the Windows Location Provider | SOFTWARE `Policies\Microsoft\Windows\LocationAndSensors` `DisableWindowsLocationProvider` REG_DWORD = `1` | Documented "Turn off Windows Location Provider": stops the Wi-Fi/cellular-based location provider. Redundant with `DisableLocation`, included as defense in depth. | As above. | None. | Delete the value or set `0`. | Privacy-Hardened |

The `lfsvc` service is kept: it is trigger-start (no idle process) and becomes
inert with location off. Per-app consent in Settings remains the documented
control when location is on.

### 3.7 Speech, inking and typing personalization

Already applied by `privacy` (user hive): online speech consent `0`, typing
insights off, implicit ink/text collection restricted, contact harvesting off.
Proposed machine policies catch newly created profiles too:

| Setting | Hive / path / name / type = value | Documented effect | What still connects | Store / Xbox / sign-in / update / gaming | Restore | Where |
| --- | --- | --- | --- | --- | --- | --- |
| Allow users to enable online speech recognition services | SOFTWARE `Policies\Microsoft\InputPersonalization` `AllowInputPersonalization` REG_DWORD = `0` | Documented Privacy/AllowInputPersonalization: online speech recognition services are disabled and users cannot enable them. | Local speech recognition, Narrator and offline language components keep working. No audio is sent for speech recognition. | Store/Xbox/sign-in/update/gaming: none. Voice typing and other features that rely on online speech recognition become unavailable, which is an accessibility tradeoff (Narrator is unaffected). | Delete the value (default: user choice). | Privacy-Hardened |
| Automatic update of speech data | SOFTWARE `Policies\Microsoft\Speech` `AllowSpeechModelUpdate` REG_DWORD = `0` | Documented Speech/AllowSpeechModelUpdate (default `1`): the device stops checking for and downloading speech recognition/synthesis model updates over BITS. | Speech still works with the models on the image; BITS is still available for updates. | None. Recognition accuracy does not improve with new models. | Delete the value (default `1`). | Privacy-Hardened |

Handwriting recognition itself is local and is not disabled. Ink and typing
data are not collected for personalization; the existing user values already
cover the current profile.

### 3.8 App permissions

App Privacy machine policies apply to Windows (packaged) apps, not to Win32
desktop apps. Every row below: SOFTWARE hive,
`Policies\Microsoft\Windows\AppPrivacy`, REG_DWORD, value `2` (Force deny;
`0` = user in control, `1` = force allow). All rows are Privacy-Hardened.

| Capability (value name) | Documented effect | What still connects | Risk | Restore | Where |
| --- | --- | --- | --- | --- | --- |
| `LetAppsAccessLocation` | Windows apps cannot access location. | Matches section 3.6; IP-based location still visible to services. | Store apps using location (Maps, Weather) degrade. Xbox/sign-in/update/gaming: none. | Delete or set `0`. | Privacy-Hardened |
| `LetAppsAccessContacts` | Windows apps cannot read contacts. | Mail/People/Phone Link must get data another way (web or Win32 apps unaffected). | Mail, People, Phone Link lose contact access. Xbox app profile features may degrade. | Delete or set `0`. | Privacy-Hardened |
| `LetAppsAccessCalendar` | Windows apps cannot read the calendar. | Calendar content stays in the account; Win32 apps unaffected. | Calendar and Mail apps lose calendar data. | Delete or set `0`. | Privacy-Hardened |
| `LetAppsAccessEmail` | Windows apps cannot read email. | Mail can still be read in a browser or Win32 client. | The Mail app stops working with accounts. | Delete or set `0`. | Privacy-Hardened |
| `LetAppsAccessMessaging` | Windows apps cannot read or send messages. | Phone Link messaging and the Messaging app degrade. | Messaging/Phone Link. | Delete or set `0`. | Privacy-Hardened |
| `LetAppsAccessPhone` | Windows apps cannot make phone calls. | VoIP apps that are Win32 are unaffected. | Phone Link calls. | Delete or set `0`. | Privacy-Hardened |
| `LetAppsAccessCallHistory` | Windows apps cannot read call history. | Phone Link call history. | Phone Link. | Delete or set `0`. | Privacy-Hardened |
| `LetAppsAccessAccountInfo` | Windows apps cannot read account information. | Windows sign-in itself uses system components, not this policy. | Some Store apps show a generic profile or fail account features; the Xbox app may show less account data while Xbox Live sign-in uses the system broker. | Delete or set `0`. | Privacy-Hardened |
| `LetAppsGetDiagnosticInfo` | Windows apps cannot read diagnostic information about other apps (including user name). | Task Manager and Event Viewer (Win32) keep working. | Store diagnostic apps lose data. | Delete or set `0`. | Privacy-Hardened |

Deliberately **not** forced to deny: camera and microphone (calls, meetings and
accessibility), `LetAppsSyncWithDevices` (pairing and Phone Link),
`LetAppsAccessRadios`, and `LetAppsRunInBackground` outside the existing
Low-RAM `feather-deny-background-apps`. Those stay user-controlled in the
Privacy-Hardened profile.

### 3.9 Cloud content and account sync

Machine CloudContent values from `ads` are already applied. Proposed:

| Setting | Hive / path / name / type = value | Documented effect | What still connects | Store / Xbox / sign-in / update / gaming | Restore | Where |
| --- | --- | --- | --- | --- | --- | --- |
| Do not show Windows tips | SOFTWARE `Policies\Microsoft\Windows\CloudContent` `DisableSoftLanding` REG_DWORD = `1` | Documented CloudContent policy that turns off Windows tips (Soft Landing content) in the shell and Settings. | Suggestions that are not Soft Landing content may still appear, but the `ads` values already suppress most consumer content. | None. | Delete the value. | Privacy-Hardened |

Sync family, all under SOFTWARE `Policies\Microsoft\Windows\SettingSync`,
REG_DWORD. Microsoft documents each as an ADMX-backed "Sync your settings"
policy; the numbers are the ADMX-enabled state and are marked `UNVERIFIED`
until an offline image confirms them.

| Policy (value name) | Value | Documented effect | What still connects | Risk | Restore | Where |
| --- | --- | --- | --- | --- | --- | --- |
| `DisableSettingSync` | `2` (`UNVERIFIED` mapping) | Documented "Do not sync": the "sync your settings" switch is off and no group is synced. | Microsoft account sign-in, Store licensing, Xbox Live and OneDrive file sync are separate mechanisms and keep working. | Sign-in preferences, passwords, theme, Start layout and language settings no longer roam between PCs. Windows Backup "Remember my preferences" is off; a broken PC does not restore them. Store/Xbox/update/gaming: none. | Delete the value. | Privacy-Hardened |
| `DisableSettingSyncUserOverride` | `1` (`UNVERIFIED` mapping) | Prevents the user from turning sync back on (the "Allow users to turn syncing on" checkbox unchecked). | As above. | As above; the user must delete the policy to re-enable. | Delete the value. | Privacy-Hardened |

OneDrive file sync is not changed by this option; the existing `onedrive`
policy (`DisableFileSyncNGSC=1`) is the separate documented switch, and the
shipped recipes keep OneDrive files capability in place per the contract.
Edge browser sync is covered in section 3.13.

### 3.10 Start recommendations

| Setting | Hive / path / name / type = value | Documented effect | What still connects | Store / Xbox / sign-in / update / gaming | Restore | Where |
| --- | --- | --- | --- | --- | --- | --- |
| Remove Recommended section from Start Menu | SOFTWARE `Policies\Microsoft\Windows\Explorer` `HideRecommendedSection` REG_DWORD = `1` | Documented Start CSP / ADMX "Remove Recommended section from Start Menu". Microsoft documents edition limits for this policy (for example Windows 11 SE and Enterprise multi-session); consumer-edition behavior is `UNVERIFIED`. | Start still opens, pinned apps and All apps still work, Search still works. Store still installs apps. | None. Recent files/recommended items are no longer surfaced in Start. | Delete the value (default `0`). | Privacy-Hardened |
| Do not show Windows tips | CloudContent `DisableSoftLanding=1` | See 3.9. | As above. | None. | Delete the value. | Privacy-Hardened |

The Settings toggle "Show recommendations for tips, shortcuts, new apps and
more" is the documented user control. Its backing registry value is not a
published policy and is not proposed here.

### 3.11 Widgets, Copilot and Recall

Already covered by the `widgets`, `copilot` and `oobe` options (section 2):
widgets news/interests off, Copilot policy off for machine and user, Recall
snapshot analysis off (`DisableAIDataAnalysis=1`), Copilot button hidden,
taskbar Chat/Widgets entries trimmed.

What still connects:

- Copilot as a web page (copilot.microsoft.com, Bing, Microsoft 365 Copilot)
  is ordinary browser traffic if the user opens it. The policy removes the
  integrated surface, not the web service.
- Widgets content is off via policy; the Widgets web service is not contacted
  for the feed while the policy applies.
- Recall requires Copilot+ hardware; on other hardware the feature is absent.
  The policy prevents snapshot analysis where it exists. No new value is
  proposed: the existing set is the documented coverage.

Risk: none for Store, Xbox, sign-in, update or gaming. Users who want
Widgets/Copilot can undo the policy in Settings (where the edition exposes it)
or delete the values.

### 3.12 Delivery Optimization

Already applied: `DODownloadMode=0` (HTTP only, no peer-to-peer peering).
No new value is proposed. `99` (Simple) would also turn off Delivery
Optimization cloud services, but `0` already disables peering while keeping
Microsoft Connected Cache, so updates and Store downloads stay fast. Peering
is the privacy-relevant part; the DoSvc download path is required for updates
and is kept.

What still connects: `DoSvc` downloads Windows Update, Store and some app
content from Microsoft over HTTPS. No LAN peers are contacted.
Risk: more internet bandwidth on multi-PC networks; none for Store, Xbox,
sign-in, update or gaming.

### 3.13 Browser background behavior and Edge privacy

Background mode and startup boost are already off in all profiles
(`BackgroundModeEnabled=0`, `StartupBoostEnabled=0`), so Edge does not stay
resident after the last window closes and does not start at sign-in.

Proposed additions, all SOFTWARE `Policies\Microsoft\Edge`, REG_DWORD:

| Policy (value name) | Value | Documented effect | What still connects | Risk | Restore | Where |
| --- | --- | --- | --- | --- | --- | --- |
| `MetricsReportingEnabled` | `0` | Documented Edge policy: usage and crash data are not sent to Microsoft. | Edge still updates through the Edge Update service; SmartScreen still contacts Microsoft when enabled; Bing still works when used. | None. | Delete the value. | All profiles |
| `SendSiteInfoToImproveServices` | `0` | Documented Edge policy: information about websites visited is not sent to Microsoft to improve services. | Browsing works normally. | None. | Delete the value. | All profiles |
| `PersonalizationReportingEnabled` | `0` | Documented Edge policy: browsing history is not used to personalize ads, search and news. | Contextual ads and web content remain. | None. | Delete the value. | All profiles |
| `SyncDisabled` | `1` | Documented Edge policy: synchronization of favorites, passwords, history and settings through Microsoft sync services is disabled. | Edge sign-in and web Microsoft 365 apps can still work; the Windows account is unaffected. | Favorites/passwords no longer roam between machines; the user must manage them locally. Store/Xbox/sign-in/update/gaming: none. | Delete the value. | Privacy-Hardened |
| `SearchSuggestEnabled` | `0` | Documented Edge policy: search and site suggestions are not shown in the address bar. | Typed URLs and search still work; keystrokes are no longer sent for suggestions. | Slightly slower navigation. | Delete the value. | Privacy-Hardened |
| `BlockThirdPartyCookies` | `1` | Documented Edge policy: third-party cookies are blocked. | First-party site sessions work. | Some embedded logins, payments or videos may break; per-site exceptions can be added. | Delete the value. | Privacy-Hardened |

WebView2 apps are not affected by these Edge policies. Edge telemetry
reduction does not remove SmartScreen or Edge Update traffic.

### 3.14 Encrypted DNS

**No value is proposed for the shipped image.** Encrypted DNS is a per-network
choice and a wrong default breaks name resolution.

Documented facts:

- Windows 11 lets a user set DNS encryption per network adapter in Settings:
  *Encrypted only (DNS over HTTPS)*, *Encrypted preferred, unencrypted
  allowed* or *Unencrypted only*. It only works when the configured resolver is
  on the known DoH server list; Microsoft documents Cloudflare, Google and
  Quad9 as shipped entries.
- Group Policy "Configure DNS over HTTPS (DoH) name resolution" offers Allow
  DoH, Prohibit DoH and Require DoH. The policy lives under the DNS Client
  administrative template (`Software\Policies\Microsoft\Windows NT\DNSClient`).
  The numeric registry mapping is `UNVERIFIED` in this pass, so no value is
  written.
- *Require DoH* breaks resolution when the resolver does not support DoH.
  Microsoft explicitly advises against it for domain-joined computers, where
  Active Directory depends on DNS.

Why it stays user-controlled: the choice depends on the resolver the user
trusts, the network (captive portals, VPN, enterprise DNS) and whether the
resolver supports DoH. DoH also does not hide the destination IP or TLS SNI
from the network, and it moves DNS query visibility to the DoH provider.
Edge has a separate documented secure-DNS policy; it is also left at the
default.

If a user enables DoH, the firewall (kept on) must allow TCP 443 to the
resolver. Nothing here changes DNS caching (`Dnscache` stays).

### 3.15 Outbound firewall

**No outbound block rule is proposed, and the Windows Firewall stays on in
every profile.**

- Windows Firewall (controlled by `mpssvc` and `BFE`, both protected) allows
  outbound connections by default. Blocking all outbound traffic breaks
  Windows Update, Defender updates and cloud protection, SmartScreen,
  activation, push notifications, Store downloads, time sync and NCSI.
- Endpoint blocklists are brittle: Microsoft rotates hostnames and CDNs, the
  lists are not documented contracts, and blocking one host rarely stops
  telemetry while it does break a feature. A blocklist cannot honestly be
  described as "zero telemetry".
- If a user wants egress control on their own network, the minimum allowlist
  is: DHCP, DNS (53, or 443 for DoH), NTP (123), HTTPS (443) to Windows Update,
  Defender, SmartScreen, WNS, Store/activation and the DoH resolver, plus the
  user's VPN and apps. That is a network administration task, not an image
  setting, and it is out of scope for Feather11.
- Third-party firewalls and VPNs are out of scope.

The firewall services and policy keys are protected by the guard; Privacy-
Hardened does not touch them.

## 4. Security features kept enabled (all profiles)

Privacy hardening must not become security weakening. These stay on by
default in every profile, including Privacy-Hardened:

| Feature | Where it lives | Feather11 stance | Why |
| --- | --- | --- | --- |
| Microsoft Defender Antivirus, including cloud-delivered protection | `WinDefend`, `WdFilter`, `WdNisSvc`, `SecurityHealthService`, `Sense`; Defender policy keys | Enabled. Services protected; policy keys forbidden. | Malware protection is not optional telemetry. Defender's own telemetry is separate from Windows diagnostic data. |
| Windows Firewall | `mpssvc`, `BFE` | Enabled. No inbound or outbound policy change. | Network protection; section 3.15. |
| SmartScreen | Explorer/Settings policy (`EnableSmartScreen=1`) and Edge SmartScreen | Enabled. SmartScreen reputation lookups still contact Microsoft; that is the documented tradeoff for the protection. | Blocks known malicious sites and files. |
| Security updates | `wuauserv`, `UsoSvc`, `WaaSMedicSvc`, BITS, `TrustedInstaller`, `msiserver`, `sppsvc` | Enabled. No Windows Update restriction policy. | An unpatched machine is a security hazard. |
| Secure Boot and TPM | Firmware + Windows 11 requirements; `hardware-bypass` writes `Setup\LabConfig` | Kept. `hardware-bypass` is not selected in Privacy-Hardened and is not a privacy setting. | Boot integrity and device identity. |
| VBS / HVCI (memory integrity) | `SYSTEM` DeviceGuard keys | Kept at the Windows default for the hardware. Feather11 writes nothing under DeviceGuard and does not disable hypervisor-enforced code integrity. | Kernel protection against malicious drivers. |
| BitLocker / device encryption | BitLocker keys; `device-encryption` option | Kept. The `device-encryption` option is forbidden in shipped recipes. | Disk confidentiality if the device is lost. |

No privacy value in this document is worth weakening any of these. Where a
privacy choice and a security feature overlap (SmartScreen, Defender cloud
protection, update diagnostics), the security feature wins.

## 5. Where the values live: profile summary

Proposed shape, not implemented:

| Profile / option | Values | Notes |
| --- | --- | --- |
| All profiles (join `feather-telemetry-off`) | `LimitDiagnosticLogCollection=1`, `LimitDumpCollection=1` | No user-facing loss; documented Windows 11 policies. |
| All profiles (join `edge`) | `MetricsReportingEnabled=0`, `SendSiteInfoToImproveServices=0`, `PersonalizationReportingEnabled=0` | Edge-only telemetry/ad personalization; no functional loss. |
| New `feather-privacy-hardened` option, selected by a new `feather11-privacy-hardened.json` recipe based on Balanced | `DisableOneSettingsDownloads=1`; location (`DisableLocation=1`, `DisableLocationScripting=1`, `DisableWindowsLocationProvider=1`); `AllowInputPersonalization=0`; `AllowSpeechModelUpdate=0`; AppPrivacy denies (section 3.8); SettingSync (`DisableSettingSync=2`, `DisableSettingSyncUserOverride=1`); CloudContent `DisableSoftLanding=1`; Explorer `HideRecommendedSection=1`; Edge `SyncDisabled=1`, `SearchSuggestEnabled=0`, `BlockThirdPartyCookies=1` | Functional tradeoffs; opt-in only. The profile also selects the existing privacy-heavy options (`privacy`, `ads`, `copilot`, `widgets`, `search`, `edge`, `oobe`, `feather-telemetry-off`, `feather-activity-history`, `feather-background-apps`). |
| Unchanged in every profile | `AllowTelemetry=0`, `DiagTrack` disabled, advertising ID off, tailored experiences off, feedback off, activity history/clipboard sync off, DO peering off, Edge background/startup off, widgets/Copilot/Recall off, web search off, OOBE privacy screen off | Section 2. |

Guard check: every proposed path is outside
`FeatherCatalog.ProtectedRegistryFragments` (no Defender, WindowsUpdate,
Winlogon, licensing, CBS or Installer key), and no proposed service is in
`ProtectedServices`. All proposals are reversible by deleting one value.

## 6. Privacy audit

### 6.1 Disabled or reduced

- Diagnostic collection: `DiagTrack` disabled; `AllowTelemetry=0`; diagnostic
  logs and dumps limited; OneSettings downloads off (Privacy-Hardened).
- Error reporting, feedback prompts, AppCompat application telemetry,
  inventory collector and Steps Recorder.
- Advertising ID and tailored experiences.
- Activity history publication/upload, cross-device clipboard and message
  cloud sync.
- Location (Privacy-Hardened), online speech recognition, speech-model
  downloads, typing insights, implicit ink/text collection.
- App access to location, contacts, calendar, email, messaging, phone, call
  history, account info and app diagnostics (Privacy-Hardened).
- Setting synchronization (Privacy-Hardened).
- Start Recommended section and Windows tips (Privacy-Hardened).
- Widgets feed, integrated Copilot, Recall snapshot analysis.
- Delivery Optimization peering; Edge background mode and startup boost;
  Edge usage/site/personalization reporting (all profiles); Edge sync,
  suggestions and third-party cookies (Privacy-Hardened).
- Web search suggestions in Start and Search (existing `search`).

### 6.2 Remains active, and why

| Remains | Why |
| --- | --- |
| Windows Update traffic | Security patches. Required diagnostic data is Microsoft's documented minimum for update troubleshooting; DiagTrack being off does not block updates. |
| Defender updates and cloud protection | Malware protection. |
| SmartScreen reputation lookups | Phishing/malware protection. |
| Activation/licensing (`sppsvc`) | Windows must stay activated and legal. |
| Push notifications (`WpnService`, WNS) | Protected shell infrastructure; apps depend on it. |
| Store, Xbox, Edge Update and Microsoft account/Entra sign-in | Only when the user uses them. Removing apps or not signing in is the user's choice. |
| DNS, NTP, DHCP and NCSI connectivity checks | Network function. NCSI probes are not diagnostic uploads, but they do contact Microsoft; disabling them breaks network-status detection and is not proposed. |
| OneSettings (unless Privacy-Hardened) | Configuration channel used by Windows components. |
| Required-level diagnostic data on Home/Pro | Edition behavior (section 1.2); a policy value cannot change it. |
| IP-address-based approximate location | Any online service can infer it; turning location off does not hide the IP. |
| Edge/WebView2 | Kept for application compatibility by contract. |

### 6.3 Honest residual statement

After Privacy-Hardened, the image still contacts Microsoft for updates,
Defender, SmartScreen, activation, push notifications, time, DNS/NCSI, Store
and Xbox when used, and for account sign-in when used. Optional diagnostic,
advertising, activity and personalization collection is reduced or off, with
the documented edition limits. **This is not a zero-telemetry configuration and
must not be described as one.**

## 7. Open questions

1. Confirm the exact ADMX data values for `SettingSync` and the DNS Client DoH
   policy on a real image before any value is shipped.
2. Decide whether `DisableOneSettingsDownloads` is worth the reporting loss,
   given that it does not affect update/Defender traffic.
3. Decide whether setting sync is an acceptable loss in Privacy-Hardened, or
   whether it should be a separate option.
4. Confirm `HideRecommendedSection` behavior on Home/Pro (Microsoft documents
   edition limits).
5. Confirm `AllowTelemetry=0` behavior on IoT Enterprise / LTSC.
6. Re-check `AllowInputPersonalization` against Voice Access and other
   accessibility features before shipping; accessibility may argue for keeping
   it user-controlled.

## Sources

- Configure Windows diagnostic data in your organization:
  https://learn.microsoft.com/en-us/windows/privacy/configure-windows-diagnostic-data-in-your-organization
- Windows diagnostic data: required and optional data:
  https://learn.microsoft.com/en-us/windows/privacy/windows-diagnostic-data
- Manage connections from Windows OS components to Microsoft services:
  https://learn.microsoft.com/en-us/windows/privacy/manage-connections-from-windows-operating-system-components-to-microsoft-services
- Privacy Policy CSP (AllowInputPersonalization, app permissions, activity
  history, clipboard): https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-privacy
- ADMX_AppCompat Policy CSP (AITEnable, DisableInventory, DisableUAR):
  https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-admx-appcompat
- ADMX_SettingSync Policy CSP:
  https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-admx-settingsync
- Windows settings backup and restore policy settings:
  https://learn.microsoft.com/en-us/windows/configuration/windows-backup/policy-settings
- Speech Policy CSP (AllowSpeechModelUpdate):
  https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-speech
- Start Policy CSP and Start policy settings (HideRecommendedSection):
  https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-start
- Microsoft Edge policies (MetricsReportingEnabled, SendSiteInfoToImproveServices,
  PersonalizationReportingEnabled, SyncDisabled, SearchSuggestEnabled,
  BlockThirdPartyCookies, BackgroundModeEnabled, StartupBoostEnabled):
  https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies
- Delivery Optimization reference (DODownloadMode):
  https://learn.microsoft.com/en-us/windows/deployment/update/waas-delivery-optimization-reference
- Secure DNS Client over HTTPS (DoH) on Windows Server:
  https://learn.microsoft.com/en-us/windows-server/networking/dns/doh-client-support
- Windows Error Reporting and diagnostics enablement guidance:
  https://learn.microsoft.com/en-us/troubleshoot/windows-client/system-management-components/windows-error-reporting-diagnostics-enablement-guidance
- Guidance on configuring system services (Windows IoT Enterprise):
  https://learn.microsoft.com/en-us/windows/iot/iot-enterprise/optimize/services
- CreateServiceW (`SERVICE_DISABLED` = 4):
  https://learn.microsoft.com/en-us/windows/win32/api/winsvc/nf-winsvc-createservicew
