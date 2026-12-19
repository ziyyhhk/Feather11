# Low-RAM memory analysis

> **Research snapshot.** The final implemented policy set lives in
> `src/Tiny11Builder.Core/FeatherCatalog.cs` and is summarized in
> `feather/docs/OPTIMIZATIONS.md`. Where this document differs (for example
> option names or which service is disabled), the code and the optimizer
> document are authoritative.

This document inventories what actually consumes memory on an idle Windows 11
desktop, what each consumer does, which ones Feather11 may safely reduce, and
what "low RAM" can honestly mean when Defender, Windows Update, WinRE and the
modern shell are preserved. It is a research and reasoning document. It does
not change any recipe and it does not claim any measurement.

| Field | Value |
| --- | --- |
| Project | Feather11 (`ziyyhhk/Feather11`), fork of `ntdevlabs/tiny11builder` |
| Branch | `feather11-lowram-v0.2.0` |
| Owners (roles) | Windows Memory Manager Researcher (2), Low-RAM Configuration Engineer (4), Background Process Investigator (8), Virtual Memory and Paging Engineer (19), Power Management Engineer (18) |
| Profiles covered | `Balanced`, `Low-RAM` (Feather profile names, not Windows power plans) |
| Contract | [`feather/config/feather-options.md`](../../config/feather-options.md) |
| Date | 2026-12-19 |
| Status | Research complete; qualitative reasoning only |

## 1. Method, sources and conventions

Feather11 only changes what a recipe selects, every change is declarative and
reversible (see `OPTIMIZATIONS.md`), and no performance number is claimed
without a booted VM (`VM-TESTING.md`). The same rule applies here: this
document describes memory *categories* and *directions*, never amounts.

Sources:

- [REQ] Microsoft Learn - *Windows 11 requirements*: <https://learn.microsoft.com/en-us/windows/whats-new/windows-11-requirements>
- [WS] Microsoft Learn - *Working Set*: <https://learn.microsoft.com/en-us/windows/win32/memory/working-set>
- [PMU] Microsoft Learn - *Process Memory Usage Information*: <https://learn.microsoft.com/en-us/windows/win32/psapi/process-memory-usage-information>
- [POOL] Microsoft Learn - *Memory Pools*: <https://learn.microsoft.com/en-us/windows/win32/memory/memory-pools>
- [PF] Microsoft Learn - *Introduction to the page file*: <https://learn.microsoft.com/en-us/troubleshoot/windows-client/performance/introduction-to-the-page-file>
- [MEMLIM] Microsoft Learn - *Memory Limits for Windows and Windows Server Releases*: <https://learn.microsoft.com/en-us/windows/win32/memory/memory-limits-for-windows-releases>
- [RAMMAP] Microsoft Learn (Sysinternals) - *RAMMap*: <https://learn.microsoft.com/en-us/sysinternals/downloads/rammap>
- [DWM] Microsoft Learn - *Desktop Window Manager*: <https://learn.microsoft.com/en-us/windows/win32/dwm/dwm-overview>
- [SEARCH] Microsoft Learn - *Windows Search overview*: <https://learn.microsoft.com/en-us/windows/win32/search/-search-3x-wds-overview>
- [MDEF] Microsoft Learn - *Microsoft Defender Antivirus in Windows overview*: <https://learn.microsoft.com/en-us/defender-endpoint/microsoft-defender-antivirus-windows>
- [WU] Microsoft Learn - *How Windows Update works*: <https://learn.microsoft.com/en-us/windows/deployment/update/how-windows-update-works>
- [DIAG] Microsoft Learn - *Configure Windows diagnostic data in your organization*: <https://learn.microsoft.com/en-us/windows/privacy/configure-windows-diagnostic-data-in-your-organization>
- [CONN] Microsoft Learn - *Manage connections from Windows 10 and Windows 11 operating system components to Microsoft services*: <https://learn.microsoft.com/en-us/windows/privacy/manage-connections-from-windows-operating-system-components-to-microsoft-services>
- [WIDGETS] Microsoft Learn - *NewsAndInterests Policy CSP*: <https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-newsandinterests>
- [ONEDRIVE] Microsoft Learn - *Overview of OneDrive in Microsoft 365*: <https://learn.microsoft.com/en-us/sharepoint/onedrive-overview>
- [MMAGENT] Microsoft Learn - *Get-MMAgent*: <https://learn.microsoft.com/en-us/powershell/module/mmagent/get-mmagent>
- [MS] Microsoft Learn - *Modern Standby*: <https://learn.microsoft.com/en-us/windows-hardware/design/device-experiences/modern-standby>
- [PCFG] Microsoft Learn - *Powercfg command-line options*: <https://learn.microsoft.com/en-us/windows-hardware/design/device-experiences/powercfg-command-line-options>
- [WINRE] Microsoft Learn - *Windows Recovery Environment (Windows RE)*: <https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/windows-recovery-environment--windows-re--technical-reference>
- [FEATHER] Repository contract - `feather/config/feather-options.md`, `feather/docs/OPTIMIZATIONS.md`, `feather/docs/ACCEPTANCE.md`, `src/Tiny11Builder.Core/FeatherCatalog.cs`
- [VM] Repository procedure - `feather/docs/VM-TESTING.md`

Conventions used in this document:

- **`UNMEASURED`** means no figure exists for Feather11. No VM was booted for
  this research, so every per-process amount is `UNMEASURED`. There are no MB
  values in this document except the ones Microsoft itself documents (the 4 GB
  Windows 11 minimum and the commit-limit formula). That is deliberate.
