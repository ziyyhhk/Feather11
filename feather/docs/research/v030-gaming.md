# Gaming compatibility research (v0.3.0)

> **Research snapshot.** Static analysis only. This document does not change
> any recipe, script or C# catalog. The runtime truth is
> `src/Tiny11Builder.Core` and `feather/recipes`; where this document and the
> code disagree, the code wins.

| Field | Value |
| --- | --- |
| Project | Feather11 (Windows 11 image builder, fork of Tiny11 Builder) |
| Branch | `feather11-v0.3.0-optimization` |
| Owner role | Gaming Compatibility Engineer (subagent 5 of 10) |
| Profiles covered | `Balanced`, `Low-RAM`, `Ultra Low-RAM` (Feather profile names, not Windows power plans) |
| Contract | [`feather-options.md`](../../config/feather-options.md) |
| Runtime sources | `src/Tiny11Builder.Core/CleanupCatalog.cs`, `FeatherCatalog.cs`, `PolicyCatalog.cs`; `feather/recipes/*.json` |
| Supporting research | [`service-task-risk-matrix.md`](service-task-risk-matrix.md), [`recipe-compatibility-review.md`](recipe-compatibility-review.md), [`OPTIMIZATIONS.md`](../OPTIMIZATIONS.md) |
| Date | 2026-12-23 |
| Status | Static review complete. No build, no game launch, no GPU or FPS measurement. |

## 1. Scope and method

This document maps the Windows gaming dependency stack to what Feather11
v0.3.0 actually does to it, separates what must never be removed from what can
be trimmed, records known debloat breakages with their evidence quality, and
proposes a Gaming Kit for two profiles: **Balanced Gaming** and
**Low-RAM Gaming**.

Evidence tags used below:

- `[FEATHER]` - verified in this repository in this pass: the C# catalogs, the
  recipe JSON files or the option contract.
- `[MS]` - Microsoft documentation.
- `[VENDOR]` - game store or anti-cheat vendor documentation.
- `[COMMUNITY]` - forum, Reddit or issue-tracker report. Always marked
  `UNVERIFIED`; no such claim is treated as fact.
- `UNVERIFIED` - not confirmed against a primary source in this pass.

No number is claimed for FPS, frame time, GPU load, RAM or CPU. Effects are
qualitative directions only. Live web search was unavailable during this pass,
so only documentation pages fetched directly are linked; other references are
cited by title and are marked as not re-fetched. Feathered recipes are read
from the JSON files, not from a built image.

## 2. The Windows gaming dependency stack

### 2.1 DirectX, DX12, DXGI and the legacy DirectX runtime

Games use Direct3D 9/10/11/12, DXGI and the D3D shader compiler; older titles
also install the June 2010 DirectX redistributable (D3DX, XInput 1.3,
XAudio 2.7), which is app-supplied rather than a Windows component [MS].

- **v0.3.0 action:** no option targets DirectX in any recipe. `remove-wow64`
  would delete the 32-bit half of the stack and is forbidden in shipped
  profiles [FEATHER]. `media` and `legacy-capabilities` never touch DirectX.
- **Never remove:** `d3d12`, `d3d11`, `d3d10*`, `d3d9`, `dxgi`,
  `d3dcompiler_*`, `xinput1_4`, `xaudio2_9`, and any DirectX runtime payload
  already present.
- **Safe to trim:** nothing. DirectX is a shared system dependency, not bloat.
- **Evidence:** [DX].

### 2.2 WDDM, GPU drivers and the driver store

WDDM is the display driver model (`dxgkrnl`, `dxgmms2`, vendor kernel- and
user-mode drivers). Games cannot render without working GPU drivers, and the
driver store is where Windows keeps every installed driver package.

- **v0.3.0 action:** no option targets display drivers or the driver store.
  `oem` removes the Intel Management and Security Status app and Dolby
  promotional apps, not drivers [FEATHER]. `remove-print-drivers` covers only
  printer/scanner payloads and is forbidden in shipped profiles anyway.
