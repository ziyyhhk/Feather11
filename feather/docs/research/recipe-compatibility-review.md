# Recipe compatibility review

> **Integration update (lead):** after this review the following changes were
> made and are not reflected in the per-option tables below:
> `feather-deny-background-apps` was split out of `feather-background-apps` and
> is selected only by the Low-RAM recipe; `media` was removed from the Low-RAM
> recipe; `XboxGipSvc` is no longer disabled by the `xbox` option; the .NET 3.5
> setup payload is kept in the Balanced recipe. Search-index removal in Low-RAM
> remains a documented tradeoff.

Option-by-option review of the two shipped Feather11 recipes against the
protected-functionality contract. This document changes no recipe; it records
what each selected option does, whether it is reversible, and which of the
required capabilities it can threaten.

| Field | Value |
| --- | --- |
| Project | Feather11 (based on Tiny11 Builder) |
| Branch | `feather11` |
| Owner roles | Windows Shell Engineer (16), File Explorer Engineer (17), Windows Update Engineer (21), Security Engineer (22), Recovery Engineer (24), Application Testing Engineer (36) |
| Recipes | [`feather11-balanced.json`](../../recipes/feather11-balanced.json) - 28 options; [`feather11-low-ram.json`](../../recipes/feather11-low-ram.json) - 37 options |
| Contract | [`feather-options.md`](../../config/feather-options.md) |
| Runtime sources | `src/Tiny11Builder.Core/CleanupCatalog.cs`, `PolicyCatalog.cs`, `FeatherCatalog.cs` |
| Supporting research | [`privacy-policy-map.md`](privacy-policy-map.md), [`service-task-risk-matrix.md`](service-task-risk-matrix.md) |
| Date | 2026-12-18 |
| Status | Static review complete. No build and no VM run. |

## 1. Method and authority

- **Runtime truth** is the C# catalog: which option removes which app or
  feature (`CleanupCatalog.cs`), which registry values the upstream options
  write (`PolicyCatalog.cs`), and which values, services and tasks the
  Feather-owned options write (`FeatherCatalog.cs`).
- **Contract** is [`feather-options.md`](../../config/feather-options.md). The
  two research documents are supporting evidence, not runtime truth; where
  they disagree with the code, this review follows the code and records the
  disagreement (section 8, P3, and section 9).
- **No numbers are claimed.** Effects are qualitative, or quoted from
  Microsoft documentation through the two research documents. Real figures
  belong in a benchmark report with hardware and method.
- **No build was run.** Verdicts are static. "AT RISK" means the static
  evidence cannot rule out a failure and a VM test is named. "BROKEN" is
  reserved for evidence that a requirement cannot work; no row reached it from
  static evidence, and the conditions that would flip a row are stated.
- **Absent options matter.** Neither recipe selects: `Core` flavor,
  `edge-files`, `onedrive-files`, `remove-wow64`, `remove-desktop-netfx`,
  `remove-ime-files`, `remove-speech-files`, `remove-print-drivers`,
  `remove-extra-media`, `language-extras`, `legacy-capabilities`,
  `device-encryption`, `hardware-bypass`, `reserved-storage`, `utilities`,
  `paint`, `camera` or `terminal`. Core is the only flavor that removes WinRE
  and runs `/ResetBase` (`BuildEngine.cs`, `BuildEngine.Cleanup.cs`), and the
  guard forbids the payload options above for shipped profiles
  (`guard-policy.json`).

Threat legend used in the option tables (levels are qualitative):

| Code | Area |
| --- | --- |
| `UPD` | Windows Update and servicing |
| `SEC` | Windows Security, Defender, Firewall |
| `REC` | recovery (WinRE) and reset |
| `SHELL` | shell, Start, taskbar, File Explorer, Settings, notifications |
| `HW` | networking, audio, graphics, input, Device Manager |
| `APP` | common app installation (Store, Win32, WebView2 apps) |
| `PWR` | sleep/resume, restart/shutdown |

## 2. Recipe-level settings

Both recipes share these values:

| Setting | Value | Effect | Threat |
| --- | --- | --- | --- |
| `Flavor` | `Regular` | No Core pruning, no `/ResetBase`, WinRE kept. Regular-mode `cleanup` uses `/StartComponentCleanup` only. | none |
| `Mode` | `Custom` | The recipe is the whole option set; no preset adds hidden options. | none |
| `ExpertActions` | empty | No service disables beyond what option policies do. The guard would allow only `Service` + `Disable` anyway. | none |
| `UpdatePackages` | empty | No updates are integrated at build time. | none |
| `Compression` | `Recovery` | ESD compression of the install image (`install.esd`). Smaller ISO, slower to build and apply. **This is not the recovery environment** and has nothing to do with WinRE. | none |
| `CompactInstallation` | `true` | Compact OS is requested in the answer file. Reduces disk footprint; servicing on compact files is supported. | UPD:low (verify updates apply) |
| `PreferLocalAccount` | `true` | OOBE hides the online-account screens; a local account can be created. | none |
| `TurboMode` | `true` | Build speed only: parallel copies, feature batching, fast intermediate compression. No runtime effect. | none |
| `RemoveRedundantData` | `true` | Deletes offline caches, archived logs, memory dumps and queued WER reports. Servicing-sensitive paths are retained when pending operations exist (`OfflineDataCleaner.cs`). It never touches `Windows\System32\Recovery`. | UPD:low |
| `EnableNetFx3` / `OmitNetFx3SetupPayload` | `false` / `true` | The `sources\sxs` payload is left out of the ISO, so .NET 3.5 cannot be enabled offline from this media. Windows Update can still supply it, or matching media during a build if requested. | APP:low-medium (.NET 3.5 installers) |
| `KeepWorkingFiles`, `ShrinkBootImage`, `IsoSizeLimitBytes` | `false`, `false`, `null` | No effect on the installed system. | none |

Neither recipe disables reserved storage, device encryption or the hardware
requirements bypass, so update reserve space, automatic BitLocker device
encryption and the unmodified setup checks stay in place.

## 3. Options shared by both recipes (28)

Kind: App = provisioned-app removal, Policy = registry policy, Feature =
optional feature removal, Feather = Feather-owned option.