- **`UNVERIFIED`** means the claim was not confirmed against a Microsoft
  primary source in this pass, or is reasoning that no measurement has
  confirmed. The closest documented fact is given where one exists.
- Process-name-to-role mappings (for example which executable hosts the Start
  menu) are stated as they appear on Windows 11 and marked `UNVERIFIED` when no
  Microsoft document fetched here names them explicitly.
- Restore commands assume an elevated prompt and the documented startup class
  (`auto`, `demand`, `disabled`).

## 2. Where a process's memory actually goes

Before comparing contributors, the categories must be separated. They overlap
on purpose, which is exactly why they cannot be added naively.

| Category | Documented meaning | Reclaimable under pressure? |
| --- | --- | --- |
| Working set | The pages of a process that are currently resident in physical memory; only pageable allocations are included [WS] | Partly: the memory manager trims working sets to create available memory [WS] |
| Private bytes / private commit | Committed virtual memory used by one process only. It is backed by RAM or by the pagefile; the PSAPI "pagefile" field is how much is set aside for the process in the paging file [PMU] | No: it stays committed until the process releases it, even if its pages are paged out |
| Shared / mapped | Pages mapped into more than one process (system DLLs, mapped files, section objects). Each process's working set counts them [WS] | Yes, they are file-backed and re-readable |
| System cache / standby | File data kept in RAM after use, held on standby lists. RAMMap exposes it per file and per priority [RAMMAP] | Yes: standby pages are repurposed. Dirty ("modified") pages must be written to their backing store first [WS] |
| Commit charge | Total memory "promised" to processes and the kernel; backed by RAM plus pagefiles [PF] | No: it is a promise, not occupancy |
| Commit limit | Installed RAM plus all pagefiles; the maximum commit charge the system can support [PF] | Grows only if the pagefile grows |
| Memory compression | Pages stored compressed in RAM instead of being written to the pagefile; page combining deduplicates identical pages [MMAGENT] | Yes: compressed pages are expanded on access, at a CPU cost |
| Kernel pools | Paged and nonpaged pool allocated by the kernel and drivers; nonpaged pool is always resident [POOL] | Paged pool yes, nonpaged pool no |

Two consequences:

1. **Working sets overlap.** Summing every process's working set double-counts
   shared DLL and mapped-file pages. Task Manager's process list is a per-process
   view, not a partition of RAM.
2. **Commit is not occupancy.** A suspended app can keep its private commit
   while its working set is trimmed to almost nothing. It still consumes the
   commit limit and may occupy compressed memory.

## 3. Contributors at a glance

Presence of each process at an idle signed-in desktop is expected but
`UNVERIFIED` until a VM run records it (see `VM-TESTING.md`).

| Contributor | Main memory category | Essential for documented Feather11 requirements? | Shipped Feather11 action |
| --- | --- | --- | --- |
| Desktop Window Manager | Working set + GPU surfaces | Yes (shell/UI) | None |
| Explorer | Working set, shared DLLs | Yes (shell) | None; only artificial delays trimmed |
| StartMenuExperienceHost | Working set (XAML) | Yes (Start menu) | None |
| ShellExperienceHost | Working set (XAML) | Partly (shell UI) | None |
| SearchHost / SearchIndexer | Working set + index cache | No | Balanced: kept, web search off. Low-RAM: `WSearch` disabled |
| Microsoft Defender (MsMpEng) | Private working set + mapped signatures + driver pool | Yes | None |
| Windows Update (wuauserv/UsoSvc/TiWorker) | Demand-start working set; servicing peaks | Yes | None |
| Widgets / Copilot | Packaged-app working set and commit | No | Disabled by policy in both profiles |
| Background packaged apps | Commit (often suspended) + trimmed working sets | No | Apps trimmed; background execution denied in Low-RAM |
| Startup apps | Private working sets | No | None; user-controlled |
| Scheduled tasks | Transient processes | Mostly no | Reviewed allowlist disabled by XML edit |
| DiagTrack | svchost working set + buffers | No | Disabled by `feather-telemetry-off` |
| OneDrive / cross-device sync | Working set + file cache | No | Sync policy off; activity/cross-device clipboard off |
| Memory compression | Compressed pages inside "in use" | Keep enabled | None (deliberately) |
| Standby / file cache | Cached file pages (counts as available) | Default behavior | None (deliberately) |
| Paging / pagefile | Commit backing on disk | Yes | None |

## 4. Contributor analysis

Each entry uses the same fields: what it does, where its memory goes, whether
it is essential for the documented Feather11 requirements, what Feather11 can
safely reduce, what breaks, how to measure it in a VM, and how to restore it.
All amounts are `UNMEASURED`. The reusable measurement commands are in §7.

### 4.1 Shell and desktop

#### Desktop Window Manager (`dwm.exe`)