- **Never remove:** display class drivers, driver-store packages, `dxgkrnl`,
  `dxgmms2`.
- **Safe to trim:** OEM tray/promotional apps (already in `oem`), with the
  Dolby caveat in 2.12.
- **Evidence:** [FEATHER] `CleanupCatalog.cs` (`oem` targets are appx names).

### 2.3 Visual C++ runtimes and VCLibs

Desktop VC++ redistributables are usually installed per game or launcher. The
UWP framework packages `Microsoft.VCLibs.140.00` and
`Microsoft.VCLibs.140.00.UWPDesktop` are shared dependencies of Store apps,
including the Xbox app.

- **v0.3.0 action:** no option removes VCLibs. App removal keeps shared
  frameworks by design (the `media` description states that codecs and shared
  frameworks remain) [FEATHER].
- **Never remove:** VCLibs framework packages and the system VC++ runtime.
- **Safe to trim:** none.

### 2.4 .NET Framework, .NET 3.5 and modern .NET

.NET Framework 4.8 is an OS component used by launchers and tools. .NET 3.5
(`NetFx3`) is an optional feature needed by some older games and launchers.
Modern .NET (6/8/9) ships with apps, not with Windows.

- **v0.3.0 action:** `remove-desktop-netfx` is forbidden [FEATHER].
  `EnableNetFx3` is `false` in every recipe. Balanced keeps the `sources\sxs`
  payload (`OmitNetFx3SetupPayload: false`); Low-RAM and Ultra omit it
  (`true`) [FEATHER].
- **Never remove:** .NET Framework 4.8.
- **Safe to trim:** none for gaming. The .NET 3.5 setup payload should be kept
  on gaming media (see the Gaming Kit), or the Windows Update enable path must
  be documented and tested.

### 2.5 UWP/MSIX, Store and app deployment

Store games and launchers depend on `AppXSvc`, `ClipSVC`, `StateRepository`,
the Microsoft Store, App Installer and Gaming Services.

- **v0.3.0 action:** the guard protects `AppXSvc`, `ClipSVC` and
  `StateRepository` [FEATHER]. No recipe removes the Store. `xbox` removes
  seven Xbox packages in Low-RAM and Ultra. `feather-deny-background-apps`
  (Low-RAM and Ultra) force-denies background execution to packaged apps
  [FEATHER].
- **Never remove:** Store, `AppXSvc`, `ClipSVC`, `StateRepository`, licensing
  services, Gaming Services on a gaming image.
- **Safe to trim:** promotional apps. Xbox front-ends only if the user never
  uses Store or Game Pass games. Force-denying background apps is **not**
  safe for gaming (see 4.5).

### 2.6 Gaming Services and the Xbox app

Gaming Services is the install/update/launch broker for Microsoft Store games; the Xbox app
is the front end for Game Pass and the Store library [MS, VENDOR - not re-fetched].

- **v0.3.0 action:** `Microsoft.GamingServices` is not in any removal list.
  The Xbox app (`Microsoft.GamingApp`) is removed only by `xbox` in Low-RAM
  and Ultra [FEATHER].
- **Never remove:** Gaming Services on any image that will run Store or Game
  Pass titles.
- **Safe to trim:** the Xbox app only for users who never use Store games,
  Game Pass or Xbox accessory configuration. The Gaming Kit keeps it.

### 2.7 Xbox identity and Xbox Live services

`XblAuthManager` handles Xbox sign-in, `XblGameSave` syncs cloud saves,
`XboxNetApiSvc` provides Xbox multiplayer/party networking, `XboxGipSvc`
manages Xbox accessories, and `Microsoft.XboxIdentityProvider` provides the
sign-in UI. Microsoft's Xbox services documentation describes profile,
presence, multiplayer, achievements and cloud saves as part of the service
[XBL].

- **v0.3.0 action:** Balanced keeps everything. Low-RAM and Ultra's `xbox`
  option disables `XblAuthManager`, `XblGameSave` and `XboxNetApiSvc`, removes
  the identity provider app and turns Game DVR off. `XboxGipSvc` is **kept**
  since the v0.3 fix [FEATHER].