| Option | Kind | Removes or changes | User-visible impact | Reversible | Threats |
| --- | --- | --- | --- | --- | --- |
| `copilot-app` | App | Packages `Microsoft.Copilot`, `Microsoft.Windows.Copilot`, `Microsoft.549981C3F5F10` (Cortana). | No Copilot app and no Cortana app. The Copilot button is hidden anyway by the `copilot` policy. | Store reinstall (Cortana is retired). | none |
| `outlook` | App | `Microsoft.OutlookForWindows`, `microsoft.windowscommunicationsapps` (Mail/Calendar). | No bundled mail or calendar. `mailto:` has no handler until another client is installed; mail notifications stop. | Store reinstall. | APP:low, SHELL:low |
| `teams` | App | `MSTeams`, `MicrosoftTeams`, `Microsoft.Windows.Teams`. | No Teams or chat clients; the taskbar Chat entry is hidden anyway. | Install Teams. | none |
| `news-weather` | App | `Microsoft.BingNews`, `Microsoft.BingWeather`, `Microsoft.BingSearch`. | No News or Weather app. With `search` also selected, Start web results are already off, so removing BingSearch adds no visible loss. If `search` were dropped from a future recipe, Start web search would have no provider. | Store reinstall (BingSearch may not be separately offered). | SHELL:low |
| `office-promos` | App | `Microsoft.MicrosoftOfficeHub`, `Microsoft.OfficePushNotificationUtility`. | No Office promotions or push ads. Installed Office is unaffected. | Store reinstall. | none |
| `clipchamp` | App | `Clipchamp.Clipchamp`. | No bundled video editor. | Store reinstall. | none |
| `solitaire` | App | `Microsoft.MicrosoftSolitaireCollection`. | No bundled game. | Store reinstall. | none |
| `phone` | App | `Microsoft.YourPhone` (Phone Link), `Microsoft.Windows.CrossDevice`. | No Phone Link; the Settings cross-device pages lose their backend; cross-device clipboard is already off through `feather-activity-history`. | Store reinstall. | SHELL:low |
| `feedback` | App | Feedback Hub, Get Help, Get Started. | No Feedback Hub (prompts are also off), F1/Get Help links do nothing. | Store reinstall. | none |
| `devhome` | App | Dev Home, Power Automate Desktop. | No Dev Home; existing Power Automate flows cannot run. | Store or installer. | none |
| `social` | App | People, To Do, Skype, Family. | No People app; To Do tasks unavailable locally (web remains); Family companion app gone (account.family web remains). | Store reinstall. | none |
| `maps` | App + Policy | `Microsoft.WindowsMaps`, `Microsoft.MixedReality.Portal`; upstream `maps` policy sets `MapsBroker` Start=4. | No offline maps. The broker is disabled only because the Maps app is removed, which matches the matrix rule. | Store reinstall + `sc config MapsBroker start= auto`. | none |
| `quickassist` | App | Quick Assist. | No built-in remote-assistance client; RDP and WinRM are unaffected. | Store reinstall. | none |
| `oem` | App | Intel Management and Security Status, Dolby Access, Dolby Digital Plus decoder OEM. | No Intel status tray; on Dolby-capable laptops the Atmos profile UI is gone. Audio drivers and audio services are not touched. | Store/OEM (Dolby Access may not be re-offered). | HW:low (audio UX only) |
| `ads` | Policy | Consumer features off, Spotlight features/tips off, third-party suggestions off, tailored experiences off, ContentDeliveryManager suggestion values 0, sync-provider notifications off, PushToInstall disabled, Teams install policy, Mail prevented. | No tips, suggestions or promotional installs; lock-screen Spotlight tips off; Store install-from-web stops; Explorer sync-provider ads gone. Store itself and on-device installs still work. | Delete the values. | SHELL:low, APP:low |
| `privacy` | Policy | `AllowTelemetry=1`, ad ID off, tailored experiences off, online speech acceptance 0, input personalization/typing insights off, contact harvest off. | No personalized ads or tips; voice typing and typing insights may degrade. Final `AllowTelemetry` is 0 because `feather-telemetry-off` is applied afterwards. | Delete the values. | APP:low (speech-dependent apps) |
| `copilot` | Policy | `TurnOffWindowsCopilot=1` (machine and user), `DisableAIDataAnalysis=1` (machine and user, the Recall setting), `ShowCopilotButton=0`. | No Copilot; no Recall snapshots. | Delete the values. | none |
| `widgets` | Policy | `Policies\Microsoft\Dsh` `AllowNewsAndInterests=0`. | Widgets board and taskbar entry disabled; the taskbar toggle is greyed out. | Delete the value. | SHELL:low |
| `search` | Policy | Search-box suggestions off, cloud search off, dynamic content off, web search off, connected search off (metered too), Cortana off. | Start and Explorer search return local results only: no web answers, cloud content or suggestions. The local index is untouched. | Delete the values. | SHELL:low |
| `edge` | Policy | First-run off; sidebar, recommendations, feedback and Spotlight recommendations off; startup boost and background mode off. Edge and WebView2 are kept. | No Edge first-run or sidebar; Edge starts slower after closing. WebView2 apps are unaffected. | Delete the values. | SHELL:low |
| `oobe` | Policy | `DisablePrivacyExperience=1`, SCOOBE suggestions off, `SubscribedContent-310093=0`, `TaskbarMn=0`, `ChatIcon=3`. | OOBE skips the privacy page and applies Windows defaults without asking; post-sign-in suggestions off; taskbar Chat entries hidden. Choices can be changed later in Settings. | Delete the values. | SHELL:low; privacy note |
| `cleanup` | Policy | Regular flavor: `DISM /Cleanup-Image /StartComponentCleanup` (no `/ResetBase`), after feature removals. Skipped with a warning when pending operations exist. | Smaller image; superseded components are removed, so older updates can no longer be uninstalled. WinRE is not touched. | No (component store), but no user function is lost and Windows Update keeps working. | UPD:low (rollback only) |
| `recall-feature` | Feature | `/Disable-Feature /FeatureName:Recall /Remove` when the image exposes it; a no-op otherwise. | No Recall. Reinforced by the `copilot` policy. | Enable the feature again; because `/Remove` was used, the payload may need Windows Update or matching media. | UPD:low |
| `feather-telemetry-off` | Feather | `AllowTelemetry=0`, feedback notifications off, device name in telemetry off, WER disabled, AppCompat AIT/inventory/UAR off, `DiagTrack` Start=4, `dmwappushservice` Start=4. | No feedback prompts; no crash reports or Microsoft solutions; app-compat inventory stops; diagnostic upload stops. On Pro/Home `AllowTelemetry=0` is treated as Required anyway, so the service disable is the effective change. MDM/Intune enrollment can fail while `dmwappushservice` is disabled. | `sc config DiagTrack start= auto`, `sc config dmwappushservice start= demand`, delete the policy values. | UPD:low (diagnostics only), APP:low (MDM enrollment) |
| `feather-background-apps` | Feather | `LetAppsRunInBackground=2` (force deny), `DODownloadMode=0`, Edge background mode and startup boost 0, message sync off, default-user `GlobalUserDisabled=1`. | Packaged apps cannot run background tasks: background app updates, live tiles and some notifications stop. Microsoft documents that "some apps, including Cortana and Search, might not function as expected". Delivery Optimization still downloads updates over HTTP. Foreground apps keep working. The machine policy greys out the user's own background-apps controls in Settings. | Delete the values (set 0 for user in control). | SHELL:medium, APP:low |
| `feather-activity-history` | Feather | Activity feed publish/upload off, cross-device clipboard off, message sync off (machine and default-user values). | No Timeline/activity history or cross-device resume; no clipboard sync across devices. Local clipboard history and Task View still work. | Delete the values. | SHELL:low |
| `feather-shell-responsiveness` | Feather | `StartupDelayInMSec=0`, `MenuShowDelay=200`. | Startup apps appear immediately; context menus open faster than the 400 ms default. | Delete the values. | none |
| `feather-tasks` | Feather | `Enabled=false` in six task XML files: Compatibility Appraiser, ProgramDataUpdater, CEIP Consolidator, UsbCeip, WER QueueReporting, Autochk Proxy. Task files are kept. | No compatibility inventory, CEIP uploads or queued WER uploads; upgrade-compatibility data may be stale before a feature update. | Set `Enabled=true`. | UPD:low |