| Field | Detail |
| --- | --- |
| What it does | Composes the desktop: windows draw to off-screen surfaces which DWM renders into the desktop image. It runs as a Windows service and enables visual effects and high-resolution support [DWM]. |
| Where memory goes | Its own working set (private + shared with the display driver), plus GPU/video memory for the composition surfaces [DWM]. GPU memory is not part of the RAM working set; the exact split is `UNVERIFIED`. |
| Essential? | Yes. Windows 11's shell and many apps depend on composition. There is no supported way to run the Windows 11 shell without DWM. |
| Safe to reduce? | Nothing directly. Fewer/smaller windows and a lower resolution change surface sizes, not the process itself. Visual effects are a cosmetic setting; Feather11 explicitly keeps animations (see `OPTIMIZATIONS.md`). |
| What breaks | Disabling or removing DWM breaks the shell and app rendering. |
| Measure in VM | `Get-Process dwm` (working set, private bytes) and `\Process(dwm)\Working Set`; note that GPU usage needs a different tool and is out of scope. |
| Restore | Nothing to restore in shipped profiles. If effects were changed: Settings > Accessibility > Visual effects. |

#### Explorer (`explorer.exe`)

| Field | Detail |
| --- | --- |
| What it does | The Windows shell process: desktop, taskbar, File Explorer windows. (Process-to-role mapping `UNVERIFIED` against a fetched Microsoft document in this pass.) |
| Where memory goes | Working set with many shared shell DLL pages, plus private state per window. Opening many folders grows it; closing windows releases most of it. |
| Essential? | Yes. No shell, no usable desktop. |
| Safe to reduce? | Feather11 does not remove or disable Explorer. `feather-shell-responsiveness` only removes artificial delays (`StartupDelayInMSec`, `MenuShowDelay`) [FEATHER]. |
| What breaks | Restarting or killing Explorer removes the taskbar and desktop until it restarts. |
| Measure in VM | `Get-Process explorer`; compare before/after opening a folder window to see the private-vs-shared split. |
| Restore | Relaunch `explorer.exe`; delete the `Serialize`/`MenuShowDelay` values to restore defaults. |

#### StartMenuExperienceHost (`StartMenuExperienceHost.exe`)

| Field | Detail |
| --- | --- |
| What it does | Hosts the Start menu experience (XAML). Mapping `UNVERIFIED` against a fetched Microsoft document. |
| Where memory goes | Working set dominated by the shared XAML framework plus private menu-model data. The process may be suspended when Start is closed; exact state `UNVERIFIED`. |
| Essential? | Yes for the Start menu as delivered. |
| Safe to reduce? | Nothing targeted. Replacing Start with a third-party tool is out of scope and not done by Feather11. |
| What breaks | Killing it closes Start; it restarts automatically. |
| Measure in VM | `Get-Process StartMenuExperienceHost`; also record whether it is suspended (`Get-CimInstance Win32_Process` state is not exposed; check via Task Manager status column). |
| Restore | It restarts on demand; re-register the package with `Add-AppxPackage -Register` from its manifest if broken. |

#### ShellExperienceHost (`ShellExperienceHost.exe`)

| Field | Detail |
| --- | --- |
| What it does | Hosts parts of the shell UI such as flyouts and pickers (mapping `UNVERIFIED`). |
| Where memory goes | Working set with shared XAML framework pages; transient during flyouts. |
| Essential? | Partly. Some shell UI degrades without it. It is not on any removal path. |
| Safe to reduce? | Nothing targeted. |
| What breaks | Missing flyouts/UI elements if killed or removed. |
| Measure in VM | `Get-Process ShellExperienceHost`. |
| Restore | Restarts on demand; package re-register if broken. |

#### SearchHost and SearchIndexer (`SearchHost.exe`, `SearchIndexer.exe` under `WSearch`)

| Field | Detail |
| --- | --- |
| What it does | Windows Search is a desktop search platform. The Windows Search service (WSS) organizes an index, runs as a LocalSystem service for all users, and deliberately throttles indexing on low memory availability, high I/O, high CPU, low battery and low disk [SEARCH]. `SearchHost.exe` is the search UI (mapping `UNVERIFIED`). |
| Where memory goes | The indexer keeps catalog and property-cache data; the index itself is file-backed and appears as standby/file cache too. The UI process is a normal XAML working set. |
| Essential? | No. The contract keeps local search functional but does not require indexing [FEATHER]. Low-RAM explicitly disables `WSearch`. |
| Safe to reduce? | Balanced keeps `WSearch` and only turns off web/cloud search policies [FEATHER]. Low-RAM disables `WSearch` and `SysMain`; Start-menu search still opens but indexed local results degrade (documented tradeoff in `OPTIMIZATIONS.md`). |
| What breaks | Without `WSearch`: slower/incomplete local results, no Outlook/File Explorer index-backed search, no index maintenance. Without `SysMain`: prefetching stops. |
| Measure in VM | `Get-Service WSearch,SysMain`; `Get-Process SearchHost,SearchIndexer`; index size in Control Panel > Indexing Options (`UNVERIFIED` exact UI path on this build); sample during and after a file copy. |
| Restore | `sc config WSearch start= auto` and `sc config SysMain start= auto`, then `Start-Service`. Rebuild the index from Indexing Options. |

### 4.2 Security, servicing and telemetry

#### Microsoft Defender Antivirus (`MsMpEng.exe`, `MpDefenderCoreService.exe`, `NisSrv.exe`, `WdFilter` driver)

