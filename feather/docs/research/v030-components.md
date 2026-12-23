# v0.3.0 component inventory and profile allowlists

> **Research snapshot.** Runtime truth is the C# catalog:
> `CleanupCatalog.cs`, `FeatherCatalog.cs`, `PolicyCatalog.cs` and
> `NativePayloadOptions.cs`. Where this document differs from them, the code
> wins. Nothing here changes a recipe, a catalog entry or a guard file.

| Field | Value |
| --- | --- |
| Project | Feather11 (fork of Tiny11 Builder) |
| Branch | `feather11-v0.3.0-optimization` |
| Owner role | Windows Component Engineer (subagent 2 of 10) |
| Contract | [`feather/config/feather-options.md`](../../config/feather-options.md) |
| Runtime sources | `src/Tiny11Builder.Core/CleanupCatalog.cs`, `FeatherCatalog.cs`, `PolicyCatalog.cs`, `NativePayloadOptions.cs`, `BuildEngine.cs`, `BuildEngine.Capabilities.cs`, `BuildEngine.Cleanup.cs`, `ImageOperations.cs`, `FilePayloadCatalog.cs`, `DismClient.cs` |
| Recipes read | `feather11-balanced.json`, `feather11-low-ram.json`, `feather11-ultra-lowram.json`, `recipes/cd700-custom.json` |
| Method | Static read of the engine, catalogs, recipes and existing research notes |
| Executed? | **No.** No build, no VM, no DISM command was run for this document. |
| Date | 2026-12-23 |
| Status | Research complete; proposals only |

## 1. Scope and vocabulary

This document inventories the component categories a Feather11 build can
touch, records how the engine removes each one and what that removal costs,
and proposes a component allowlist for four profiles. It does not claim any
RAM, size or boot-time number: those need a booted VM (`VM-TESTING.md`) or the
offline audit (`BENCHMARKING.md`).

Recommendation labels used below:

| Label | Meaning |
| --- | --- |
| **keep in all profiles** | Never removed by default; only an explicitly acknowledged custom recipe could touch it. |
| **gaming-safe** | May be removed even on a gaming machine without touching the Store, Xbox/Gaming Services, WebView2, codecs, fonts or the base language. |
| **low-RAM only** | Acceptable only where memory pressure justifies a documented, reversible tradeoff. |
| **experimental only** | Irreversible or accessibility-affecting; only an explicitly named experimental recipe, with the advanced-risk acknowledgement. |
| **never** | Not proposed under any of the four profiles. |

"Removed" below always means *absent from the offline image*. Provisioned-app
removal is not an uninstall for a signed-in user, because an offline image has
no users; it prevents the app from being provisioned for new users.

## 2. How the engine touches each category

| Category | Engine path | Verification | When an item is missing |
| --- | --- | --- | --- |
| Provisioned AppX | `DISM /Get-ProvisionedAppxPackages`, exact match on `DisplayName` **and** `PackageName` prefix, then `/Remove-ProvisionedAppxPackage /PackageName:<identity>` (`BuildEngine.cs`, "Remove apps") | DISM exit code; the package is gone from the next inventory | Recorded as skipped: "Not present in this image" |
| Optional features | `/Get-Features`, then `/Disable-Feature /FeatureName:<name> /Remove /NoRestart` (batched in Turbo) (`BuildEngine.cs`, "Optional features") | Features are re-read: `PayloadRemoved`, `DisabledPayloadRetained`, `DisablePending` are reported separately (`DismClient.cs`) | Skipped: "Not present in this image", or "Payload already removed" |
| Capabilities / FoD | `/Get-Capabilities`, only `Installed` entries matching a catalog prefix, then `/Remove-Capability /CapabilityName:<identity> /NoRestart` (`BuildEngine.Capabilities.cs`) | Re-read state: `Not Present` proves absence; `* Pending` is recorded as deferred, not removed | Skipped: "No matching installed capability" |
| Direct payloads | Native file deletion under the owned mount (`ImageOperations.cs`, `NativePayloadOptions.cs`) | File exists / removed log lines | Logged as "Not present" and skipped |
| Recovery / WinSxS | Only Core `TrimCore` and expert payload actions can delete them (`ImageOperations.cs`) | Path checks under the owned mount | Skipped if absent |
| Edition indexes | `DISM /Export-Image /SourceIndex:<selected>` into the working WIM, and again `/SourceIndex:1` for the final image (`BuildEngine.cs`, `BuildEngine.Tail.cs`) | Final image edition/build/architecture identity check | Not applicable: the source ISO is never modified |