## 4. Options added by the Low-RAM recipe (9)

| Option | Kind | Removes or changes | User-visible impact | Reversible | Threats |
| --- | --- | --- | --- | --- | --- |
| `xbox` | App + Policy | Xbox apps and Game Bar removed; `XblAuthManager`, `XblGameSave`, `XboxNetApiSvc`, `XboxGipSvc` Start=4; Game DVR off. | No Xbox app or Game Bar (Win+G). Game Pass sign-in and Xbox-enabled Store games may fail. Xbox controller/accessory management may be affected: the service matrix flags `XboxGipSvc` as an open question. | Store reinstall + `sc config <name> start= demand`. | APP:medium (gaming), HW:medium (controller input unverified), SHELL:low |
| `media` | App | `Microsoft.ZuneMusic` (Media Player), `Microsoft.ZuneVideo` (Movies & TV). | No bundled audio/video player: double-clicking media may open a "How do you want to open this file?" prompt and some formats lose their default handler. Codecs and shared frameworks remain. | Store reinstall. | HW:medium (playback UX, not the audio stack) |
| `legacy` | Feature | Internet Explorer optional feature removed with `/Remove`. | No IE11 desktop feature. Legacy apps that embed the WebBrowser control or depend on IE components may fail; Edge IE mode should be verified. | Enable the feature (payload from Windows Update or matching media). | APP:low, SHELL:low |
| `xps` | Feature | `Printing-XPSServices-Features` removed. | No XPS print path or Microsoft XPS Document Writer; normal printing is unaffected. | Enable the feature (payload source needed). | APP:low |
| `workfolders` | Feature | `WorkFolders-Client` removed. | No Work Folders sync (enterprise only). | Enable the feature (payload source needed). | none |
| `onedrive` | Policy | `DisableFileSyncNGSC=1`. OneDrive binaries are retained. | OneDrive cannot sync; Office save/open to OneDrive errors; backup and folder-redirection prompts stop. | Delete the value. | APP:low |
| `feather-legacy-services` | Feather | `RetailDemo`, `RemoteRegistry`, `WMPNetworkSvc`, `Fax`, `MapsBroker` Start=4. | No retail demo, remote registry, DLNA/WMP media sharing or fax. `MapsBroker` is already disabled by `maps`. | `sc config <name> start= <original>` (see the service matrix). | HW:low (media sharing only) |
| `feather-lowram-services` | Feather | `WSearch` Start=4, `SysMain` Start=4. | Start opens but indexed file/content results degrade; Explorer and Settings search get slower or incomplete; Outlook search degrades if Outlook is installed later; prefetching stops so app launches may be slower on hard disks. | `sc config WSearch start= delayed-auto`, `sc config SysMain start= auto`, then reboot. | SHELL:high (search), APP:low |
| `feather-lowram-tasks` | Feather | `DmClient`, `DmClientOnScenarioDownload`, `DiskDiagnosticDataCollector` disabled. | No feedback scenario collection or disk-diagnostic CEIP; SMART failure warnings use a different mechanism. | Set `Enabled=true`. | none |