| Field | Detail |
| --- | --- |
| What it does | Built-in anti-malware: real-time protection, scans, remediation, signature updates. The service is `WinDefend`, the core service is `MdCoreSvc`, the network inspection service is `WdNisSvc` [MDEF]. |
| Where memory goes | `MsMpEng` private working set plus mapped signature files (shared file-backed pages), kernel driver allocations in nonpaged/paged pool [POOL], and peaks during scans or signature updates. The split is `UNVERIFIED` per process. |
| Essential? | Yes. Defender is explicitly preserved by the brief and protected by the Feather guard [FEATHER]. |
| Safe to reduce? | Nothing. Feather11 must not disable, restrict or remove it. See the "do not touch" list in §6. |
| What breaks | Removing or disabling it loses malware protection, Windows Security status, and update servicing of signatures. |
| Measure in VM | `Get-Process MsMpEng,MpDefenderCoreService,NisSrv`; `Get-MpComputerStatus`; sample every 5 s during a quick scan and during a signature update. Defender's own performance analyzer is documented for scan impact [MDEF]. |
| Restore | Nothing to restore in shipped profiles. If changed manually: `sc config WinDefend start= auto` and restart; re-enable real-time protection in Windows Security. |

#### Windows Update (`wuauserv`, `UsoSvc`, `TiWorker`/`TrustedInstaller`, `BITS`)

| Field | Detail |
| --- | --- |
| What it does | Scans, downloads, installs and commits updates. The Orchestrator schedules scans and the arbiter drives download/install; CBS/TrustedInstaller performs servicing [WU]. `wuauserv`, `UsoSvc`, `WaaSMedicSvc`, `BITS`, `TrustedInstaller` and `msiserver` are protected in Feather11 [FEATHER]. |
| Where memory goes | Mostly demand-start service working sets. `TiWorker` and CBS can hold large servicing working sets during an update install; downloaded payloads also land in the file cache. These are transient peaks, not idle cost. |
| Essential? | Yes. Windows Update and servicing are required and protected [FEATHER]. |
| Safe to reduce? | Nothing in shipped recipes. No Windows Update restriction policy is written (`defenderDisabled` and `updateBlocked` absent in the acceptance audit) [FEATHER]. |
| What breaks | Disabling any part stops security updates, Defender signature delivery and feature upgrades. |
| Measure in VM | `Get-Service wuauserv,UsoSvc,BITS,TrustedInstaller`; `Get-Process TiWorker,MoUsoCoreWorker,TrustedInstaller` sampled during a manual scan; record pagefile I/O at the same time. |
| Restore | `sc config wuauserv start= demand`, `sc config UsoSvc start= auto` (or the documented defaults), delete any policy under `Policies\Microsoft\Windows\WindowsUpdate`, `gpupdate /force`. |

#### DiagTrack (Connected User Experiences and Telemetry)

| Field | Detail |
| --- | --- |
| What it does | Collects diagnostic data events and logs, managed by the Connected User Experiences and Telemetry component [DIAG]. |
| Where memory goes | svchost working set plus in-memory event buffers. Events also queue on disk, which shows up as file cache. |
| Essential? | No. It is not part of the preserved security/servicing requirements. |
| Safe to reduce? | Already done: `feather-telemetry-off` sets `AllowTelemetry=0` and `DiagTrack` to disabled [FEATHER]. Note: diagnostic data off is fully honored only on Enterprise/Education/Server; Pro is documented as minimum Required data, so the service disable is what actually stops it on Pro [DIAG][FEATHER]. |
| What breaks | Optional diagnostics, feedback flows and some telemetry-dependent experiences. Windows Update and Defender keep functioning; their required diagnostics are separate. |
| Measure in VM | `Get-Service DiagTrack`; find its process via `Get-CimInstance Win32_Service -Filter "Name='DiagTrack'"` and sample that PID; also watch disk writes to `ProgramData\Microsoft\Diagnosis`. |
| Restore | `sc config DiagTrack start= auto` and `Start-Service DiagTrack`; delete the `AllowTelemetry` policy value or set it to the Windows default. |

### 4.3 Apps and background activity

#### Widgets / Copilot

| Field | Detail |
| --- | --- |
| What it does | Widgets is the taskbar feeds board (News and Interests / DSH); its policy is `AllowNewsAndInterests` under `Policies\Microsoft\Dsh` [WIDGETS]. Copilot is the Windows AI assistant surface; Feather writes `TurnOffWindowsCopilot`, `DisableAIDataAnalysis` and hides the taskbar button [FEATHER]. |
| Where memory goes | Packaged-app processes and their commit. Suspended apps keep commit while their working set is trimmed; when the board or Copilot pane is open, content processes (including WebView2, which stays installed because `edge-files` removal is forbidden) grow. |
| Essential? | No. |
| Safe to reduce? | Both are already disabled by policy in Balanced and Low-RAM, and preinstalled Copilot apps are removed by the recipe [FEATHER]. |
| What breaks | The Widgets board and Copilot button/pane are unavailable until re-enabled. Store apps may prompt to install. |
| Measure in VM | `Get-AppxPackage *WebExperience*`, `Get-Process *Widget*`, and the policy values `HKLM\SOFTWARE\Policies\Microsoft\Dsh\AllowNewsAndInterests` and `...\WindowsCopilot\TurnOffWindowsCopilot`. |
| Restore | Delete the policy values (or set `AllowNewsAndInterests=1`), reinstall the apps from the Store, reboot. |

#### Background packaged apps