- **Never remove:** the three services above and the identity provider on an
  Xbox-enabled or Game Pass gaming image.
- **Safe to trim:** Game Bar/overlay apps, the speech-to-text overlay and the
  console companion only.

### 2.8 Game Mode

Game Mode prioritizes the foreground game and reduces background interference;
it is a Windows setting under Settings > Gaming > Game Mode, on by default
[MS - not re-fetched].

- **v0.3.0 action:** no option writes Game Mode settings. The `xbox` option
  writes only Game DVR values (`AllowGameDVR`, `AppCaptureEnabled`,
  `GameDVR_Enabled`) [FEATHER]. Exact Game Mode registry names are
  `UNVERIFIED`.
- **Never do:** write `AutoGameModeEnabled=0`, `GameModeEnabled=0` or any
  equivalent policy.
- **Safe to trim:** Game Bar UI, tips and capture, not Game Mode.
- **Open question:** whether Game Mode still applies when the Game Bar package
  is removed is `UNVERIFIED`. The Gaming Kit avoids the question by keeping the
  Xbox apps.

### 2.9 Game Bar, Game DVR and overlays

Game Bar (`Microsoft.XboxGamingOverlay`), the game overlay
(`Microsoft.XboxGameOverlay`), the Broadcast DVR user service (`bcastdvr`) and
the capture folder provide recording, screenshots, party overlay and widgets
[Xbox Support - not re-fetched].

- **v0.3.0 action:** Balanced keeps them. Low-RAM and Ultra remove the overlay
  apps and set `AllowGameDVR=0`, `AppCaptureEnabled=0`, `GameDVR_Enabled=0`
  through `xbox` [FEATHER].
- **Never remove:** nothing here is required by a game. Keep it if the user
  records, streams or uses the party overlay.
- **Safe to trim:** background recording and tips are clearly optional. Any
  FPS effect is `[COMMUNITY] UNVERIFIED`; no claim is made.

### 2.10 Shader caches

D3D and vendor shader caches (`%LOCALAPPDATA%\D3DSCache` and vendor
equivalents) avoid recompilation stutter; an empty cache is not an error, it
just recompiles.

- **v0.3.0 action:** nothing deletes them. `RemoveRedundantData` works on the
  mounted image (offline caches, logs, dumps, queued WER reports), where no
  user profile exists; `cleanup` is the component store [FEATHER].
- **Never remove:** not a required component, but there is no reason to trim
  it - deleting a cache only costs recompilation.
- **Safe to trim:** manual cache clear as a troubleshooting step only.

### 2.11 DirectStorage

DirectStorage streams game assets from NVMe storage on Windows 11 with a
DirectX 12 GPU [MS - DirectStorage documentation, not re-fetched].

- **v0.3.0 action:** untouched by every recipe.
- **Never remove:** the DirectStorage system libraries.
- **Safe to trim:** none. Exact file names are `UNVERIFIED` here.

### 2.12 Audio

Audio depends on `Audiosrv` and `AudioEndpointBuilder`, Media Foundation and
codecs, XAudio2, and spatial audio (Windows Sonic, Dolby Atmos, DTS). Games
also commonly use the bundled media players for cutscenes.

- **v0.3.0 action:** audio services are protected [FEATHER]. `oem` removes the
  Dolby Access app (Atmos profile configuration UI) in all three recipes, but
  removes no driver and no audio service. The bundled media players are kept in
  all shipped recipes because `media` is not selected [FEATHER].
- **Never remove:** audio services, Media Foundation/codecs, spatial-audio
  components.
- **Safe to trim:** bundled players if unused. Removing Dolby Access is a real
  gaming tradeoff (no Atmos setup UI), so it is optional in the Gaming Kit.

### 2.13 Input, HID and controllers

Controllers depend on the HID class stack, XInput, DirectInput, `PlugPlay`,
`TabletInputService` (touch/pen) and `XboxGipSvc` for Xbox accessory
management.

