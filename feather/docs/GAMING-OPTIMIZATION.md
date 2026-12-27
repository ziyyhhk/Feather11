# Feather11 gaming optimizations

This document describes the gaming-specific Feather11 options, the exact registry
values each one writes, what gaming software is deliberately preserved, and which
recipes select which options.

## Status

- **Not measured in CI.** GitHub Actions cannot run an interactive Windows 11 VM,
  so idle RAM, CPU, boot time, frame-time consistency and game compatibility are
  **NOT TESTED** by the build pipeline. Numbers require a real VM run per
  [`feather/docs/VM-TESTING.md`](../VM-TESTING.md).
- Every change below is optional, opt-in from a recipe, declarative and
  reversible. The source of truth is
  `src/Tiny11Builder.Core/FeatherCatalog.cs`; policies are applied to the offline
  image and verified as written values, not as guarantees of Windows behavior.

## Preserved by design (never removed or disabled by these recipes)

The following gaming dependencies are **kept intact**. None of the shipped
recipes, and none of the gaming options below, remove them:

- **Graphics:** DirectX 12 / DirectX 11 / DirectStorage, Direct3D, DXGI, WDDM
  display drivers (IHV drivers are never touched), Video scheduling and
  hardware-accelerated GPU scheduling (optionally enabled below).
- **Runtime libraries:** VC++ Redistributables (2015-2022 and older), .NET
  Framework and .NET Desktop Runtime, Visual Basic/VC runtimes shipped with
  Windows.
- **Xbox / Game Bar:** Xbox apps, Game Bar, Gaming Services and Xbox identity
  components remain installed. Game Bar capture/overlay defaults can be turned
  off by policy, but the application itself is preserved — several Windows
  features and Gaming Services dependents expect it to be present.
- **Anti-cheat:** Easy Anti-Cheat, BattlEye and Riot Vanguard compatibility is
  preserved. No kernel-mode or game-related service is disabled by these
  options, and nothing in [`FeatherCatalog.ProtectedServices`]
  (src/Tiny11Builder.Core/FeatherCatalog.cs:96) is touched. Defender, the
  firewall (`mpssvc`, `BFE`), Windows Update, servicing and WinRE are all left
  running — anti-cheat drivers and services rely on a serviced, secure OS.
- **Store clients:** Steam, Epic Games Store, GOG, Xbox app and their
  installers are never removed; overlay behavior is controlled per-application
  at first launch (see below).
- **Input:** controllers (XInput, DirectInput, HID, Xbox wireless, PlayStation,
  Nintendo via third-party drivers), Bluetooth, touch, pen and mouse/keyboard
  drivers are not removed.
- **Audio:** WASAPI, DirectSound, audio endpoints, `Audiosrv` and
  `AudioEndpointBuilder` are preserved (both are in `ProtectedServices`).
- **Networking:** `Dhcp`, `Dnscache`, `NlaSvc`, `netprofm`, `Wcmsvc`, `Nsi` and
  the rest of the networking stack are preserved; online play, voice chat and
  patch downloads keep working.

## What the gaming options do not touch

- No option disables any service outside `ProtectedServices`, and none writes a
  service `Start` value at all.
- No option writes to `ProtectedRegistryFragments` (Defender, Windows Update,
  Winlogon, licensing/SPP, Component Based Servicing, Installer policies).
- Third-party overlays (Steam, Discord, NVIDIA ShadowPlay/Replay, AMD ReLive,
  Intel Arc overlay) are **per-application, per-user settings** that Windows
  does not expose as offline registry policies. Feather does not set them; the
  doc below lists where each is toggled after first launch.
- No FPS caps, no driver version pinning, no game-specific executable tuning,
  no process priority changes — those are per-game user choices.

## New FeatherCatalog options

Each option emits `PolicyValue` registry writes (Machine = `HKLM\SOFTWARE`
offline hive, User = `HKU\.Default` via `Users\Default\NTUSER.DAT`, System =
`HKLM\SYSTEM` with `{ControlSet}` resolved to the installed control set, e.g.
`ControlSet001`). All values are written as `REG_DWORD`.

### `feather-game-mode-optimized` — Balanced, Low-RAM

Turns Windows Game Mode on so the foreground game is prioritized and background
activity is limited during play.

| Registry value | Type | Data | Meaning |
| --- | --- | --- | --- |
| `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\GameMode\GameModeEnabled` | DWORD | 1 | Game Mode on |
| Offline catalog path | `Machine` hive, `SOFTWARE\Microsoft\Windows\CurrentVersion\GameMode`, `GameModeEnabled` = 1 |

Restore: set `GameModeEnabled` to 0 or delete the value; toggle off in
Settings > Gaming > Game Mode.