| Field | Detail |
| --- | --- |
| What it does | Preinstalled and provisioned UWP/WinUI apps that run background tasks, receive push updates and sometimes show live content. |
| Where memory goes | Mostly commit: a suspended app keeps private commit and possibly compressed pages while its working set is trimmed. When activated it gains a working set again. Shared framework packages (XAML, WinUI) are mapped by many apps at once. |
| Essential? | No. Foreground apps and notifications must keep working [FEATHER]. |
| Safe to reduce? | The recipes remove a reviewed set of provisioned apps (the acceptance audit counted 32 vs 47) and Low-RAM additionally sets `LetAppsRunInBackground=2` plus `GlobalUserDisabled=1` [FEATHER]. Microsoft documents that Search and some apps may not behave as expected, which is why that option is Low-RAM only [FEATHER]. |
| What breaks | Background updates, background notifications and some app behaviors. Users can re-enable per-app permissions in Settings. |
| Measure in VM | `Get-AppxPackage | Measure-Object`; `Get-Process | Where-Object { $_.Path -like '*WindowsApps*' }`; RAMMap Processes/Use Counts to see how much is suspended commit vs resident [RAMMAP]. |
| Restore | Settings > Privacy & security > Background apps; delete the `AppPrivacy` policy and `GlobalUserDisabled`; reinstall apps from the Store. |

#### Startup apps

| Field | Detail |
| --- | --- |
| What it does | Programs launched at sign-in from `Run`/`RunOnce` keys and the Startup folders. |
| Where memory goes | Private working sets of ordinary user processes; also file cache of their binaries. |
| Essential? | No. The acceptance audit recorded the same 2 + 1 entries as the baseline [FEATHER]. |
| Safe to reduce? | Feather11 does not remove entries; `feather-shell-responsiveness` removes the artificial startup delay so they start immediately instead of slowly [FEATHER]. Users decide what to keep. |
| What breaks | Disabling an entry stops that app auto-starting. |
| Measure in VM | `Get-CimInstance Win32_StartupCommand | Select-Object Name,Command,Location,User`; then sample each process's working set after sign-in. |
| Restore | Settings > Apps > Startup toggles, or re-add the Run value. |

#### Scheduled tasks

| Field | Detail |
| --- | --- |
| What it does | The Task Scheduler service (`Schedule`) runs periodic maintenance, updates, scans, telemetry and app tasks. |
| Where memory goes | The scheduler itself is small; the tasks are transient processes whose working sets come and go, and their binaries stay in file cache. A task that keeps a process alive (e.g. an updater) costs more than one that exits. |
| Essential? | Mostly no, but some tasks are: Defender scans/updates, Windows Update servicing, storage maintenance, certificate and time tasks. Feather11 only disables a reviewed allowlist: Compatibility Appraiser, ProgramDataUpdater, CEIP Consolidator/UsbCeip, WER QueueReporting, Autochk Proxy, and in Low-RAM Feedback Hub and Disk Diagnostic tasks [FEATHER]. |
| Safe to reduce? | Exactly that allowlist, in place, by rewriting the XML `Enabled` value to `false`. Files are kept. |
| What breaks | The corresponding telemetry uploads and diagnostics stop. Restore is a one-value flip. |
| Measure in VM | `Get-ScheduledTask | Where-Object State -ne 'Ready'`; `schtasks /query /fo LIST /v`; match running task PIDs to processes and sample them. |
| Restore | Set `<Enabled>true</Enabled>` in `C:\Windows\System32\Tasks\<task path>` [FEATHER]. |

#### OneDrive / cross-device sync

| Field | Detail |
| --- | --- |
| What it does | The OneDrive sync client syncs cloud files locally, with Files On-Demand placeholders for undownloaded content [ONEDRIVE]. Cross-device clipboard and activity history send data between devices [CONN][FEATHER]. |
| Where memory goes | `OneDrive.exe` working set, sync metadata, and a large share of file cache for downloaded content. Placeholder files themselves take almost no data cache. |
| Essential? | No. |
| Safe to reduce? | The recipe's `onedrive` option sets `DisableFileSyncNGSC=1` (binaries retained); `onedrive-files` removal is forbidden [FEATHER]. `feather-activity-history` disables activity publish/upload and cross-device clipboard, keeping local clipboard history [FEATHER]. |
| What breaks | No OneDrive sync or backup prompts; activity history and clipboard roaming stop. Local files are untouched. |
| Measure in VM | `Get-Process OneDrive`; `Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive'`; the activity/clipboard values listed in `FeatherCatalog.PoliciesFor`. |
| Restore | Delete the `DisableFileSyncNGSC` value, start OneDrive and sign in; reset the activity/clipboard values to the Windows defaults. |

### 4.4 Memory manager and storage

#### Memory compression

| Field | Detail |
| --- | --- |
| What it does | The memory manager compresses cold pages into a store in RAM instead of writing them to the pagefile, and can combine identical pages (page combining is reported by `Get-MMAgent` [MMAGENT]). Task Manager's memory composition shows compressed memory as part of "in use". |
| Where memory goes | Compressed pages occupy physical RAM inside the "in use" total (exact owner process `UNVERIFIED`). They are reclaimable: a page is decompressed back into a working set on access. |
| Essential? | Treat as a do-not-disable memory-manager feature. It trades some CPU for less pagefile I/O, which matters most exactly at 2-4 GB. |
| Safe to reduce? | No. Feather11 does not change it and should not. |
| What breaks | Disabling compression or page combining tends to increase pagefile traffic and disk I/O on low-RAM systems (`UNVERIFIED` magnitude). |
| Measure in VM | `Get-MMAgent`; Task Manager Performance > Memory composition; discover the exact compression counters with `Get-Counter -ListSet Memory` (counter names vary by build, `UNVERIFIED`). RAMMap Use Counts shows page categories [RAMMAP]. |
| Restore | `Enable-MMAgent -PageCombining` (and the memory-compression setting if it was turned off) from an elevated prompt [MMAGENT]. |