- **v0.3.0 action:** `TabletInputService` is protected; `XboxGipSvc` is kept
  even when `xbox` is selected; `xbox` removes the Xbox overlay and identity
  apps [FEATHER].
- **Never remove:** the HID stack, XInput, `PlugPlay`.
- **Safe to trim:** console/overlay apps. Keep `XboxGipSvc` unless there is
  evidence that no controller or accessory is used.

### 2.14 Bluetooth

Bluetooth controllers and headsets need `bthserv`, the Bluetooth port drivers
and the per-user Bluetooth services.

- **v0.3.0 action:** no recipe touches Bluetooth [FEATHER]. None of the
  disabled services in any recipe is a Bluetooth service.
- **Never remove:** `bthserv` and the Bluetooth drivers on a machine with
  Bluetooth peripherals.
- **Safe to trim:** none shipped. Disabling Bluetooth is only valid on hardware
  without Bluetooth, and Feather11 does not do it.

### 2.15 Networking

Multiplayer, Store downloads and anti-cheat updates depend on the protected
network services, the firewall (`mpssvc`, `BFE`), TCP/IP and the Wi-Fi/Ethernet
drivers.

- **v0.3.0 action:** `Dhcp`, `Dnscache`, `NlaSvc`, `netprofm`, `Wcmsvc`, `Nsi`,
  `BFE` and `mpssvc` are protected [FEATHER]. `feather-background-apps` sets
  Delivery Optimization to HTTP-only (no peering), turns off Edge background
  mode and message sync. `feather-legacy-services` disables `RemoteRegistry`
  and `WMPNetworkSvc` (LAN media sharing), which do not affect multiplayer
  [FEATHER].
- **Never remove:** firewall and core networking services, the network drivers.
- **Safe to trim:** Delivery Optimization peering, activity history, message
  sync - already shipped this way.

### 2.16 Secure Boot, TPM and virtualization-based security

Secure Boot and TPM 2.0 are Windows 11 requirements and are required by some
kernel anti-cheats [VENDOR]. VBS/HVCI (memory integrity) is a security
feature that some community reports blame for game performance loss
`[COMMUNITY] UNVERIFIED`.

- **v0.3.0 action:** shipped recipes do not set `hardware-bypass` (forbidden
  [FEATHER]); no option disables Secure Boot, TPM, VBS or HVCI, and
  `device-encryption` is forbidden too.
- **Never do:** bypass Secure Boot/TPM on a gaming image, or disable
  VBS/HVCI just to chase FPS - it is a security regression and tampering can
  be flagged.
- **Safe to trim:** none in this area.

### 2.17 Anti-cheat kernel drivers and service dependencies

Kernel anti-cheat such as Easy Anti-Cheat, BattlEye, Riot Vanguard, FACEIT AC,
Ricochet and PunkBuster install signed kernel drivers and SYSTEM services.
They commonly rely on normal driver loading (test signing off), RPC/COM,
EventLog, WMI, and the Windows Filtering Platform (`BFE`) for network
inspection; some require Secure Boot/TPM [VENDOR - not re-fetched].

- **v0.3.0 action:** no recipe disables `BFE`, `mpssvc`, `RpcSs`, `DcomLaunch`,
  `EventLog`, `Winmgmt` or `PlugPlay`; all are protected [FEATHER]. Ultra
  additionally disables `PcaSvc`, `DPS` and `TrkWks`; no documented
  anti-cheat dependency is known, but the effect is `UNVERIFIED`, so Ultra is
  not a gaming profile.
- **Never remove:** boot integrity, kernel driver loading, `BFE`/WFP, RPC,
  EventLog, WMI, `AppXSvc`/`ClipSVC` for launchers, Secure Boot/TPM.
- **Safe to trim:** telemetry, CEIP, Game DVR, promotional apps - none is a
  known anti-cheat dependency.
- **Note:** anti-cheats update independently. Blocking Windows Update is a
  risk, not a fix.

### 2.18 Windows Update, Store updates and servicing