## 5. Cross-option interactions

1. **Telemetry order is deterministic.** `privacy` writes `AllowTelemetry=1`;
   `feather-telemetry-off` writes `0` afterwards, because Feather policies are
   applied after the upstream policy set (`FeatherCatalog.cs` comment,
   privacy map). On Pro/Home, `0` is still treated as Required.
2. **Duplicate writes with identical values** (no conflict, but the guard
   should assert values, not writers): `edge` and `feather-background-apps`
   both write Edge `StartupBoostEnabled=0` and `BackgroundModeEnabled=0`;
   `maps` and `feather-legacy-services` both write `MapsBroker` Start=4;
   `ads` and `oobe` both write `SubscribedContent-310093Enabled=0`.
3. **BingSearch depends on `search`.** `news-weather` removes the BingSearch
   package while `search` disables web search. Removing `search` from a future
   recipe would leave Start web search without a provider.
4. **Notification sources shrink.** `outlook`, `teams`, `phone` and `feedback`
   removals reduce what can notify, which matters because
   `feather-background-apps` limits background delivery.
5. **`xbox` pairs removal with service disables** as the contract intends, but
   `XboxGipSvc` is the one unverified input dependency.
6. **The media cluster** (`media` app removal, `feather-legacy-services`
   WMPNetworkSvc, `oem` Dolby Access) reduces media UX in Low-RAM; none touches
   `Audiosrv` or `AudioEndpointBuilder`.
7. **Feature payloads are gone for good.** `recall-feature`, `xps`,
   `workfolders` and `legacy` are removed with `/Remove`
   (`DismClient.DisableFeaturesWithStatesAsync`), and `cleanup` runs after
   them, so re-enabling needs Windows Update or matching media.
8. **Search policies plus WSearch.** `search` keeps local search intact, but
   `feather-lowram-services` removes the index. In Low-RAM the combined result
   is "search opens, unindexed results".

## 6. Threat-category summary

| Area | Balanced | Low-RAM | Options that touch it |
| --- | --- | --- | --- |
| Windows Update / servicing | KEPT | KEPT | Only `cleanup` (rollback), `feather-telemetry-off` (diagnostics), `recall-feature` (feature payload), omitted .NET 3.5 payload. No protected service is disabled and no Windows Update policy is written. |
| Security / Defender / Firewall | KEPT | KEPT | None disables `WinDefend`, `WdFilter`, `WdNisSvc`, `SecurityHealthService`, `Sense`, `mpssvc` or `BFE`; no Defender policy key is written; device encryption is not disabled. `dmwappushservice` only affects MDM enrollment. |
| Recovery (WinRE) and reset | KEPT | KEPT | Nothing removes WinRE, `WinREAgent`, `VSS` or System Restore; no `/ResetBase`; redundant-data cleanup excludes `Windows\System32\Recovery`. |
| Shell / Start / taskbar / Explorer / Settings / notifications | AT RISK | AT RISK | `feather-background-apps` (force deny), `widgets`, `oobe`, `search`, `phone`, `maps`; Low-RAM adds `media`, `feather-lowram-services`. |
| Networking / audio / graphics / input / Device Manager | KEPT | KEPT with input AT RISK | Networking, audio, display and driver store are untouched. Low-RAM `xbox` disables `XboxGipSvc` (controller management, unverified); `media` and `oem` affect playback UX only. |
| Common app installation | AT RISK | AT RISK | Store, WebView2 and the Win32 subsystem are intact; the omitted .NET 3.5 payload is the main caveat. Low-RAM adds Xbox sign-in, OneDrive sync and media app gaps. |
| Sleep/resume, restart/shutdown | KEPT | KEPT | No power setting is changed; the Power service is protected; `feather-no-hibernate` is not shipped. |

No selected option threatens `SEC`, `REC` or `PWR` beyond the notes above.

## 7. Requirements table

Statuses: **KEPT** (evidence), **AT RISK** (what to test), **BROKEN** (remove
the option). No row is BROKEN from static evidence.