#### Standby / file cache

| Field | Detail |
| --- | --- |
| What it does | Keeps recently used file data in RAM so re-reads are fast. Standby pages are on prioritized lists; modified pages are dirty and must be flushed before reuse [WS][RAMMAP]. |
| Where memory goes | File-backed standby pages. They count as *available* memory because they can be repurposed, not as pressure [VM]. |
| Essential? | This is default Windows behavior and should not be "optimized away". |
| Safe to reduce? | No benefit. Emptying the standby list is a classic placebo that makes the next app launch slower. Feather11 does not touch it. |
| What breaks | Nothing breaks, but performance drops after tools that purge the standby list. |
| Measure in VM | RAMMap Priority Summary and File Summary [RAMMAP]; `Get-Counter '\Memory\Standby Cache Normal Priority Bytes','\Memory\Standby Cache Reserve Bytes','\Memory\Modified Page List Bytes'`. |
| Restore | Nothing to restore; the system manages it. |

#### Paging / pagefile

| Field | Detail |
| --- | --- |
| What it does | Backs committed memory on disk, lets modified pages leave RAM, supports kernel crash dumps, and extends the commit limit [PF]. |
| Where memory goes | Not RAM at all: the pagefile is the backing store. The commit limit is RAM plus all pagefiles [PF]. Usage is measured as committed bytes and pagefile bytes in use. |
| Essential? | Yes for reliability, crash dumps, VSS-style operations and any app that reserves large commit. Feather11 protects `VSS` and does not configure the pagefile [FEATHER]. |
| Safe to reduce? | Shrinking it is a tradeoff, not a free win: a small pagefile lowers the commit limit; if commit is exhausted, the system can freeze or apps fail [PF]. System-managed files also auto-grow when commit reaches 90 percent of the limit, if disk allows [PF]. |
| What breaks | Disabling the pagefile can break apps with large reservations and loses crash dumps. |
| Measure in VM | `Get-CimInstance Win32_PageFileUsage | Select-Object Name,AllocatedBaseSize,CurrentUsage,PeakUsage`; `Get-Counter '\Memory\Commit Limit','\Memory\Committed Bytes','\Memory\Pages Input/sec','\Memory\Pages Output/sec'`. |
| Restore | System Properties > Advanced > Performance Settings > Advanced > Virtual memory > "Automatically manage paging file size for all drives". |

### 4.5 Power management notes

Power decisions change when memory is touched, not how much sits idle.

- **Hibernation / fast startup.** `powercfg /hibernate off` removes `hiberfil.sys`
  and disables fast startup; `powercfg /hibernate /type reduced` keeps a smaller
  hiberfile that only supports hiberboot [PCFG]. This changes disk footprint
  and boot behavior, not idle RAM. Boot-time comparisons must use a full
  restart, as `VM-TESTING.md` prescribes [VM].
- **Modern Standby (S0 low-power idle).** On Modern Standby systems the OS keeps
  running background work with the screen off, waking for network and
  maintenance activity [MS]. It affects battery, thermals and background
  memory activity, not the idle desktop figure. Measure with
  `powercfg /sleepstudy` [PCFG].
- **Power plans.** Balanced vs High performance changes CPU frequency and
  throttling, not the idle memory inventory in any documented way. Feather11
  does not change power plans, and the `Power` service is protected [FEATHER].
- **Measurement hygiene.** Use `powercfg /a`, `/requests`, `/energy` and
  `/sleepstudy` [PCFG] to record the VM's power state alongside any memory run,
  so a comparison is not spoiled by Modern Standby activity or a pending
  wake timer.

## 5. Why "Task Manager total" is not memory pressure

The single "In use" number in Task Manager is a composition of physical RAM:
active private working sets, shared pages counted once, the compression store,
and kernel allocations, with standby/file cache treated as available. It is a
useful picture but a poor decision metric:

- **Process sums double-count.** Every process working set includes shared
  DLL/mapped pages [WS], so adding process columns exceeds real RAM use.
- **"In use" includes reclaimable things.** Compressed pages and trimmable
  working sets are part of it, yet the memory manager can reclaim them [WS].
- **Low available memory is not automatically bad.** If the difference is
  standby cache, it is cached file data serving future reads, not pressure
  [RAMMAP][VM].
- **Commit is the failure mode.** Apps fail when commit charge approaches the
  commit limit [PF], even if Task Manager looks moderate, because commit counts
  promises, not resident pages.
- **Averages hide peaks.** Windows Update's `TiWorker`, Defender scans and
  indexer crawls spike and recede within minutes.

Report these instead, in one table per run (the same definitions are used in
`VM-TESTING.md` [VM]):