Anti-cheat and game updaters are vendor-run, Store games update through the
Store and Gaming Services, and GPU drivers can arrive through Windows Update.

- **v0.3.0 action:** the update stack is protected; `cleanup` runs
  `/StartComponentCleanup` without `/ResetBase` in Regular mode [FEATHER].
- **Never remove:** the Windows Update stack.
- **Safe to trim:** telemetry; component cleanup only costs update rollback.

### 2.19 Power, scheduling and graphics settings

The Power service is protected, no power plan is changed, and hardware-
accelerated GPU scheduling, VRR and Game Mode settings are untouched.

- **v0.3.0 action:** untouched by every recipe [FEATHER].
- **Never remove/change:** power service; do not add power-plan or scheduling
  tweaks without measurement.

## 3. Current recipe posture for gaming

| Dependency | Balanced | Low-RAM | Ultra Low-RAM |
| --- | --- | --- | --- |
| DirectX / DXGI / D3D12 | untouched | untouched | untouched |
| GPU drivers / WDDM / driver store | untouched | untouched | untouched |
| VC++ / VCLibs | untouched | untouched | untouched |
| .NET Framework 4.8 | kept | kept | kept |
| .NET 3.5 setup payload | available | omitted | omitted |
| Store / `AppXSvc` / `ClipSVC` / Gaming Services | kept | kept | kept |
| Xbox app / Game Bar / Xbox identity package | kept | removed (`xbox`) | removed (`xbox`) |
| `XblAuthManager`, `XblGameSave`, `XboxNetApiSvc` | default | disabled (`xbox`) | disabled (`xbox`) |
| `XboxGipSvc` | default | default | default |
| Game DVR capture | default | off (`xbox`) | off (`xbox`) |
| Game Mode | untouched | untouched | untouched |
| Audio / input / HID / Bluetooth / networking | kept (protected) | kept (protected) | kept (protected) |
| Secure Boot / TPM / VBS | untouched | untouched | untouched |
| Anti-cheat-compatible core services | kept | kept | kept, plus `PcaSvc`, `DPS`, `TrkWks` off (Ultra) |
| `WSearch` / `SysMain` | default | disabled | disabled |
| Background app execution | user in control | force-denied | force-denied |
| Bundled media players | kept | kept | kept |
| Internet Explorer feature | kept | removed (`legacy`) | removed (`legacy`) |
| Dolby Access UI (`oem`) | removed | removed | removed |

Reading the table: **Balanced is today's safest gaming profile.** The
gaming-relevant changes are all in Low-RAM and Ultra (`xbox`,
`feather-deny-background-apps`, `feather-lowram-services`, `legacy`), and none
of them is required to save RAM while a game is running. Whether they actually
break a given title is `UNVERIFIED` without a GPU-backed test (section 6).

## 4. Evidence notes on common debloat breakages

