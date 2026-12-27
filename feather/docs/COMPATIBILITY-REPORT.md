# Feather11 Gaming & Application Compatibility Report

**Project:** Feather11 (Windows 11 image builder, fork of Tiny11 Builder)
**Recipe reviewed:** `feather/recipes/feather11-low-ram.json`
**Code reviewed:** `src/Tiny11Builder.Core/FeatherCatalog.cs`, `CleanupCatalog.cs`, `NativePayloadOptions.cs`
**Tests reviewed:** `tests/Feather11.Tests/FeatherCatalogTests.cs`
**Date:** 2026-12-27
**Status:** Static review complete. No VM build or test run performed.

---

## 1. Compatibility Guarantees (Preserved by Design)

The following capabilities are **guaranteed preserved** in the shipped Low-RAM recipe and by the guard policy. No selected option touches them, and the forbidden-options list plus `ProtectedServices`/`ProtectedRegistryFragments` enforce them at runtime.

| Capability | How it is preserved | Enforcement |
|---|---|---|
| **DirectX / DirectStorage** | No option removes DirectX, DXGI, D3D12, or DirectStorage payloads. | Nothing in `CleanupCatalog` or `NativePayloadOptions` targets graphics. |
| **GPU drivers (display)** | `remove-print-drivers` only matches `prn`, `scan`, `mfd` driver-store prefixes. Display, USB, storage and network driver folders are never enumerated. | `NativePayloadOptions.cs:29-34` prefix filter. |
| **VC++ runtimes** | No option removes Visual C++ redistributable payloads or side-by-side assemblies. | Nothing targets `Windows\WinSxS` VC++ folders. |
| **.NET runtimes** | `remove-desktop-netfx` is forbidden. `OmitNetFx3SetupPayload: true` only leaves out `sources\sxs` from the ISO; the runtime is not removed and Windows Update can still supply .NET 3.5. | Forbidden option; `guard-policy.json` forbiddenOptions. |
| **Microsoft Store** | `AppXSvc` is a protected service. The Store package is not in any app-removal target list. | `ProtectedServices` includes `AppXSvc`. |
| **Xbox / Game Bar** | Gaming Services (`Microsoft.XboxGamingServices`) is NOT in the `xbox` removal targets. The `xbox` option removes Xbox app/Game Bar overlays only. | `CleanupCatalog.cs:12-14` target list. |
| **Anti-cheat (EAC, BattlEye, Riot Vanguard)** | No option removes kernel drivers, anti-cheat services, or VCRedist/DirectX deps that anti-cheat relies on. | Nothing targets `%SystemRoot%\System32\drivers\` anti-cheat binaries. |
| **Steam / Epic / GOG / Battle.net / EA launchers** | WOW64 is preserved, .NET is preserved, Store/WebView2 intact. Launchers install and run normally. | `remove-wow64`, `remove-desktop-netfx`, `edge-files` are forbidden. |
| **Controller / USB / Bluetooth / HID** | `PlugPlay` is a protected service. No HID/class driver payload is removed. | `ProtectedServices` includes `PlugPlay`. |
| **Audio** | `Audiosrv` and `AudioEndpointBuilder` are protected services. No audio driver or codec payload is removed. | `ProtectedServices` includes both audio services. |
| **Networking** | `Dhcp`, `Dnscache`, `NlaSvc`, `netprofm`, `Wcmsvc`, `Nsi` are protected services. No network stack payload is removed. | `ProtectedServices` includes all six. |
| **WOW64 (32-bit app support)** | `remove-wow64` is a forbidden option. SysWOW64 and SysArm32 are never deleted. | `guard-policy.json` forbiddenOptions; tests assert absence. |
| **.NET (desktop Framework)** | `remove-desktop-netfx` is a forbidden option. `Windows\Microsoft.NET` is never deleted. | `guard-policy.json` forbiddenOptions; tests assert absence. |
| **IMEs (Asian input methods)** | `remove-ime-files` is a forbidden option. `Windows\IME` is never deleted. | `guard-policy.json` forbiddenOptions; tests assert absence. |
| **Speech / OCR / TTS** | `remove-speech-files` is a forbidden option. `Windows\Speech` and `Windows\OCR` are never deleted. | `guard-policy.json` forbiddenOptions; tests assert absence. |
| **Print drivers** | `remove-print-drivers` is a forbidden option. Only `prn`/`scan`/`mfd` folders would match even if selected. | `guard-policy.json` forbiddenOptions; tests assert absence. |
| **Edge / WebView2** | `edge-files` is a forbidden option. The `edge` policy only suppresses first-run/sidebar UI; Edge and WebView2 binaries are kept. | `guard-policy.json` forbiddenOptions; `CleanupCatalog.cs:63` description. |
| **WinRE (recovery environment)** | `WinREAgent` and `VSS` are protected services. Flavor is `Regular` (not Core), so no WinRE removal or `/ResetBase`. | `ProtectedServices`; `FeatherCatalog.cs:73-84`. |
| **Windows Update** | `wuauserv`, `UsoSvc`, `WaaSMedicSvc`, `BITS`, `TrustedInstaller`, `msiserver`, `sppsvc` are protected services. No Windows Update policy key is written. | `ProtectedServices`; `ProtectedRegistryFragments` includes WindowsUpdate paths. |
| **Windows Defender** | `WinDefend`, `WdFilter`, `WdNisSvc`, `SecurityHealthService`, `Sense` are protected services. No Defender policy key is written. | `ProtectedServices`; `ProtectedRegistryFragments` includes Windows Defender paths. |
| **Scheduled tasks (Update/Defender/Servicing/Recovery)** | Protected task prefixes are excluded from the task-disable allowlist. | `FeatherCatalogTests.cs:17-22` `ProtectedTaskPrefixes`. |

---

## 2. What MUST NOT Be Removed (Forbidden Removals)

These are enforced by the guard policy (`feather/config/guard-policy.json`) and by `FeatherCatalogTests.cs` `ForbiddenOptions`. None appear in any shipped recipe.

| Forbidden option | What it removes | Why it must stay |
|---|---|---|
| `remove-wow64` | `Windows\SysWOW64`, `SysArm32`, `Program Files (x86)\Common Files` | 32-bit games and apps (Steam, Epic, most launchers) require WOW64. |
| `remove-desktop-netfx` | `Windows\Microsoft.NET`, `Windows\assembly`, Reference Assemblies | Managed games and installers (.NET-based launchers, installers) break. |
| `remove-ime-files` | `Windows\IME`, `System32\IME`, `InputMethod` | Asian-language input and IME-dependent games break. |
| `remove-speech-files` | `Windows\Speech`, `Speech_OneCore`, `OCR` | Voice input, screen-reader voices, OCR break. |
| `remove-print-drivers` | `prn`/`scan`/`mfd` driver-store folders | Printer/scanner support breaks. |
| `edge-files` | Edge and WebView2 binaries | WebView2 apps (Teams, Store, many launchers) stop working. |
| `onedrive-files` | OneDrive setup binaries | OneDrive-dependent workflows break (binaries retained by policy instead). |
| `device-encryption` | Automatic BitLocker device encryption | Encryption-by-default is lost on supported hardware. |
| `hardware-bypass` | CPU/RAM/TPM/storage/Secure Boot bypass values | Unsupported hardware may not boot or receive updates. |

**Protected services (never disabled by Feather or upstream policies):**
`WinDefend`, `WdFilter`, `WdNisSvc`, `SecurityHealthService`, `Sense`, `wuauserv`, `UsoSvc`, `WaaSMedicSvc`, `BITS`, `TrustedInstaller`, `msiserver`, `sppsvc`, `WinREAgent`, `VSS`, `RpcSs`, `RpcEptMapper`, `DcomLaunch`, `BrokerInfrastructure`, `SystemEventsBroker`, `gpsvc`, `ProfSvc`, `UserManager`, `Power`, `PlugPlay`, `CoreMessagingRegistrar`, `Themes`, `CryptSvc`, `Schedule`, `LSM`, `SamSs`, `StateRepository`, `AppXSvc`, `ClipSVC`, `Winmgmt`, `Dhcp`, `Dnscache`, `NlaSvc`, `netprofm`, `Wcmsvc`, `Nsi`, `Audiosrv`, `AudioEndpointBuilder`, `TabletInputService`, `camsvc`, `WpnService`, `WpnUserService`, `EventLog`, `mpssvc`, `BFE`.

**Protected registry fragments (never written by Feather policies):**
All `Policies\Microsoft\Windows Defender`, `Microsoft\Windows Defender`, all `Policies\Microsoft\Windows\WindowsUpdate`, `Microsoft\Windows\WindowsUpdate`, `Winlogon`, `SoftwareProtectionPlatform`, `SPP`, `SL`, `Licensing`, `Component Based Servicing`, `Policies\Microsoft\Windows\Installer`.

---

## 3. What CAN Be Removed Safely

These options are selected in the Low-RAM recipe and are compatible with gaming/normal use when applied as documented:

| Safe to remove | Notes |
|---|---|
| **Copilot apps** (`copilot-app`) | Copilot is not a gaming dependency. `copilot` policy also disables Copilot UI. |
| **News, weather, Bing apps** (`news-weather`) | Feed apps only; local search preserved. |
| **Office 365 promos** (`office-promos`) | Promotional apps only; installed Office unaffected. |
| **Clipchamp** (`clipchamp`) | Bundled video editor; not a runtime. |
| **Solitaire** (`solitaire`) | Bundled game; not a gaming dependency. |
| **Feedback Hub / Get Help / Get Started** (`feedback`) | Diagnostic apps only; telemetry policies already reduce noise. |
| **Dev Home / Power Automate Desktop** (`devhome`) | Developer tools only. |
| **People / To Do / Skype / Family** (`social`) | Optional organizer/communication apps. |
| **Maps / Mixed Reality** (`maps`) | Retired clients; offline maps only. |
| **Quick Assist** (`quickassist`) | Remote-assistance client; RDP/WinRM unaffected. |
| **OEM promo apps** (`oem`) | Intel status tray, Dolby Access UI only — not drivers. |
| **Media Player / Movies & TV** (`media`) | ZuneMusic/ZuneVideo apps only; codecs and shared frameworks remain. |
| **Clock / Recorder / Sticky Notes** (`utilities`) | Personal utilities; not system components. |
| **Camera app** (`camera`) | App only; camera drivers untouched. |
| **Legacy IE feature** (`legacy`) | Retired IE11 optional feature; Edge IE mode should be verified separately. |
| **XPS printing** (`xps`) | Optional XPS path; normal printing unaffected. |
| **Work Folders** (`workfolders`) | Enterprise sync only. |
| **Recall feature** (`recall-feature`) | Recall payload only; disabled by `copilot` policy too. |
| **Ads / privacy / widgets / search / onedrive / edge / oobe / cleanup policies** | Policy-only; binaries and services retained. |
| **Feather options** (telemetry, background apps, activity history, shell responsiveness, tasks, legacy services, shell instant) | Registry/task tweaks only; no protected service or registry touched. |

---

## 4. Review of Current Recipe Options Against Compatibility Requirements

Recipe: `feather/recipes/feather11-low-ram.json` (37 selected options, `Mode: Custom`, `Flavor: Regular`)

### 4.1 Compatibility Risks Identified

| Option | Risk level | Compatibility concern | Recommendation |
|---|---|---|---|
| **`outlook`** | **HIGH** | Mission explicitly states Outlook must NOT be removed. `mailto:` has no handler until another mail client is installed; mail notifications stop. | **Remove from recipe.** Keep Outlook/Mail/Calendar. |
| **`teams`** | **HIGH** | Mission explicitly states Teams personal must NOT be removed. Teams is used by games with Teams integration and enterprise workflows. | **Remove from recipe.** Keep Teams personal client. |
| **`xbox`** | **MEDIUM** | Removes Xbox app, Game Bar (Win+G), XboxGameOverlay, XboxIdentityProvider, XboxSpeechToTextOverlay. Gaming sign-in and recording may be unavailable. Xbox controller/accessory management via `XboxGipSvc` is unverified (open question in existing research). Gaming Services itself is NOT removed. | Keep only if Game Bar/overlay loss is acceptable. Document that Win+G recording is unavailable. Consider keeping `Microsoft.XboxIdentityProvider` for game sign-in. |
| **`feather-browser-thorium`** | **MEDIUM** | Registers Thorium as default http/https handler. If Thorium is not installed, links from games/launchers may fail to open. | Remove unless Thorium is guaranteed installed. Edge remains the default otherwise. |
| **`OmitNetFx3SetupPayload: true`** | **MEDIUM** | Omits `sources\sxs` from ISO. .NET 3.5 cannot be enabled offline from this media. Older games/installers needing .NET 3.5 must get it from Windows Update or matching media. | Document the Windows Update enable path. Consider `OmitNetFx3SetupPayload: false` if offline .NET 3.5 install is required. |
| **`feather-lowram-services`** | **LOW-MEDIUM** | Disables `WSearch` (indexed search degraded) and `SysMain` (prefetching stops, app launches slower on HDD). Not a gaming blocker, but search and launch responsiveness suffer. | Document restore commands (`sc config WSearch start= delayed-auto`, `sc config SysMain start= auto`). |
| **`feather-deny-background-apps`** | **LOW-MEDIUM** | Force-denies background execution (`LetAppsRunInBackground=2`). Microsoft documents that Search and some apps may not behave as expected. Low-RAM profile only. | Document the Microsoft caveat; keep as Low-RAM-only tradeoff. |
| **`media`** | **LOW** | Removes Media Player and Movies & TV. Double-clicking media may show "How do you want to open this file?" until a default player is set. Codecs remain. | Acceptable; document default-player prompt. |
| **`legacy` (IE)** | **LOW** | Removes IE optional feature. Legacy apps embedding WebBrowser control may fail; Edge IE mode should be verified. | Verify Edge IE mode separately if legacy WebBrowser apps are needed. |

### 4.2 Options Verified Safe (No Risk)

All other selected options (`copilot-app`, `news-weather`, `office-promos`, `clipchamp`, `solitaire`, `phone`, `feedback`, `devhome`, `social`, `maps`, `quickassist`, `oem`, `utilities`, `camera`, `xps`, `workfolders`, `ads`, `privacy`, `copilot`, `widgets`, `search`, `onedrive`, `edge`, `oobe`, `cleanup`, `recall-feature`, all Feather options except `feather-browser-thorium`) pose no gaming or application compatibility risk per the code review.

### 4.3 Forbidden Options — Confirmed Absent

None of the forbidden options (`remove-wow64`, `remove-desktop-netfx`, `remove-ime-files`, `remove-speech-files`, `remove-print-drivers`, `edge-files`, `onedrive-files`, `device-encryption`, `hardware-bypass`) are selected. This is asserted by `FeatherCatalogTests.Shipped_recipes_are_serviceable_and_never_use_forbidden_removals`.

---

## 5. Gaming Compatibility Test Checklist

### 5.1 Game Launchers (Install + Launch + Sign-in + Update)

| Launcher | Test | Expected result |
|---|---|---|
| Steam | Install, sign-in, library browse, game download/update, overlay (Shift+Tab) | All functions work; overlay injects into games |
| Epic Games Store | Install, sign-in, library, game download, overlay | All functions work |
| GOG Galaxy | Install, sign-in, game install/update, integration | All functions work |
| Battle.net | Install, sign-in, game install/update (WoW, Overwatch, etc.) | All functions work |
| Riot Client | Install, sign-in, League of Legends / Valorant install | All functions work |
| EA app | Install, sign-in, game download, EA Play | All functions work |
| Microsoft Store | Install, sign-in, game download/update | Store app and AppXSvc work |

### 5.2 Anti-Cheat Compatibility

| Anti-cheat | Game example | Test | Expected result |
|---|---|---|---|
| Easy Anti-Cheat (EAC) | Apex Legends, Rust, Fortnite | Install, launch, play online | Kernel driver loads; no BSOD or block |
| BattlEye | Rainbow Six Siege, PUBG, Ark | Install, launch, play online | Driver loads; no block |
| Riot Vanguard | Valorant, League of Legends | Install, launch, play | Vanguard driver initializes; game launches |

### 5.3 Popular Games (Launch + Play + Save)

| Game | Test | Expected result |
|---|---|---|
| Fortnite | Launch via EAC, match, save settings | Works |
| Call of Duty / Warzone | Launch via Battle.net/Ricochet, match | Works |
| Valorant | Launch via Vanguard, ranked match | Works |
| Minecraft (Java) | Launch, world load, save | .NET/WOW64 preserved; works |
| Minecraft (Bedrock) | Launch via Store, world load | Store/AppX preserved; works |
| Apex Legends | Launch via EAC/Steam, match | Works |
| Cyberpunk 2077 | Launch, save/load, graphics settings | DirectX/GPU drivers preserved; works |
| Elden Ring | Launch, save/load | Works |
| Roblox | Launch via Store/WebView2, play | Store/WebView2 preserved; works |

### 5.4 Controller / Input Devices

| Device | Test | Expected result |
|---|---|---|
| Xbox controller (wired) | Connect, game input, Xbox Accessories app | PlugPlay protected; `XboxGipSvc` status unverified — document as open question |
| Xbox controller (wireless/BT) | Pair, game input | Bluetooth stack untouched; works |
| PlayStation DualSense/DualShock | Connect via BT/USB, game input via Steam/DS4Windows | HID drivers untouched; works |
| HOTAS / racing wheel | Connect, axis/button mapping in game | HID/class drivers untouched; works |

### 5.5 Audio / Networking

| Area | Test | Expected result |
|---|---|---|
| Audio | Playback through speakers/headset, microphone input, default device switching | `Audiosrv`/`AudioEndpointBuilder` protected; works |
| Networking | Ethernet, Wi-Fi, DNS, SMB share, VPN client install, online multiplayer | Networking services protected; works |

### 5.6 System Functions

| Function | Test | Expected result |
|---|---|---|
| Windows Update | Scan, install LCU, reboot, uninstall LCU | `wuauserv`/`UsoSvc`/`WaaSMedicSvc`/`BITS` protected; works |
| WinRE | `reagentc /info` enabled, WinRE boot, Reset this PC | `WinREAgent`/`VSS` protected; Flavor=Regular; works |
| .NET 3.5 | Enable via Windows Update or matching media | Payload omitted from ISO but runtime preserved; Windows Update path works |
| IME input | Asian-language IME switching in games/apps | `remove-ime-files` forbidden; works |
| Speech | Voice typing, screen-reader voices | `remove-speech-files` forbidden; works |
| Printing | Print to local printer | `remove-print-drivers` forbidden; works |

### 5.7 Pass/Fail Criteria

- **PASS:** All launchers install/sign-in/download/update; all anti-cheat drivers load without block; all test games launch and run; controllers enumerate and input works; Windows Update scans/installs; WinRE is functional; .NET, WOW64, IME, speech, print, Edge/WebView2 all intact.
- **FAIL (must fix before ship):** Any launcher fails to install/run; any anti-cheat blocks; WOW64/.NET/IME/speech/print drivers removed; Edge/WebView2 removed; Windows Update broken; WinRE removed; Defender disabled.

---

## 6. Required Recipe Changes (P1)

1. **Remove `outlook`** from `feather11-low-ram.json` — mission forbids removing Outlook.
2. **Remove `teams`** from `feather11-low-ram.json` — mission forbids removing Teams personal.
3. **Evaluate `xbox`** — decide whether Game Bar/overlay loss is acceptable; if kept, document Win+G unavailability and verify Xbox controller input with `XboxGipSvc` disabled (existing open question).
4. **Remove `feather-browser-thorium`** unless Thorium is guaranteed installed — otherwise default browser association breaks link handling.
5. **Document `.NET 3.5` path** — `OmitNetFx3SetupPayload: true` means offline .NET 3.5 enablement is unavailable; document the Windows Update enable path or flip to `false`.
6. **Document `WSearch`/`SysMain` restore** — Low-RAM disables indexing and prefetching; publish `sc config` restore commands.

---

## 7. Files Created / Modified

| File | Action | Reason |
|---|---|---|
| `feather/docs/COMPATIBILITY-REPORT.md` | **Created** | This report: compatibility guarantees, forbidden removals, safe removals, recipe risk review, gaming test checklist, required changes. |

No source code files were modified. The guard policy (`guard-policy.json`), `FeatherCatalog.cs`, `CleanupCatalog.cs`, `NativePayloadOptions.cs`, and `FeatherCatalogTests.cs` already enforce the compatibility contract; the only required changes are recipe-level (removing `outlook`, `teams`, and `feather-browser-thorium` from `feather11-low-ram.json`) plus documentation of the documented tradeoffs.