| Report | How to read it | Tool |
| --- | --- | --- |
| Available memory (MB) | Physical RAM usable right now, including reclaimable standby | `\Memory\Available MBytes` |
| Committed memory (MB) | Commit charge: promises backed by RAM or pagefile | `\Memory\Committed Bytes` |
| Commit limit (MB) | RAM + pagefiles; the ceiling for commit | `\Memory\Commit Limit` |
| Commit pressure (%) | Committed / limit; the real "out of memory" risk | `\Memory\% Committed Bytes In Use` |
| Compression (MB) | Pages held compressed instead of paged out | Task Manager composition; discover counters via `Get-Counter -ListSet Memory` |
| Standby/cache (MB) | Reclaimable file cache; high is good | `\Memory\Standby Cache Normal Priority Bytes`, RAMMap [RAMMAP] |
| Modified pages (MB) | Dirty pages waiting to be written | `\Memory\Modified Page List Bytes` |
| Hard page faults | Faults requiring disk reads: the thrash signal | `\Memory\Pages Input/sec` |
| Pagefile activity | Reads/writes to the pagefile | `\Memory\Pages Output/sec` plus `Win32_PageFileUsage` |
| Kernel pools (MB) | Driver/kernel allocations; nonpaged is always resident | `\Memory\Pool Paged Bytes`, `\Memory\Pool Nonpaged Bytes` [POOL] |
| Per-process private (MB) | What a process really holds, excluding shared pages | `Get-Process ... PrivateMemorySize64` [PMU] |

## 6. Feasibility of 2 GB, 3 GB and 4 GB

> **UNVERIFIED reasoning.** Everything in this section is inference from
> documented facts. No Feather11 image was booted for this research, so these
> are not test results and no number below is a measurement.

### What Microsoft documents

- [REQ] states the Windows 11 hardware requirement as **4 GB or greater** of
  memory, for physical machines and VMs alike (a VM also needs two or more
  virtual processors, generation 2, Secure Boot and a virtual TPM).
- [MEMLIM] shows the architectural ceiling is far higher (Windows 11 Pro x64
  supports up to 2 TB). The 4 GB figure is therefore a **support floor**, not
  a capability limit.
- [PF] defines commit limit = installed RAM + pagefiles. With 2 GB RAM and no
  pagefile the limit is barely above 2 GB; with a 2 GB pagefile it is roughly
  4 GB. That arithmetic is documented, but whether Feather11 fits is not.

### What follows, and what does not

What follows: 4 GB is the only configuration Microsoft supports; below it you
are on your own for supportability. What does **not** follow:

- It does **not** follow that under 4 GB Windows cannot boot. The minimum is a
  support and setup policy, and modified images are already outside Microsoft
  support [FEATHER].
- It does **not** follow that 4 GB is comfortable. The minimum says nothing
  about Defender scans, cumulative updates, browsers, or the modern shell's
  appetite.
- It does **not** follow that a Feather11 idle figure at 4 GB (or 2 GB) will
  meet the 700 MB / 500 MB targets in `ACCEPTANCE.md`. Those targets are
  `UNMEASURED` and the acceptance report makes no RAM claim.
- It does **not** follow that a "boots at 2 GB" observation is usable at
  2 GB. Booting and working are different claims.

### Reasoning per size, with the preserved stack

The preserved stack matters: Defender is resident, Windows Update is
demand-start but spikes, the shell (DWM, Explorer, Start/Search hosts) is
always there, and WinRE is only resident when recovery is booted.

| RAM | Reasoning inside the documented facts | Confidence |
| --- | --- | --- |
| 4 GB | The supported floor. An idle desktop with the shell and Defender should fit, with little headroom; the pressure peak is the first minutes after boot (Defender update, Update scan, indexer) and any browser session. Whether Feather11's targets are met here is `UNMEASURED`. This is exactly the size `VM-TESTING.md` requires for the primary comparison [VM]. | Documented minimum; behavior `UNVERIFIED` |
| 3 GB | Below the documented minimum by 1 GB. Setup may or may not block it (`UNVERIFIED`; the shipped recipes do not select the hardware bypass). If it boots: light desktop work is plausible with active trimming and compression; cumulative updates and Defender scans are likely to push commit toward the limit and force heavy pagefile I/O. Memory compression [MMAGENT] helps latency but costs CPU. | `UNVERIFIED` |
| 2 GB | Half the documented minimum. The x64 kernel, shell and Defender all have a resident floor that has never been measured here; a browser alone commonly reserves more commit than is comfortable. Expect boot *maybe*, sustained multi-app use *no*; commit exhaustion (freezes, app allocation failures [PF]) is the realistic failure mode before "no boot". | `UNVERIFIED`, expected not usable |

Two extra facts sharpen the reasoning:

- **WinRE is a recovery-time cost, not an idle cost.** It boots as a RAM disk
  and needs contiguous memory holding the entire `winre.wim` [WINRE]. Whether a
  2 GB VM can even enter recovery with a full WinRE image is `UNVERIFIED` and
  depends on the image size, which is `UNMEASURED`.
- **The indexer already yields.** Windows Search throttles or pauses on low
  memory availability [SEARCH], so it will not single-handedly exhaust a 2 GB
  system; Defender and user apps are the likelier pressure sources.

What would settle all of this: the `VM-TESTING.md` procedure at 4096 MB
(required) and a repeat at 2048/3072 MB, measuring available, committed, commit
limit, compression, standby and pagefile I/O over a 10-minute idle window plus
a fixed light workload, and recording any resource-exhaustion events. Until
those JSON reports exist, every cell is `UNMEASURED`.

## 7. What must not be touched

This list restates the [FEATHER] guard from a memory perspective: these
components cost RAM but are the reason the image is still a supported, secure,
recoverable and usable Windows. Disabling them to save memory is rejected on
purpose.