Two properties matter for every allowlist:

- **The engine never guesses.** It reads the actual image inventory and only
  acts on exact identities it found. Absent apps, features and capabilities
  are reported as skips, not synthesized or forced.
- **Pending is not removed.** A capability in `Uninstall Pending`, a feature
  in `Disable Pending`, or a pending package operation is reported as
  deferred. The engine then refuses direct component-file removal
  (`EnsureNoPendingOperationsAsync`) instead of deleting files that pending
  servicing may still reference.

## 3. Category inventory

### 3.1 Provisioned AppX

| Field | Value |
| --- | --- |
| Contains | Inbox Store apps provisioned per edition: the Xbox stack (`Microsoft.GamingApp`, `Microsoft.XboxIdentityProvider`, Game Bar overlays, TCUI, speech-to-text overlay), Copilot/Cortana, Outlook/Mail, Teams, News/Weather/Bing, Office Hub, Clipchamp, Solitaire, Phone Link/CrossDevice, Feedback/Get Help/Get Started, Dev Home, People/To Do/Skype/Family, Maps/Mixed Reality, Media Player/Movies, Clock/Recorder/Sticky Notes, Quick Assist, Paint/3D Viewer/OneNote, Camera, Terminal, OEM apps. The Store app itself is not in any removal list. |
| Engine removal | Exact-identity provisioned-package removal (section 2). The `xbox` option additionally disables `XblAuthManager`, `XblGameSave`, `XboxNetApiSvc` and Game DVR through `PolicyCatalog.cs`; `XboxGipSvc` is **not** disabled. |
| Reversible | Yes in practice: reinstall from the Store or re-provision the package. Feature updates may re-provision removed inbox apps. |
| Gaming / Store / language / accessibility | The Store is kept. `xbox` is the only option that removes gaming dependencies; the catalog itself warns "Gaming sign-in and recording may be unavailable." `Microsoft.XboxSpeechToTextOverlay` is an accessibility component for party chat. `media` removes playback apps but keeps codecs and shared frameworks. `oem` removes Dolby/Intel promo apps, not drivers. |
| Servicing | Low. Removing provisioned packages is a supported offline action; it does not damage the component store. |
| Recommendation | **gaming-safe** for the promotional/non-gaming set; **never** remove the Xbox/Store/Gaming Services stack on gaming profiles; **keep in all profiles** for Store, Gaming Services and Xbox Identity Provider on gaming profiles. |

### 3.2 Optional features

| Field | Value |
| --- | --- |
| Contains | Features exposed by `/Get-Features`: `Printing-XPSServices-Features`, `WorkFolders-Client`, `Internet-Explorer-Optional-amd64/arm64`, `Recall`, `NetFx3` and many others. The catalog removes only the four named ones. |
| Engine removal | `/Disable-Feature ... /Remove /NoRestart`; Turbo batches several `/FeatureName` arguments. `NetFx3` is the opposite direction: enabled from `sources\sxs` with `/LimitAccess`. |
| Reversible | Partly. Re-enabling works, but after `/Remove` the payload may need Windows Update, matching media or an LCU. |
| Gaming / Store / language / accessibility | XPS is a print path (gaming-safe). Work Folders is enterprise sync (gaming-safe). IE optional feature backs IE mode and some legacy launchers (keep for gaming unless tested). Recall is a privacy surface (remove). `.NET 3.5` is a compatibility dependency and is never removed by the shipped recipes; Low-RAM only omits the setup payload. |
| Servicing | Medium. Removing a feature payload can make later feature updates re-add it or fail to re-enable it offline. `Disable Pending` is reported honestly, never as success. |
| Recommendation | **gaming-safe** for XPS, Work Folders and Recall; **keep in all profiles** for the IE optional feature on gaming profiles; **never** remove `.NET 3.5` from a gaming profile. |

### 3.3 Capabilities / Features on Demand