| Requirement | Balanced | Low-RAM | Evidence and what to test |
| --- | --- | --- | --- |
| Clean install | KEPT | KEPT | No Core pruning, no WinRE removal, no boot or setup payload option. `OmitNetFx3SetupPayload` removes only `sources\sxs`, not setup. Test: full unattended install on UEFI and BIOS VMs. |
| First boot | KEPT | KEPT | Changes are offline policy, provisioned-app removal and feature removal; no boot-critical service is touched. Test: first logon and OOBE completion, local account. |
| Desktop | KEPT | KEPT | No shell package is removed; `explorer.exe` payload is untouched. Test: desktop icons, right-click, wallpaper. |
| Explorer | KEPT | AT RISK | Balanced keeps the search index and all file payloads. Low-RAM: `WSearch` off degrades search; `media` removal changes preview/player associations; `legacy` removal can affect old embedded-browser apps. Test: open, copy, search, preview, media double-click. |
| Start | AT RISK | AT RISK | `feather-background-apps` force-denies background execution and Microsoft warns Search may not function as expected; `widgets`/`oobe` remove taskbar entries. Low-RAM also removes the search index. Test: open, app list, local search, pin/unpin, right-click, restart persistence. |
| Settings | KEPT | AT RISK | Balanced: Settings opens; some toggles are greyed by policy (background apps, widgets) - expected. Low-RAM: verify Settings search without `WSearch` and that the mobile-devices and Work Folders pages fail gracefully. |
| Windows Update | KEPT | KEPT | `wuauserv`, `UsoSvc`, `WaaSMedicSvc`, `BITS`, `TrustedInstaller`, `msiserver`, `sppsvc` are protected and untouched; no restriction policy; reserved storage kept; `cleanup` runs without `/ResetBase`. Test: scan, install an LCU, reboot, uninstall that LCU, and enable .NET 3.5 from Windows Update. |
| Security | KEPT | KEPT | Windows Security app and `SecurityHealthService` untouched. Test: Windows Security opens, all pages render. |
| Defender | KEPT | KEPT | No Defender service or policy key is touched; `feather-telemetry-off` disables WER, not Defender telemetry. Test: real-time protection on, quick scan, definition update. |
| Firewall | KEPT | KEPT | `mpssvc` and `BFE` are protected; no firewall policy is written. Test: domain/private/public profiles, an inbound prompt. |
| Networking | KEPT | KEPT | `Dhcp`, `Dnscache`, `NlaSvc`, `netprofm`, `Wcmsvc`, `Nsi` are protected; no network driver or stack payload is removed. Test: Ethernet, Wi-Fi, DNS, SMB share, VPN client install. |
| Audio | KEPT | AT RISK | Audio services are protected and no driver is removed. Both: Dolby Access (oem) is gone, so Atmos profile setup is lost on Dolby laptops - verify sound still works there. Low-RAM: Media Player and Movies & TV are gone; test mp3/mp4/WAV playback and default-app prompts. |
| Graphics | KEPT | KEPT | No display driver or driver-store removal; `oem` removes an Intel status app, not a driver. Test: resolution changes, GPU driver install, multi-monitor. |
| Device Manager | KEPT | KEPT | `PlugPlay` protected; no driver-store option selected. Test: open, no yellow flags, controller enumerates (XboxGipSvc is a service, not enumeration). |
| Common apps | AT RISK | AT RISK | Store, WebView2 and Win32 are intact. Test: Store install, an MSI, a WebView2 app (e.g. Teams/New Outlook installer), and a .NET 3.5 installer, since the payload is omitted. Low-RAM also test an Xbox-enabled Store game, Office with OneDrive, and a media app install. |
| Sleep/resume | KEPT | KEPT | No power setting; Power service protected; `feather-no-hibernate` not shipped. Test: sleep, modern standby, wake, hibernate if enabled by the user. |
| Restart/shutdown | KEPT | KEPT | No power or boot policy. Test: restart, shutdown, and a Windows Update-triggered reboot after `cleanup`. |
| Recovery | KEPT | KEPT | WinRE payload untouched; `WinREAgent`, `VSS`, System Restore protected; no `/ResetBase`; `Compression: Recovery` is ESD, not WinRE. Test: `reagentc /info` enabled, WinRE boot, Reset this PC keep-files and remove-all. |

## 8. Recommended recipe changes (prioritized)

### P1 - resolve before the next shipped build