| # | Claim | Evidence | Assessment |
| --- | --- | --- | --- |
| 4.1 | Removing Xbox identity/services breaks Store and Xbox-enabled games | [XBL] documents sign-in, profile, multiplayer and cloud saves as Xbox services; [FEATHER] shows exactly what `xbox` removes and disables | High confidence for Xbox-enabled titles. The exact list of affected games is `UNVERIFIED`. |
| 4.2 | Removing Gaming Services breaks Game Pass and Store games | [VENDOR]/[MS] Store documentation (not re-fetched) | High. Feather11 does not remove it. |
| 4.3 | Removing Game Bar/Game DVR does not break games but loses capture/overlay | No game dependency found; [MS] Game Bar is an optional feature | Medium-high for "does not break"; FPS effect is `[COMMUNITY] UNVERIFIED`. |
| 4.4 | Disabling `XboxGipSvc` affects controllers | [FEATHER] service matrix open question | `UNVERIFIED`. No longer done by `xbox`. |
| 4.5 | Force-denying background apps can stall Store/Xbox downloads and updates, and Microsoft warns Search may misbehave | [FEATHER] option description quotes Microsoft's warning; [COMMUNITY] reports `UNVERIFIED` | Medium-high risk for gaming. Avoid in Gaming Kit. |
| 4.6 | Disabling `WSearch` degrades Start, Settings and launcher search | [FEATHER] contract documents the degradation | Medium. No game break is known; the UX cost is real. |
| 4.7 | Disabling `SysMain` can slow app/game loads, especially on HDD | [MS] SysMain purpose (not re-fetched) | Medium on HDD, `UNVERIFIED` on SSD. |
| 4.8 | Removing .NET 3.5 breaks older launchers/games | [MS] NetFx3 is an optional feature; [COMMUNITY] `UNVERIFIED` | Medium-high. Keep the payload on gaming media. |
| 4.9 | Removing Media Foundation/codecs breaks cutscenes/audio (N editions) | [MS] Media Feature Pack (not re-fetched) | High. Feather11 does not remove them. |
| 4.10 | Removing the IE feature can break old launchers that embed browser controls | [COMMUNITY] `UNVERIFIED` | Medium. `legacy` is selected in Low-RAM/Ultra. |
| 4.11 | Disabling audio services breaks sound and games that require an audio device | [FEATHER] protected list; basic Windows behavior | High. Never done. |
| 4.12 | Disabling the firewall/`BFE` breaks multiplayer and WFP-based anti-cheat | [MS] firewall docs; [VENDOR] anti-cheat (not re-fetched) | High. Never done. |
| 4.13 | Bypassing Secure Boot/TPM can make Vanguard/FACEIT refuse to run | [VENDOR] support pages (not re-fetched) | Medium-high; exact wording `UNVERIFIED`. |
| 4.14 | Blocking Windows Update can leave game/anti-cheat installers broken | [VENDOR] general guidance (not re-fetched) | Medium; specifics `UNVERIFIED`. |
| 4.15 | Community "gaming debloat" scripts that disable Xbox services break Game Pass | [COMMUNITY] `UNVERIFIED` | Plausible given 4.1. |
| 4.16 | Ultra trims (`PcaSvc`, `DPS`, `TrkWks`) affect game troubleshooting or anti-cheat diagnostics | None found | `UNVERIFIED`. Do not use Ultra as the gaming baseline. |

## 5. Proposed Gaming Kit

### 5.1 Principles

1. Keep the Xbox/Gaming stack intact: do **not** select `xbox`; keep Gaming
   Services, the Xbox app, Xbox identity and Game Mode.
2. Keep graphics, runtime and driver dependencies: DirectX, VC++, .NET 4.8,
   .NET 3.5 availability, WDDM and the driver store.
3. Do **not** force-deny background apps.
4. Keep audio, input/HID, Bluetooth, networking, firewall, Secure Boot, TPM and
   VBS.
5. Touch only clearly optional recording or promotional surfaces, and only
   when the user chooses it.
6. Claim no FPS gain. A Gaming Kit is about not breaking things, not about
   unmeasured speedups.

### 5.2 Balanced Gaming - proposed option set

The Balanced recipe already keeps Xbox, so this is Balanced with a
gaming-specific exclusion (`oem` is Dolby-UI-relevant) and explicit guardrails:

```text
copilot-app, outlook, teams, news-weather, office-promos, clipchamp,
solitaire, phone, feedback, devhome, social, maps, quickassist,
ads, privacy, copilot, widgets, search, edge, oobe, cleanup, recall-feature,
feather-telemetry-off, feather-background-apps, feather-activity-history,
feather-shell-responsiveness, feather-tasks
```

Not selected: `xbox`, `media`, `oem` (optional - keep it if Atmos is not
used), `legacy`, `xps`, `workfolders`, `onedrive`,
`feather-deny-background-apps`, `feather-legacy-services`,
`feather-lowram-*`, `feather-ultra-services`, and every forbidden payload
option in `feather-options.md`.

`OmitNetFx3SetupPayload` stays `false` so .NET 3.5 can be enabled from the
media.

### 5.3 Low-RAM Gaming - proposed option set