| Field | Value |
| --- | --- |
| Contains | Per-language capabilities (`Language.Handwriting.*`, `Language.OCR.*`, `Language.Speech.*`, `Language.TextToSpeech.*`, fonts, basic), plus other FoDs such as .NET, OpenSSH or WMIC. The catalog targets only `language-extras` (`Language.*`) and `legacy-capabilities` (`Microsoft.Windows.WordPad`, `App.StepsRecorder`, `MathRecognizer`, `Media.WindowsMediaPlayer`, `Microsoft.Windows.Wallpaper.Extended`). |
| Engine removal | `/Remove-Capability` on every `Installed` capability whose identity starts with a target prefix plus `.` or `~` (so all image languages are covered). `Staged`, `Superseded` and `Partially Installed` entries are **not** requested. |
| Reversible | Yes with network access: FoDs can be reinstalled from Windows Update/WSUS or matching media. Deferred removals complete at first boot. |
| Gaming / Store / language / accessibility | `language-extras` removes handwriting, OCR, speech and TTS for every language: handwriting panel, OCR (including Magnifier text extraction), voice typing, Narrator voices and app TTS. `legacy-capabilities` removes WordPad, Steps Recorder, Math Recognizer, legacy Media Player and extended wallpapers. Neither touches the base language pack. |
| Servicing | Medium-high. Capability uninstalls can be pending until first boot; the engine then keeps payloads and warns instead of cleaning the store. Windows updates can reinstall FoDs. |
| Recommendation | **keep in all profiles** by default; `language-extras` and `legacy-capabilities`: **experimental only**. |

### 3.4 Language resources

| Field | Value |
| --- | --- |
| Contains | The base language pack and language experience pack of the source media, display language, keyboard layouts, IMEs (`Windows\IME`, `System32\IME`, `System32\InputMethod`), per-language fonts and speech voices. |
| Engine removal | **No shipped option removes a language pack or the display language.** `remove-ime-files` deletes IME payload folders (Custom + acknowledged only); `language-extras` removes optional language capabilities. |
| Reversible | IME files can be copied back from the ISO; language capabilities can be reinstalled as FoDs. There is no offline "undo" in the image. |
| Gaming / Store / language / accessibility | IME removal breaks CJK/keyboard input methods; language-capability removal degrades dictation, OCR and screen reading. Fonts are a separate category (3.7) and are not removed. |
| Servicing | File deletion bypasses servicing; LP/LXP updates may re-add files or fail on inconsistent state. Capability removal is serviced but can be pending. |
| Recommendation | **keep in all profiles** for the base language and display language; IME payload removal: **experimental only**, for a single-script user who does not need other input methods. |

### 3.5 Speech, OCR and handwriting

| Field | Value |
| --- | --- |
| Contains | `Language.Speech`, `Language.TextToSpeech`, `Language.OCR`, `Language.Handwriting` capabilities per language; `Windows\Speech`, `Windows\Speech_OneCore`, `Windows\OCR` file payloads. Consumers: voice typing, Narrator voices, Magnifier OCR, handwriting panel, math recognition, apps using System.Speech/SAPI. |
| Engine removal | `language-extras` (capability path) or `remove-speech-files` (direct file path, Custom + acknowledged). |
| Reversible | Capability path: reinstall from Windows Update. File path: only by restoring from the ISO. |
| Gaming / Store / language / accessibility | Accessibility-critical. Party-chat speech-to-text and screen readers depend on this area. Gaming itself does not. |
| Servicing | Capability uninstalls can be pending; direct file deletion bypasses servicing. |
| Recommendation | **experimental only**. Never in Balanced Gaming, Low-RAM Gaming or Privacy-Hardened. |

### 3.6 Media assets

| Field | Value |
| --- | --- |
| Contains | `Windows\Web` (wallpapers, lock-screen and account images), `Windows\Media` (system sounds, themes), `Windows\Help`, `Windows\Cursors` (cursor schemes). |
| Engine removal | `remove-extra-media` through `NativePayloadOptions.Resolve`, a direct folder deletion (Custom + advanced acknowledgement). `feather-options.md` permits it only in an explicitly named experimental recipe; the shipped profiles and the guard reject it. |
| Reversible | No offline undo. Files can be copied back from the original ISO. |
| Gaming / Store / language / accessibility | Cosmetic mostly, but system sounds and cursor schemes are accessibility cues, and personalization pages may show missing thumbnails. No gaming dependency. |
| Servicing | Low (these are largely unserviced files), but deleting shell assets can leave broken Settings pages. |
| Recommendation | **experimental only**. |