| Area | Must stay intact (examples) | Why |
| --- | --- | --- |
| Security | `WinDefend`, `MdCoreSvc`, `WdFilter`, `WdNisSvc`, `SecurityHealthService`, `Sense`, `EventLog`, `mpssvc`, `BFE`; Secure Boot/TPM state [FEATHER] | Malware protection, firewall, auditing. Defender is preserved by the brief. |
| Servicing | `wuauserv`, `UsoSvc`, `WaaSMedicSvc`, `BITS`, `TrustedInstaller`, `msiserver`, `sppsvc`; WinSxS/component store [FEATHER] | Security updates and feature servicing. `/ResetBase` and Core pruning are rejected because they are irreversible (`OPTIMIZATIONS.md`). |
| Recovery | `WinREAgent`, WinRE payload and recovery partition, `VSS`, System Restore, boot files/BCD [FEATHER][WINRE] | Recovery from a broken boot. WinRE is serviced by rollups [WINRE]. |
| Drivers and devices | `PlugPlay`, `DcomLaunch`, driver store, INF payloads, WDDM display drivers [FEATHER] | Hardware support, including DWM's composition [DWM]. |
| Networking | `Dhcp`, `Dnscache`, `NlaSvc`, `netprofm`, `Wcmsvc`, `Nsi`, firewall [FEATHER] | Connectivity and updates. |
| Audio / input | `Audiosrv`, `AudioEndpointBuilder`, `TabletInputService`, `camsvc` [FEATHER] | Sound, pen/touch, camera. |
| Activation and licensing | `sppsvc`, `ClipSVC`, `SoftwareProtectionPlatform`/`SPP` registry, `Winlogon` [FEATHER] | Windows stays activated and bootable. |
| Shell and UI | `explorer`, `StartMenuExperienceHost`, `ShellExperienceHost`, DWM, `Themes`, `CoreMessagingRegistrar`, `StateRepository`, `AppXSvc`, `gpsvc`, `ProfSvc`, `UserManager`, `BrokerInfrastructure`, `SystemEventsBroker` [FEATHER] | A modern, usable Windows 11 interface. |
| Notifications | `WpnService`, `WpnUserService` [FEATHER] | Push notifications and app toasts. |
| Power | `Power` service; don't strip hibernate/Modern Standby support blindly [FEATHER][MS] | Sleep, battery, thermal behavior. |
| Memory manager | Don't disable memory compression or page combining; don't set the pagefile to none [PF][MMAGENT] | Reliability under pressure, crash dumps. |
| Boot | Don't remove WOW64, .NET, IME, speech or print payloads; don't select `Flavor: Core` [FEATHER] | Compatibility, accessibility, and the ability to boot and service. |

## 8. Measurement appendix for a VM run

Run elevated in the guest after the settling steps in `VM-TESTING.md` [VM].
These commands produce observations; they do not produce a benchmark until the
same procedure is repeated for baseline and Feather11 and recorded in JSON.

```powershell
# 1. System-level counters (the pressure picture, not a process total)
Get-Counter '\Memory\Available MBytes', '\Memory\Committed Bytes', '\Memory\Commit Limit',
            '\Memory\% Committed Bytes In Use', '\Memory\Standby Cache Normal Priority Bytes',
            '\Memory\Modified Page List Bytes', '\Memory\Pages Input/sec', '\Memory\Pages Output/sec',
            '\Memory\Pool Paged Bytes', '\Memory\Pool Nonpaged Bytes' -SampleInterval 5 -MaxSamples 12

# 2. Per-process working set vs private (never sum working sets)
$names = 'dwm','explorer','StartMenuExperienceHost','ShellExperienceHost','SearchHost',
         'SearchIndexer','MsMpEng','MpDefenderCoreService','NisSrv','TiWorker','OneDrive'
Get-Process -Name $names -ErrorAction SilentlyContinue |
  Select-Object Name, Id,
    @{n='WorkingSetMB'; e={[math]::Round($_.WorkingSet64/1MB,1)}},
    @{n='PrivateMB';    e={[math]::Round($_.PrivateMemorySize64/1MB,1)}},
    @{n='PagedMB';      e={[math]::Round($_.PagedMemorySize64/1MB,1)}},
    @{n='NonpagedMB';   e={[math]::Round($_.NonpagedSystemMemorySize64/1MB,1)}}

# 3. Services and memory-manager features
Get-Service WSearch, SysMain, DiagTrack, wuauserv, UsoSvc, WinDefend | Select-Object Name, Status, StartType
Get-MMAgent                      # prefetching / prelaunch / page combining state
Get-CimInstance Win32_PageFileUsage | Select-Object Name, AllocatedBaseSize, CurrentUsage, PeakUsage
Get-CimInstance Win32_OperatingSystem | Select-Object TotalVisibleMemorySize, FreePhysicalMemory

# 4. Background activity inventory
Get-ScheduledTask | Where-Object State -ne 'Ready' | Select-Object TaskPath, TaskName, State
Get-CimInstance Win32_StartupCommand | Select-Object Name, Command, Location, User

# 5. Power state (so the run is comparable)
powercfg /a
powercfg /requests
```

Manual steps that no script replaces:

1. RAMMap (Sysinternals): record Use Counts, Priority Summary and File Summary
   at idle [RAMMAP].
2. Task Manager > Performance > Memory: record the composition (in use,
   compressed, standby, free).
3. Repeat during a fixed workload (open a browser page, run a Windows Update
   scan, run a Defender quick scan) and note which counter moved.

A result row is only filled when the value comes from a real report: the
template in `VM-TESTING.md` is the authority for what to record [VM].