```text
[everything in Balanced Gaming]
xps, workfolders,
feather-legacy-services, feather-lowram-tasks
```

Not selected: `xbox`, `feather-deny-background-apps`,
`feather-lowram-services`, `feather-ultra-services`, `legacy`, `onedrive`.
`OmitNetFx3SetupPayload` stays `false`.

Notes:

- `feather-lowram-services` (`WSearch` + `SysMain`) is an **explicit opt-in**
  for Low-RAM Gaming, not a default. It saves RAM in a measurable sense only
  when the indexer or prefetcher is active, and it costs search quality and
  possibly load time. Splitting the option would require a code change and is
  not proposed as an edit here.
- `legacy` (IE removal) is an opt-in for old-launcher users only.
- Low-RAM Gaming therefore saves less RAM than Low-RAM. That is the intended
  tradeoff and no number is claimed.
- `feather-legacy-services` is safe on unmanaged PCs. `dmwappushservice`
  should be kept on MDM-enrolled devices.

### 5.4 Policy writes

| Registry value | Gaming Kit | Rationale |
| --- | --- | --- |
| `Policies\Microsoft\Windows\GameDVR\AllowGameDVR` | not written by default; optional `0` | Capture is optional; no game requires it. |
| `HKCU\...\CurrentVersion\GameDVR\AppCaptureEnabled` | not written by default; optional `0` | Same. |
| `HKCU\System\GameConfigStore\GameDVR_Enabled` | not written by default; optional `0` | Same. |
| `Policies\Microsoft\Windows\AppPrivacy\LetAppsRunInBackground` | not written | Force-deny can stall Store/Xbox apps; Microsoft warns about Search. |
| `HKCU\...\BackgroundAccessApplications\GlobalUserDisabled` | not written | Same. |
| Game Mode / Game Bar keys | not written | Game Mode must stay default-on. |
| `Policies\Microsoft\Windows\DataCollection\AllowTelemetry` | `0` (`feather-telemetry-off`) | No known game dependency. |
| `Policies\Microsoft\Windows\DeliveryOptimization\DODownloadMode` | `0` (`feather-background-apps`) | HTTP-only downloads, no peering; games still download. |
| Edge `StartupBoostEnabled` / `BackgroundModeEnabled` | `0` | No game dependency; WebView2 stays installed. |
| Activity history / cross-device clipboard | off | No known game dependency. |
| `StartupDelayInMSec` / `MenuShowDelay` | shell only | No game effect. |
| Telemetry/CEIP/WER scheduled tasks | disabled (`feather-tasks`) | No game dependency; crash reports are not uploaded. |

Never written by the Gaming Kit: any Game Bar/Game Mode policy, any Xbox
service start values, `hardware-bypass`, `device-encryption`, background-app
denial, `WSearch`/`SysMain` (Low-RAM Gaming default), `PcaSvc`/`DPS`/`TrkWks`.

### 5.5 Optional "quiet recording" sub-option

For users who never capture, a small optional policy sets only
`AllowGameDVR=0`, `AppCaptureEnabled=0` and `GameDVR_Enabled=0` while keeping
the Xbox apps and services. This is exactly the Game DVR half of the current
`xbox` option, with no app removal and no service changes. It removes a
feature; it does not claim an FPS gain.

### 5.6 Suggested validation (not implemented here)

- Gaming Kit recipes must reject `xbox`, `feather-deny-background-apps`,
  `feather-ultra-services` and (by default) `feather-lowram-services`.
- Assert that no Gaming Kit recipe writes `XblAuthManager`, `XblGameSave`,
  `XboxNetApiSvc` or `XboxGipSvc` start values.
- Assert no Game Bar/Game Mode policy, and that the quiet-recording sub-option
  writes only the three documented values.
- Assert `OmitNetFx3SetupPayload: false`.

## 6. Test plan and open questions

All of these need **GPU-backed physical hardware**; none was run in this pass:

1. Clean install of Balanced Gaming and Low-RAM Gaming, then launch DX11,
   DX12, Vulkan and one 32-bit title.