### `feather-game-dvr-off` — Balanced, Low-RAM

Turns Game DVR recording off. Game Bar itself stays installed; only capture is
disabled. The equivalent machine policy survives feature updates.

| Registry value | Type | Data | Meaning |
| --- | --- | --- | --- |
| `HKLM\SOFTWARE\Policies\Microsoft\Windows\GameDVR\AllowGameDVR` | DWORD | 0 | Game DVR disabled by policy |
| `HKCU\Software\Microsoft\Windows\CurrentVersion\GameDVR\AppCaptureEnabled` | DWORD | 0 | Game capture off (per-user default) |
| `HKCU\System\GameConfigStore\GameDVR_Enabled` | DWORD | 0 | Game DVR off (per-user default) |
| Offline catalog paths | `Machine`/`Policies\Microsoft\Windows\GameDVR`/`AllowGameDVR` = 0; `User`/`Software\Microsoft\Windows\CurrentVersion\GameDVR`/`AppCaptureEnabled` = 0; `User`/`System\GameConfigStore`/`GameDVR_Enabled` = 0 |

Restore: set the same values to 1, or Settings > Gaming > Captures > "Record
what happened" = On.

### `feather-background-recording-off` — Balanced, Low-RAM

Turns off background recording ("record in the background while I am playing" /
historical video / save historical video) while keeping manual capture
(Win+Alt+R) available.

| Registry value | Type | Data | Meaning |
| --- | --- | --- | --- |
| `HKCU\Software\Microsoft\Windows\CurrentVersion\GameDVR\AppCaptureEnabled` | DWORD | 0 | Game capture off |
| `HKCU\Software\Microsoft\Windows\CurrentVersion\GameDVR\VKMSaveHistoricalVideo` | DWORD | 0 | Save historical video (background recording) off |
| Offline catalog paths | `User`/`Software\Microsoft\Windows\CurrentVersion\GameDVR`/`AppCaptureEnabled` = 0; `User`/`Software\Microsoft\Windows\CurrentVersion\GameDVR`/`VKMSaveHistoricalVideo` = 0 |

Restore: set both values to 1, or re-enable background recording in Settings >
Gaming > Captures.

### `feather-gpu-scheduling` — Balanced, Low-RAM

Enables hardware-accelerated GPU scheduling (HAGS): the GPU manages its own
video-memory scheduling, which can reduce latency in supported titles.

| Registry value | Type | Data | Meaning |
| --- | --- | --- | --- |
| `HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\HwSchMode` | DWORD | 2 | HAGS enabled (1 = disabled) |
| Offline catalog path | `System` hive, `{ControlSet}\Control\GraphicsDrivers`, `HwSchMode` = 2 |

Requires a WDDM 2.7+ display driver and supported hardware; Windows ignores the
value on unsupported configurations. Reboot required for effect. Restore: set to
1 or delete, or Graphics settings > "Hardware-accelerated GPU scheduling" = Off.

### `feather-disable-overlays` — Balanced, Low-RAM

Turns Game Bar overlay defaults off (startup panel/tips, Nexus integration, auto
Game Mode) plus Game DVR by policy. The Game Bar app is **not** removed.