### 3.7 Fonts

| Field | Value |
| --- | --- |
| Contains | `Windows\Fonts` files, font registry entries, per-language fonts, optional font FoDs. |
| Engine removal | **No catalog option removes fonts.** Only an expert `FilePayload` action can, and `guard-policy.json` forbids `FilePayload` expert actions in shipped recipes. `FilePayloadCatalog.cs` lists font files as "Direct removal can break boot, drivers, rendering, languages or applications." |
| Reversible | No. Files can be copied back, but the font registry and servicing metadata are not restored consistently. |
| Gaming / Store / language / accessibility | UI and game rendering (CJK, emoji, symbol fonts), app compatibility, readability and magnification users. |
| Servicing | High risk: fonts are serviced components with hard links in WinSxS; deleting files under the mount can leave CBS inconsistent. |
| Recommendation | **never**. |

### 3.8 Recovery image and edition indexes

| Field | Value |
| --- | --- |
| Contains | Recovery: `Windows\System32\Recovery\winre.wim` plus `WinREAgent` and `VSS` (protected services). Edition indexes: every edition in the source `install.wim` (Home, Pro, Education, Enterprise, N editions...), and the Setup/PE indexes in `boot.wim`. |
| Engine removal | Recovery is removed **only** by Core `TrimCore` (`ImageOperations.cs`), together with WinSxS pruning. Edition indexes are not "removed": the engine exports exactly the selected index into the working WIM and compresses a single-index final image; the source ISO is untouched. `ShrinkBootImage` (Custom only) rebuilds the stock `boot.wim` to one bootable Setup index while keeping Setup, GUI and driver files. |
| Reversible | Recovery: copy `winre.wim` back from matching media, or re-stage with `reagentc` if a payload exists. Edition: rebuild from the same ISO with another index. Boot image: use the original `boot.wim`. |
| Gaming / Store / language / accessibility | Recovery loss removes Reset this PC, Startup Repair, System Restore from recovery and BitLocker recovery entry. No gaming/Store/language effect; it is a supportability loss. Edition selection has no runtime effect beyond the edition you chose. |
| Servicing | Recovery: WinRE updates and recovery-partition staging fail without the payload; Core also runs `/ResetBase`. Edition: no effect; one edition means a smaller install image. |
| Recommendation | Recovery: **never** remove (all four profiles). Edition export: **keep in all profiles** (always one selected edition; never strip the source). |

### 3.9 Adjacent payload groups

The build can also touch these groups; they are not part of the eight
categories above but belong in the same allowlist reasoning:

| Group | Option(s) | Recommendation |
| --- | --- | --- |
| WOW64 / 32-bit support | `remove-wow64` | **never**: 32-bit games, launchers and installers are common, and WOW64 costs almost nothing at idle. |
| Desktop .NET Framework | `remove-desktop-netfx` | **never**: many apps and launchers need it. |
| IME payloads | `remove-ime-files` | **experimental only**, single-script users. |
| Printer/scanner drivers | `remove-print-drivers` | **never** on gaming/general profiles; experimental only on a machine with no printer. |
| Edge and WebView2 | `edge-files` | **never**: launchers, game stores and many apps embed WebView2. |
| OneDrive setup binaries | `onedrive-files` | **experimental only** or when OneDrive will never be used; the `onedrive` policy already disables sync without deleting files. |
| SystemApps / WinSxS payloads | expert `SystemApp` / `ComponentPayload` | **never** in the four profiles (see section 5). |
| Reserved storage | `reserved-storage` | **experimental only** (the contract already restricts it); it can make updates fail when space is short. |

## 4. Proposed component allowlists for four profiles

### 4.1 Profile intent

| Profile | Target machine | Intent | Non-negotiable keeps |
| --- | --- | --- | --- |
| **Balanced Gaming** | Gaming desktop, 16 GB+, modern CPU/GPU | Remove promotional and consumer apps, suppress ads/Copilot/Widgets/web search, keep every gaming, media, accessibility and language dependency. | Xbox stack and services, Store, Gaming Services, WebView2, codecs, fonts, base language, WinRE. |
| **Low-RAM Gaming** | Gaming laptop/desktop, 8-12 GB | The same gaming compatibility with fewer background apps and services; documented tradeoffs. | The same keeps as Balanced Gaming. |
| **Privacy-Hardened** | General desktop, not gaming-first | Maximum policy and optional-app suppression while keeping servicing, accessibility capabilities and recovery. | Store, WebView2, fonts, base language, speech/OCR/handwriting capabilities, WinRE. |
| **Ultra-Low-RAM Experimental** | 4-8 GB test machine or VM | The only profile allowed to try irreversible component trimming; still Regular flavor, never WinSxS/ResetBase/Core. | Store, WebView2, fonts, WinRE, WOW64 and .NET. |