2. Sign in to an Xbox-enabled Store title and confirm cloud save.
3. Install and launch a Game Pass title.
4. Test a controller over USB and Bluetooth, plus Xbox Accessories.
5. Test one title per anti-cheat family: Easy Anti-Cheat, BattlEye, Vanguard
   (with Secure Boot/TPM) and FACEIT.
6. Test speakers, headset and spatial audio; HDR/VRR where available; a
   DirectStorage title if available.
7. Measure idle RAM only with `feather-memreport` and a stated method. No FPS
   benchmark is planned or claimed by this document.

| Question | Why it matters | Status |
| --- | --- | --- |
| Does Game Bar package removal affect Game Mode? | Low-RAM/Ultra gaming | `UNVERIFIED` |
| Does background-app denial break Store game downloads/updates? | Low-RAM/Ultra gaming | `UNVERIFIED` |
| Does `WSearch` off affect launcher library search? | Low-RAM gaming | `UNVERIFIED` |
| Does IE feature removal break old launchers? | Low-RAM/Ultra gaming | `UNVERIFIED` |
| Does .NET 3.5 from Windows Update work for older games? | Low-RAM media omits the payload | `UNVERIFIED` |
| Do anti-cheats run with a VM/vTPM? | VM test feasibility | `UNVERIFIED`; likely no, test on hardware |
| Do Ultra trims affect anti-cheat? | Ultra as a gaming profile | `UNVERIFIED`; do not use Ultra |

## 7. No FPS or GPU claim

**No FPS or GPU test was performed for this document, and none is claimed.**
This environment has no GPU-backed test hardware, no game was launched, and no
frame rate, frame time or GPU utilization was measured. Any performance claim
about the Gaming Kit must come from a later benchmark run on GPU-backed
hardware with a stated method (hardware, driver, game version, settings and
number of runs). Keeping components removes breakage risk; disabling a feature
removes the feature, not a measured cost.

## 8. Sources

Repository (read in this pass):

- [`feather-options.md`](../../config/feather-options.md),
  [`guard-policy.json`](../../config/guard-policy.json),
  [`feather-policies.json`](../../config/feather-policies.json)
- [`feather11-balanced.json`](../../recipes/feather11-balanced.json),
  [`feather11-low-ram.json`](../../recipes/feather11-low-ram.json),
  [`feather11-ultra-lowram.json`](../../recipes/feather11-ultra-lowram.json)
- `src/Tiny11Builder.Core/CleanupCatalog.cs`, `FeatherCatalog.cs`,
  `PolicyCatalog.cs`
- [`OPTIMIZATIONS.md`](../OPTIMIZATIONS.md),
  [`service-task-risk-matrix.md`](service-task-risk-matrix.md),
  [`recipe-compatibility-review.md`](recipe-compatibility-review.md)

Microsoft documentation fetched directly in this pass:

- [DX] *DirectX graphics and gaming* -
  <https://learn.microsoft.com/en-us/windows/win32/directx>
- [GDK] *Game Development Kit (GDK) documentation* -
  <https://learn.microsoft.com/en-us/gaming/gdk/>
- [XBL] *Overview - Microsoft Game Development Kit* (Xbox services) -
  <https://learn.microsoft.com/en-us/gaming/gdk/docs/services/fundamentals/live-xbl-overview>
- [PCE2E] *PC E2E guide overview* -
  <https://learn.microsoft.com/en-us/gaming/gdk/docs/gdk-dev/pc-dev/tutorials/pc-e2e-guide/e2e-overview>

Cited by title only (not re-fetched in this pass, so the URL and exact wording
are `UNVERIFIED`): Microsoft Learn pages on Game Mode, Game Bar/captures,
DirectStorage, Media Foundation and the Media Feature Pack, Windows Firewall,
and the Xbox app/Gaming Services; vendor support pages from Epic Games (Easy
Anti-Cheat), BattlEye, Riot Games (Vanguard) and FACEIT. Community reports are
`UNVERIFIED` and are not linked because live web search was unavailable.