1. **Verify controller input for `xbox` in Low-RAM.** Test an Xbox controller
   and Xbox Accessories with a Low-RAM build. If accessory management or
   common controllers fail, remove `xbox` from the Low-RAM recipe (or drop
   `XboxGipSvc` from the option in code). The service matrix already lists this
   as an open question.
2. **Decide the .NET 3.5 story.** Either keep `sources\sxs`
   (`OmitNetFx3SetupPayload: false`) or test and document the Windows Update
   enable path. A silent installer failure is the most likely real-world
   app-install break in both recipes.
3. **Remove `media` from Low-RAM unless a VM test accepts the loss of the only
   bundled player.** It saves disk, not idle RAM (the apps are not resident),
   and it is the largest audio/video UX hit in the set.
4. **Verify Start search under `feather-background-apps` force-deny.** If local
   app search or Settings search breaks, change `LetAppsRunInBackground` to
   `0` (user in control) instead of `2`, because a machine policy greys out
   the user's own Settings toggle.

### P2 - verify in the VM matrix

5. **Low-RAM search:** test Start, Settings and Explorer search with
   `WSearch` disabled, and publish the restore commands in the user docs
   (already required by the contract).
6. **`cleanup`:** after a build, install an LCU, then uninstall it, to prove
   the "updates can still be uninstalled" claim in `OPTIMIZATIONS.md`.
7. **Windows Update after feature removal:** with `recall-feature` removed and
   the component store cleaned, scan, install an update and reboot.
8. **Re-enable sources:** document where users get the payload for `legacy`,
   `xps`, `workfolders` and `recall-feature` (Windows Update or matching
   media), since `/Remove` was used.
9. **MDM:** add a note for `dmwappushservice`, or keep it enabled
   (trigger-start, negligible RAM) so work/school enrollment does not fail.
10. **OneDrive:** document the Office/OneDrive impact of the `onedrive` policy
    in the Low-RAM profile notes.

### P3 - documentation

11. State that `Compression: Recovery` is ESD compression of `install.esd`, not
    the recovery environment, to avoid confusing it with WinRE.
12. Note the Dolby Access removal in `oem`: Atmos profiles cannot be configured;
    audio drivers and services are unaffected.
13. Reconcile the service-task matrix with the shipped task list: the matrix
    lists `PcaPatchDbTask`, `StartupAppTask`, `AitAgent` and
    `Device Information\Device`, and puts `DmClient` under `feather-tasks`,
    while the code disables a different set and puts `DmClient` under
    `feather-lowram-tasks`.
14. Reconcile `feather-options.md`'s "maps broker only when Maps is removed"
    with the double write from `maps` and `feather-legacy-services` (same
    value; the guard should assert the value, not the writer).
15. Note that `oobe` skips the privacy screen and applies defaults; users can
    change the choices later in Settings.

## 9. Open questions

| Question | Why it matters | Status |
| --- | --- | --- |
| Do Xbox controllers and Xbox Accessories work with `XboxGipSvc` disabled? | Input on Low-RAM | UNVERIFIED (matrix open question 4) |
| Does Settings search depend on `WSearch`? | Settings on Low-RAM | UNVERIFIED |
| Does Edge IE mode work without the IE optional feature? | Legacy apps on Low-RAM | UNVERIFIED |
| Does removing BingSearch affect Start search when `search` is not selected? | Future recipe variants | UNVERIFIED |
| Does `feather-background-apps` break Start search on current builds? | Start on both recipes | UNVERIFIED (Microsoft warns it may) |
| Are Windows 11 client service defaults confirmed for `WSearch` and `SysMain`? | Restore commands | UNVERIFIED (matrix open question 1) |

## 10. Sources

- [`feather11-balanced.json`](../../recipes/feather11-balanced.json),
  [`feather11-low-ram.json`](../../recipes/feather11-low-ram.json)
- [`feather-options.md`](../../config/feather-options.md),
  [`guard-policy.json`](../../config/guard-policy.json)
- `src/Tiny11Builder.Core/CleanupCatalog.cs`, `PolicyCatalog.cs`,
  `FeatherCatalog.cs`, `BuildEngine.cs`, `BuildEngine.Cleanup.cs`,
  `DismClient.cs`, `OfflineDataCleaner.cs`, `MediaStager.cs`
- [`privacy-policy-map.md`](privacy-policy-map.md),
  [`service-task-risk-matrix.md`](service-task-risk-matrix.md)
- Microsoft Learn references cited in those two documents.