### 4.2 Gaming dependency keep-list (Balanced Gaming and Low-RAM Gaming)

- **Do not select `xbox`.** It removes `Microsoft.GamingApp` (Xbox app),
  `Microsoft.XboxIdentityProvider` (sign-in broker), `Microsoft.Xbox.TCUI`,
  `Microsoft.XboxGameOverlay`, `Microsoft.XboxGamingOverlay` (Game Bar),
  `Microsoft.XboxSpeechToTextOverlay` (party-chat accessibility) and
  `Microsoft.XboxApp`, and it disables `XblAuthManager`, `XblGameSave`,
  `XboxNetApiSvc` and Game DVR. Game Pass sign-in and cloud saves can fail.
- **Keep `XboxGipSvc`.** It is the accessory/controller management service and
  is not disabled by the `xbox` option; it must stay enabled on gaming
  profiles.
- **Keep the Store and Gaming Services.** `Microsoft.GamingServices` and
  `Microsoft.WindowsStore` are not targets of any catalog option, and no
  gaming profile should add an expert action against them.
- **Keep `media`.** Media Player/Movies removal leaves codecs, but cutscenes,
  video capture review and media playback are normal gaming-desktop tasks.
- **Keep Edge/WebView2, fonts, base language and WinRE.**
- `feather-deny-background-apps` is **not** a gaming default: launchers,
  overlays and anti-cheat helpers rely on background execution. Low-RAM
  Gaming may try it only after a launcher/anti-cheat test.
- `ads` is fine on gaming profiles, but it disables `PushToInstall`
  (install-from-web); the Store itself still installs apps.
- `search` policy is fine: web results are off, local search and the index
  stay functional (unless `feather-lowram-services` is selected).

### 4.3 Matrix

Legend: **yes** = the removal option is proposed; **keep** = not selected;
**cond** = only with the condition in the note.

**Provisioned AppX**

| Option | Balanced Gaming | Low-RAM Gaming | Privacy-Hardened | Ultra-Low-RAM Experimental |
| --- | --- | --- | --- | --- |
| `copilot-app` | yes | yes | yes | yes |
| `outlook` | yes | yes | yes | yes |
| `teams` | yes | yes | yes | yes |
| `xbox` | **keep** | **keep** | yes | yes |
| `news-weather` | yes | yes | yes | yes |
| `office-promos` | yes | yes | yes | yes |
| `clipchamp` | yes | yes | yes | yes |
| `solitaire` | yes | yes | yes | yes |
| `phone` | yes | yes | yes | yes |
| `feedback` | yes | yes | yes | yes |
| `devhome` | yes | yes | yes | yes |
| `social` | yes | yes | yes | yes |
| `maps` | yes | yes | yes | yes |
| `media` | **keep** | **keep** | keep | yes |
| `utilities` | keep | cond 1 | keep | yes |
| `quickassist` | yes | yes | yes | yes |
| `paint` | keep | keep | keep | cond 2 |
| `camera` | keep | keep | keep | cond 2 |
| `terminal` | keep | keep | keep | keep 3 |
| `oem` | yes | yes | yes | yes |

1. Only if Clock, Sound Recorder and Sticky Notes are unused.
2. Only if the machine has no drawing, 3D or webcam use; drivers are kept
   either way.
3. Kept even in Ultra as the troubleshooting path when the shell is broken;
   it costs little at idle.

**Optional features and capabilities**

| Option | Balanced Gaming | Low-RAM Gaming | Privacy-Hardened | Ultra-Low-RAM Experimental |
| --- | --- | --- | --- | --- |
| `xps` | yes | yes | yes | yes |
| `workfolders` | yes | yes | yes | yes |
| `legacy` | keep | cond 4 | yes | yes |
| `recall-feature` | yes | yes | yes | yes |
| `language-extras` | keep | keep | keep | cond 5 |
| `legacy-capabilities` | keep | keep | cond 6 | yes |