| Registry value | Type | Data | Meaning |
| --- | --- | --- | --- |
| `HKLM\SOFTWARE\Policies\Microsoft\Windows\GameDVR\AllowGameDVR` | DWORD | 0 | Game DVR disabled by policy |
| `HKCU\Software\Microsoft\GameBar\ShowStartupPanel` | DWORD | 0 | Game Bar startup panel/tips off |
| `HKCU\Software\Microsoft\GameBar\AutoGameModeEnabled` | DWORD | 0 | Automatic per-game Game Mode off |
| `HKCU\Software\Microsoft\GameBar\UseNexusForGameBarEnabled` | DWORD | 0 | Game Bar Nexus/telemetry integration off |
| Offline catalog paths | `Machine`/`Policies\Microsoft\Windows\GameDVR`/`AllowGameDVR` = 0; `User`/`Software\Microsoft\GameBar`/* = 0 |

Restore: set the values to 1 or delete them; Game Bar settings in Settings >
Gaming > Xbox Game Bar.

Third-party overlays are toggled inside each application after first launch:

- **Steam:** Settings > In-Game > "Enable the Steam Overlay while in-game".
- **Discord:** User Settings > Game Overlay > "Enable in-game overlay".
- **NVIDIA:** GeForce Experience > Settings > Share > enabled and "In-game
  overlay" per game.
- **AMD:** Adrenalin > Radeon Overlay / ReLive settings.
- **Intel Arc:** Arc Control > Home > Replay / overlay settings.

### `feather-gaming-power-plan` — Balanced only

Disables Connected/Modern Standby for lower wake/resume latency and selects the
High Performance power scheme at first boot. Skipped in Low-RAM because it
changes sleep/standby behavior on battery-powered hardware.

| Registry value | Type | Data | Meaning |
| --- | --- | --- | --- |
| `HKLM\SYSTEM\CurrentControlSet\Control\Power\CsEnabled` | DWORD | 0 | Connected Standby off |
| `HKLM\SYSTEM\CurrentControlSet\Control\Power\PlatformAoAcOverride` | DWORD | 0 | Modern Standby (S0 low-power idle) override off |
| `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce\FeatherGamingPowerPlan` | String | `powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c` | Activates the High Performance scheme (`SCHEME_MIN`) at first boot; self-deletes |
| Offline catalog paths | `System` hive `{ControlSet}\Control\Power`/`CsEnabled` = 0 and `/PlatformAoAcOverride` = 0; `Machine` hive `SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce`/`FeatherGamingPowerPlan` = `powercfg ...` |

Restore: `powercfg /setactive SCHEME_BALANCED` (GUID `381b4222-f694-41f0-9685-ff5bb260df2e`)
and/or delete `CsEnabled` and `PlatformAoAcOverride`. Note: forcing S3-style
standby changes wake-from-sleep behavior and battery drain in sleep; firmware
must support S3 — some modern thin-and-light systems are S0-only and ignore
these flags.

## Recipe recommendations

| Recipe | Gaming options selected | Rationale |
| --- | --- | --- |
| `feather11-balanced.json` | All six: `feather-game-mode-optimized`, `feather-game-dvr-off`, `feather-background-recording-off`, `feather-gpu-scheduling`, `feather-disable-overlays`, `feather-gaming-power-plan` | General-purpose gaming profile: every zero-cost, reversible registry default that does not depend on hardware is applied. High Performance power scheme suits desktop systems. |
| `feather11-low-ram.json` | Five: all except `feather-gaming-power-plan` | Low-RAM targets are often mobile/battery-powered; Connected Standby and the balanced standby model are left to the user's choice. Game Mode, DVR off, background recording off, HAGS and overlay defaults still apply. |

Both recipes keep `cleanup`, Compact OS and component servicing, and neither
selects `remove-wow64`, `remove-desktop-netfx`, `edge-files`, `onedrive-files`,
`device-encryption` or `hardware-bypass`. Neither recipe removes the `xbox`
apps, so Game Bar, Gaming Services and Xbox sign-in remain available.

## What is intentionally NOT included (by design)

- **Service disabling:** anti-cheat (EAC/BattlEye/Vanguard), overlay and
  game-client services are never disabled. The full Chris Titus Tech debloat
  service list (AJRouter, ALG, Browser, diagnosticshub, DPS, FontCache,
  lfsvc, lmhosts, MSDTC, NetTcpPortSharing, PcaSvc, PerfHost, PhoneSvc,
  PrintNotify, QWAVE, RemoteAccess, SCardSvr, seclogon, SEMgrSvc, SharedAccess,
  stisvc, TrkWks, WerSvc, wisvc, WpcMonSvc, WPDBusEnum, XboxGipSvc) is only
  reachable through `feather-lowram-services` in the Low-RAM profile — a
  deliberate RAM tradeoff, not part of a gaming profile.
- **Task disabling:** CEIP/compatibility/error-reporting tasks are disabled by
  `feather-tasks` (both profiles) — none of them are game, anti-cheat or
  overlay tasks.
- **App removal:** Solitaire, Clipchamp, news/weather promos etc. are removed;
  Xbox apps, Steam, Epic, controller/Bluetooth/audio/networking components are
  preserved.

## Restoration

- Policies: delete the value or set it back to the Windows default; each value
  above lists its restore action. Policies are applied to the offline image, so
  restoration on an installed system uses `reg add` / `reg delete` at
  `HKLM\...` or `HKCU\...` as listed.
- Services: none are disabled by these options; `sc config <name> start= auto`
  applies only if a different profile disabled one.
- Rebuild: use `feather11-balanced.json` or `feather11-low-ram.json` without the
  gaming option IDs for a non-gaming build.

## Verification

- `tests/Feather11.Tests/FeatherCatalogTests.cs` asserts gaming option IDs are
  registered, each emits the expected registry value, no gaming option writes a
  service key or touches `ProtectedRegistryFragments`, and both recipes stay
  within the serviceable guard policy (`feather/scripts/Test-FeatherRepository.ps1`
  and `Guard policy json matches the csharp protected sets` test).
- Frame-time, 1% lows, average FPS, idle RAM/CPU and boot time require the VM
  procedure in [`VM-TESTING.md`](../VM-TESTING.md); CI never produces these
  numbers and a green build does not imply a measured improvement.