4. Keep if any launcher or app relies on IE mode; the optional feature backs
   legacy Trident content.
5. Only if the user confirms no need for handwriting, OCR, voice typing,
   Narrator voices or TTS. This is an accessibility concession.
6. WordPad/legacy Media Player/wallpapers can go; Math Recognizer and Steps
   Recorder are accessibility-adjacent, so keep if either is used.

**Direct payloads**

| Option | Balanced Gaming | Low-RAM Gaming | Privacy-Hardened | Ultra-Low-RAM Experimental |
| --- | --- | --- | --- | --- |
| `edge-files` | keep | keep | keep | keep |
| `onedrive-files` | keep | keep | cond 7 | yes |
| `remove-wow64` | keep | keep | keep | **keep** |
| `remove-desktop-netfx` | keep | keep | keep | **keep** |
| `remove-ime-files` | keep | keep | keep | cond 8 |
| `remove-speech-files` | keep | keep | keep | cond 5 |
| `remove-print-drivers` | keep | keep | keep | cond 9 |
| `remove-extra-media` | keep | keep | keep | yes |

7. Only if OneDrive is never used; the `onedrive` policy already disables
   sync while keeping the binaries.
8. Only if the system has one input language and no CJK/IME need.
9. Only on a machine with no printer/scanner; the selection matches `prn`,
   `scan` and `mfd` driver folders only.

**Feather options and shared policies**

| Option | Balanced Gaming | Low-RAM Gaming | Privacy-Hardened | Ultra-Low-RAM Experimental |
| --- | --- | --- | --- | --- |
| `ads`, `privacy`, `copilot`, `widgets`, `search`, `edge`, `oobe`, `cleanup` | yes | yes | yes | yes |
| `onedrive` | keep | cond 7 | yes | yes |
| `feather-telemetry-off` | yes | yes | yes | yes |
| `feather-background-apps` | yes | yes | yes | yes |
| `feather-deny-background-apps` | keep 10 | cond 10 | yes | yes |
| `feather-activity-history` | yes | yes | yes | yes |
| `feather-shell-responsiveness` | yes | yes | yes | yes |
| `feather-tasks` | yes | yes | yes | yes |
| `feather-legacy-services` | cond 11 | yes | yes | yes |
| `feather-lowram-services` | keep | cond 12 | keep | yes |
| `feather-lowram-tasks` | keep | yes | keep | yes |
| `feather-ultra-services` | keep | keep | keep | yes |

10. Force-denying background execution can affect launchers, overlays and
    anti-cheat helpers. Test the specific games before enabling it.
11. Fine unless the machine shares media over the network or uses a fax
    modem; `WMPNetworkSvc` and `Fax` are disabled.
12. `WSearch` off is safe for gaming; `SysMain` off may slow level loads. The
    option bundles both, so a v0.3.0 split (search vs prefetch) is proposed
    before using it on a gaming profile.

### 4.4 Profile rationale

- **Balanced Gaming** keeps every gaming/media/accessibility dependency and
  removes only promotional apps plus two clearly optional features (XPS,
  Work Folders). It is the safest profile and the closest to the current
  `feather11-balanced.json` plus gaming-safe feature removal.
- **Low-RAM Gaming** is the current low-RAM intent **without** `xbox`:
  background policies, legacy services, Search indexing and extra task
  disables are allowed; media, speech/OCR/handwriting, fonts, IMEs and WinRE
  are kept. The conditional rows are the only places where a VM test should
  decide.
- **Privacy-Hardened** achieves privacy mostly through policy
  (`privacy`, `ads`, `copilot`, `search`, `widgets`, `activity-history`,
  `telemetry-off`) rather than deleting language or accessibility payloads.
  Xbox apps are removed because this profile is not gaming-first. Edge and
  WebView2 stay for app compatibility.
- **Ultra-Low-RAM Experimental** is the only profile that may delete language
  extras, media assets and legacy capabilities. It still refuses the three
  shortcuts in section 5, keeps fonts and WinRE, and keeps WOW64/.NET because
  their idle cost is near zero while their compatibility loss is large.

## 5. Rejected shortcuts

These are never part of any of the four allowlists.

### 5.1 Manual WinSxS deletion

- WinSxS is a hard-link store: deleting a directory often frees far less than
  its apparent size, and the remaining links hide what was lost.
- CBS/servicing metadata still references the payloads. Windows Update,
  optional features, Defender platform updates and driver installs can fail
  afterwards, and the failure is not locally repairable.
- The engine's own inventory labels WinSxS directories "Protected payload.
  Removal can break boot, servicing, security or the shell."
  (`ImageOperations.cs`). Only expert `ComponentPayload` actions can delete
  them, and `guard-policy.json` forbids those for shipped recipes.
- The supported route is `DISM /Cleanup-Image /StartComponentCleanup`
  (the `cleanup` option, Regular flavor), which removes superseded
  components through servicing and keeps the image consistent.

### 5.2 Core pruning

- `TrimCore` deletes every WinSxS directory outside a small preserve set
  (metadata dirs plus servicing, common-controls, GDI+, automation and VC
  runtime patterns) and deletes `winre.wim`.
- A Core recipe must acknowledge "the loss of updates, recovery and
  antivirus protection" (`Models.cs`), and the build log states: "This image
  is NOT serviceable and has no Windows recovery image."
- It is irreversible without reinstalling or an in-place repair, and no
  Feather11 measurement shows a RAM win that justifies it. Shipped recipes
  are Regular for this reason.

### 5.3 `/ResetBase`

- ResetBase removes the ability to uninstall updates already applied,
  including a bad LCU or driver. It cannot be undone.
- Only the Core flavor runs it (`BuildEngine.Cleanup.cs`), after the Core
  acknowledgement. Regular cleanup deliberately uses
  `/StartComponentCleanup` without it.
- DISM refuses cleanup while operations are pending (`0x800F0806`); the
  engine then skips with a warning instead of forcing it. ResetBase would not
  make that pending state disappear safely.

## 6. Edition and build variation; skipped items

The actual image differs by edition, build, architecture and OEM:

- Different editions provision different AppX packages and enable different
  features/capabilities (Home vs Pro vs Enterprise, N editions, Copilot+ PCs
  with Recall). OEM media adds vendor apps.
- Builds rename or retire items: `Internet-Explorer-Optional-amd64` vs
  `arm64`, capability names carry language/version suffixes, and feature
  states include `Disabled with Payload Removed` or `Disable Pending`.
- The engine therefore matches exact identities, reads the real inventory,
  and records missing items as **skipped**, never as removed and never as a
  build failure:
  - apps/features: "Not present in this image";
  - features: "Payload already removed";
  - capabilities: "No matching installed capability";
  - pending capabilities: "Capability removal already deferred".

The final report distinguishes `Completed`, `Skipped`, `Failed` and pending
outcomes per item, and the offline audit records the real final state. A
profile allowlist is therefore a policy, not a promise that every listed
package exists in every edition.

## 7. Open questions and VM tests

1. Xbox controller and Xbox Accessories behavior with `XboxGipSvc` enabled
   after `xbox` is selected (matrix open question 4).
2. `SysMain` off: level-load times and stutter on an SSD vs HDD, to justify
   splitting `feather-lowram-services`.
3. `feather-deny-background-apps` against a game launcher, overlay and an
   anti-cheat service.
4. `language-extras` on an accessibility build: Narrator, voice typing,
   Magnifier OCR and handwriting before/after.
5. Whether Store games reinstall Gaming Services or the Xbox Identity
   Provider after their removal.
6. Per-profile footprint via `Invoke-FeatherAudit.ps1` (applied-size delta),
   not an estimate.

## 8. Sources

- Repository: `feather/config/feather-options.md`,
  `feather/docs/OPTIMIZATIONS.md`, `feather/docs/ARCHITECTURE.md`,
  `feather/docs/research/recipe-compatibility-review.md`,
  `feather/docs/research/service-task-risk-matrix.md`,
  `feather/config/guard-policy.json`, the four recipes, and the Core sources
  listed in the metadata table.
- Microsoft Learn: *DISM operating system package servicing command-line
  options*
  <https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/dism-operating-system-package-servicing-command-line-options>;
  *Features on Demand v2 (capabilities)*
  <https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/features-on-demand-v2--capabilities>;
  *Windows Recovery Environment (Windows RE) technical reference*
  <https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/windows-recovery-environment--windows-re--technical-reference>.
