# v0.3.0 memory analysis

> **No RAM measurement exists yet.** No Feather11 image has been booted and
> measured for this document. Every expected effect below is **qualitative**:
> a direction reasoned from documented behavior, not a size. No MB figure is
> claimed except facts Microsoft itself documents. The 2/3/4 GB targets stay
> unverified until the VM matrix (`VM-MATRIX.md`) runs and real
> `Measure-FeatherVM.ps1` reports exist (`RAM-BENCHMARKS.md`).

| Field | Value |
| --- | --- |
| Project | Feather11 (Windows 11 image builder fork of Tiny11 Builder) |
| Branch | `feather11-v0.3.0-optimization` |
| Owner roles | Windows Memory Manager Researcher (2), Low-RAM Configuration Engineer (4), Background Process Investigator (8), Virtual Memory and Paging Engineer (19), Windows Security Engineer (24) |
| Profiles covered | `Balanced`, `Low-RAM`, `Ultra Low-RAM` (Feather profile names, not Windows power plans) |
| Contract | [`feather-options.md`](../../config/feather-options.md), [`guard-policy.json`](../../config/guard-policy.json) |
| Runtime source | `src/Tiny11Builder.Core/FeatherCatalog.cs` |
| Supporting research | [`low-ram-memory-analysis.md`](low-ram-memory-analysis.md), [`ultra-services-review.md`](ultra-services-review.md), [`service-task-risk-matrix.md`](service-task-risk-matrix.md), [`privacy-policy-map.md`](privacy-policy-map.md), [`OPTIMIZATIONS.md`](../OPTIMIZATIONS.md), [`RAM-BENCHMARKS.md`](../RAM-BENCHMARKS.md), [`LOW-RAM-REPORT.md`](../LOW-RAM-REPORT.md) |
| Measurement | [`VM-TESTING.md`](../VM-TESTING.md) (definitions), [`VM-MATRIX.md`](../VM-MATRIX.md) (Hyper-V automation), [`feather-memreport`](../../tools/feather-memreport/README.md) (comparison) |
| Date | 2026-12-23 |
| Status | Research complete; qualitative only; no VM run, no numbers |

## 1. Scope, method and conventions

The question is narrow: **on an idle, signed-in Windows 11 desktop, what is
actually resident in RAM, which of it can Feather11 reduce without touching the
protected stack, and which "optimizations" only move numbers around?**

This document does not change a recipe, a policy or a script. It reasons from
Microsoft documentation and from the repository's own contract. Rules:

- **No number is claimed for Feather11.** Where a quantity matters it is marked
  `UNMEASURED`. Microsoft-documented facts (the 4 GB Windows 11 minimum, the
  commit-limit formula, the 2 TB Pro x64 ceiling) are quoted as facts about
  Windows, not as Feather11 results.
- **One change at a time.** A lever is only accepted if a VM run shows it moved
  a real memory metric beyond run-to-run noise, with the same VM settings and
  the same workload. The procedure is `VM-TESTING.md`.
- **Reversible by construction.** Every proposal here has a rollback command or
  a documented settings path. Nothing is one-way.
- **Protected means protected.** `FeatherCatalog.ProtectedServices` and
  `guard-policy.json` are a *minimum*, not an exhaustive definition of
  protected Windows functionality. A component that serves the same function
  (for example the firewall, the push platform, the update path or the
  security stack) is not touched even when its name is not literally listed.

Conventions, inherited from the other research documents:

- **`UNMEASURED`** - no Feather11 figure exists; there is no VM report.
- **`UNVERIFIED`** - not confirmed against a Microsoft primary source in this
  pass, or reasoning that no measurement has confirmed.
- **`obs`** - observed on the writing host only; never treated as a Windows 11
  default.
- **Expected direction** - "may reduce", "may hold", "likely within noise".
  Never a magnitude.

## 2. The memory picture: categories that are not interchangeable

"Resident memory" is the physical RAM currently holding pages. It is not one
number and it is not the same as commit. These categories overlap on purpose,
which is exactly why they cannot be added naively.

| Category | Documented meaning | Visible as | Reclaimable under pressure? | Honest use in a RAM claim |
| --- | --- | --- | --- | --- |
| Working set | Pages of a process currently resident in physical memory; pageable allocations only [WS] | `Get-Process WorkingSet64`, `\Process(*)\Working Set` | Partly: the memory manager trims working sets [WS] | Per-process cost; **never** summed across processes |
| Private bytes | Committed virtual memory owned by one process; backed by RAM or the pagefile [PMU] | `PrivateMemorySize64`, `\Process(*)\Private Bytes` | No: stays committed until released, even when paged out | The real "held" cost of a process |
| Shared / mapped pages | Pages mapped into more than one process: DLLs, image sections, mapped files [WS] | Working set minus private working set; RAMMap | Yes: file-backed and re-readable | Count once, not once per process |
| Commit charge | Memory promised to processes and the kernel [PF] | `\Memory\Committed Bytes`, `% Committed Bytes In Use` | No: it is a promise | The exhaustion metric, not occupancy |
| Commit limit / pagefile | Installed RAM plus all pagefiles [PF] | `\Memory\Commit Limit`, `Win32_PageFileUsage` | Grows only if the pagefile grows | Headroom, not memory in use |
| Paged pool | Kernel/driver memory that may be paged to disk [POOL] | `\Memory\Pool Paged Bytes` (virtual), `Pool Paged Resident Bytes` (resident) | Yes, the resident part | Virtual size is **not** residency |
| Nonpaged pool | Kernel/driver memory that must stay resident [POOL] | `\Memory\Pool Nonpaged Bytes` | No | A fixed resident cost of the driver set |
| Driver / kernel images | `ntoskrnl`, HAL, `win32k`, driver code and data | `\Memory\System Driver Resident Bytes`, process list | Code pages partly pageable | Largely set by which drivers load |
| Memory compression | Cold pages stored compressed in RAM instead of written to the pagefile; page combining deduplicates identical pages [MMAGENT] | Task Manager memory composition; discover counters with `Get-Counter -ListSet Memory` [RAMMAP] | Yes, at a CPU cost | Part of "in use", but a net win |
| Standby / file cache | Clean cached file pages held on standby lists [RAMMAP] | `\Memory\Standby Cache Normal Priority Bytes`, `Standby Cache Reserve Bytes`, RAMMap | Yes: repurposed on demand; dirty pages are written first [WS] | Counts as **available**, not pressure |
| Available | Free plus standby plus zeroed pages the system can hand out now | `\Memory\Available MBytes` | - | What is actually usable |
| Task Manager "In use" | A composition of active working sets, shared pages counted once, compression and kernel allocations | Task Manager > Performance > Memory | Partly | A picture, not a verdict |

### 2.1 Five rules that follow

1. **Never add working sets.** Every process working set includes shared DLL and
   mapped-file pages [WS], so a column sum exceeds real RAM. Private working set
   or private bytes is the per-process attribution; the system total is a
   separate measurement.
2. **Commit is a promise, not occupancy.** A suspended app can show a tiny
   working set while its private commit and compressed pages stay charged. Apps
   fail when commit approaches the commit limit, not when Task Manager looks
   busy [PF].
3. **Standby is available, not waste.** A machine with a large standby cache can
   look "full" while being fast. Emptying it makes the next launch slower
   [RAMMAP].
4. **Compression is "in use" but reclaimable.** Disabling it can make "in use"
   look lower while increasing pagefile I/O - the opposite of a win [MMAGENT].
5. **Nonpaged pool is resident and driver-determined.** An image builder cannot
   trim a driver's nonpaged allocations without removing the driver, and the
   driver set is part of hardware support [POOL].

## 3. What is resident at an idle Windows 11 desktop

"Idle" means the settled desktop defined by `VM-TESTING.md`: updates done,
maintenance finished, no user interaction, measured over a sustained window.
Presence of each contributor is expected but **`UNVERIFIED` until a VM run
records it**. No amount is claimed.

| Layer | Expected contributors | Main categories | Essential to the preserved contract? | Feather11 action |
| --- | --- | --- | --- | --- |
| Kernel and boot | `ntoskrnl`, HAL, `win32k`, boot, file-system and network drivers | Driver images, nonpaged pool, paged pool | Yes | None |
| Core user-mode base | `smss`, `csrss`, `wininit`, `services`, `lsass`, `svchost` groups | Working set, private commit, shared DLLs | Yes | None |
| Security | `MsMpEng`, `MpDefenderCoreService`, `NisSrv`, `WdFilter`, `SecurityHealthService` | Private working set, mapped signatures, driver pool | Yes | None |
| Servicing | `wuauserv`, `UsoSvc`, `BITS`, `TrustedInstaller`, `TiWorker` | Demand-start working set, servicing peaks | Yes | None |
| Networking, audio, input | Service groups and drivers (`Dhcp`, `Dnscache`, `Audiosrv`, `AudioEndpointBuilder`, `TabletInputService`, `Nsi`, ...) | Working set, driver pool | Yes | None |
| Shell and UI | `dwm`, `explorer`, `StartMenuExperienceHost`, `ShellExperienceHost`, `SearchHost`, `TextInputHost`, `RuntimeBroker`, `ctfmon` | Working set, shared XAML/DLL pages, GPU surfaces [DWM] | Yes | Only artificial shell delays trimmed |
| Background apps | Packaged apps and hosts, Widgets, Copilot, OneDrive, startup entries | Private commit (often suspended), trimmed working sets, compression | No | Reviewed app removal; policies; Low-RAM background denial |
| Cache and compression | Standby lists, Memory Compression | Standby, compressed pages | Default memory-manager behavior | Deliberately untouched |

What the shape of this inventory implies, qualitatively:

- The first six layers are the **preserved stack**. They are the reason the
  image is still a supported, secure, serviceable Windows, and Feather11 does
  not reduce them. Their floor is `UNMEASURED`.
- The background layer is the only legitimate target, and v0.1.0/v0.2.0 have
  already trimmed most of it (`LOW-RAM-REPORT.md`).
- Cache and compression are not targets at all. They are how the system stays
  usable under pressure.

## 4. What Feather11 can reduce, and what is fixed

### 4.1 Legitimately reducible without touching protected components

| Target | What Feather11 changes | Category it can move | Expected direction | Status |
| --- | --- | --- | --- | --- |
| Background packaged apps | Reviewed app removal; Low-RAM `LetAppsRunInBackground=2` and `GlobalUserDisabled=1` | Private commit, compression, trimmed working sets | Fewer suspended processes and less preloaded work | Shipped (denial Low-RAM only) |
| Search indexing | `WSearch` disabled | Indexer working set, CPU bursts, disk I/O | Less background activity; index cache mostly standby | Shipped (Low-RAM only) |
| SysMain / prefetch | `SysMain` disabled | Resident process, prefetch I/O | Smaller resident set and fewer preload reads | Shipped (Low-RAM only) |
| Telemetry collector | `DiagTrack` disabled plus data-collection policies | svchost working set, upload buffers | Removes a resident collector and periodic uploads | Shipped (Balanced + Low-RAM) |
| CEIP / compatibility / WER tasks | Nine task XML `Enabled=false` edits | Transient processes, file cache | Fewer scheduled activations | Shipped (Balanced + Low-RAM) |
| Edge background runtime | `StartupBoostEnabled=0`, `BackgroundModeEnabled=0` | Background process working set | No preloaded Edge runtime | Shipped |
| OneDrive sync | `DisableFileSyncNGSC=1` (binaries retained) | Sync process working set, file cache | No sync client at logon | Shipped |
| Legacy optional services | `RetailDemo`, `RemoteRegistry`, `WMPNetworkSvc`, `Fax`, `dmwappushservice` disabled | Mostly none at idle (manual services) | Prevents trigger-starts; removes optional surface | Shipped (Low-RAM only) |
| Ultra trio | `TrkWks`, `PcaSvc`, `DPS` disabled | Small automatic working sets | Removes three residents | Shipped (Ultra only) |
| Widgets / Copilot / Recall | Policies plus app removal | Packaged-app commit | Widgets and Copilot panes cannot launch | Shipped |
| Application prelaunch | `Set-MMAgent -ApplicationPreLaunch $false` | Preloaded UWP commit | Fewer preloaded apps | **Proposed** (offline mapping `UNVERIFIED`) |
| Print Spooler | `Spooler` disabled behind an explicit no-printer option | Resident spooler working set | Removes one automatic process | **Proposed** (opt-in only) |
| Store auto-updates | `AutoDownload=2` | Transient install/update spikes | Fewer background spikes; not idle RAM | **Proposed** (opt-in; ADMX mapping `UNVERIFIED`) |

Two entries in the wider list are deliberately **not** memory levers even
though they are shipped: `feather-shell-responsiveness` (`StartupDelayInMSec`,
`MenuShowDelay`) changes latency, not resident memory, and task XML edits only
matter when the task would have run.

### 4.2 Fixed costs of the preserved stack

| Component | Why Feather11 does not reduce it | What would be lost |
| --- | --- | --- |
| Microsoft Defender (`WinDefend`, `WdFilter`, `WdNisSvc`, `SecurityHealthService`) | Security is a hard requirement and the guard protects it [MDEF] | Malware protection, Security Center status, signature servicing |
| Shell and DWM (`explorer`, Start/Search hosts, `dwm`) | The result must still be a modern, usable Windows 11 [DWM] | The desktop, composition and app rendering |
| Kernel, HAL, drivers, nonpaged pool | Hardware support; nonpaged pool is resident by definition [POOL] | Devices, boot, stability |
| Protected service groups | RPC, COM, logon, servicing, networking, audio, input, notifications, licensing, event log [FEATHER] | A bootable, serviceable, connected, activated system |
| Memory compression / page combining | Reliability under pressure [MMAGENT] | More pagefile I/O and slower response at 2-4 GB |
| Standby / file cache | Default Windows behavior; it is available memory [RAMMAP] | Faster re-reads after every launch |
| Pagefile | Backs commit, supports dumps and large reservations [PF] | Commit headroom, crash dumps, reliability |
| WinRE | Recovery is a requirement; it is only resident when recovery boots [WINRE] | Recovery from a bad update or driver |
| Windows Update / servicing | Required and protected [WU] | Security updates, Defender signatures, upgrades |
| Notifications, networking, audio, input, licensing | Core functionality and the contract [FEATHER] | A working desktop |
| VBS / HVCI / Credential Guard, when enabled | Security features; not targeted by Feather11 | A real security regression for an `UNMEASURED` memory return |

The fixed stack is not "untouchable because it is large"; it is untouchable
because it is the contract. The amount it costs is `UNMEASURED`, and no
Feather11 document claims otherwise.

### 4.3 Things that look like memory wins but are not

| Item | What it actually is | Why it is not a RAM win |
| --- | --- | --- |
| Smaller ISO / WIM | Compressed installation media | Nothing is running; storage is not RAM |
| Smaller installed footprint (`WinSxS`, Compact OS) | Disk usage | An installed file that never runs costs no RAM |
| `hiberfil.sys` smaller or gone | Disk file used by hibernation/fast startup | Changes disk footprint and boot behavior, not the idle desktop inventory |
| Larger or smaller pagefile | Commit backing on disk [PF] | The pagefile is not RAM; shrinking it lowers the commit limit |
| Large standby cache | Cached file pages [RAMMAP] | It is already counted as available |
| Compressed memory | Compressed pages in RAM [MMAGENT] | It is part of "in use" but it *saves* pagefile I/O |
| Fewer processes | A count, not a size | One large process can outweigh ten small ones |
| More "free" RAM | Idle pages | Free RAM does nothing for you; available and commit headroom are what matter |

## 5. Ranked levers (biggest expected value first)

**Status: no RAM measurement exists.** The ranking is qualitative. "Expected
value" means: how much resident or committed memory a lever can plausibly
affect, how many machines it applies to, and how confident we are that it is
safe. It is not a score and it is not a result. Shipped levers are included on
purpose: the ranking is the argument for what to measure first and what not to
add next.

Every entry is reversible. "Gaming impact", "security impact" and "servicing
impact" describe the tradeoff, not a measured cost.

### 5.1 Background packaged apps and their hosts - shipped

| Field | Detail |
| --- | --- |
| Change | Recipes remove a reviewed set of provisioned apps. Low-RAM adds `AppPrivacy\LetAppsRunInBackground=2` and `BackgroundAccessApplications\GlobalUserDisabled=1` (`feather-deny-background-apps`). |
| Rationale | A suspended packaged app keeps private commit and can leave pages in the compression store while its working set is trimmed. Many small apps add up, and each may carry an updater or background task. Microsoft documents that denying background execution can affect Search and some apps, which is why it is Low-RAM only. |
| Gaming impact | None on a foreground game. Background notifications, downloads and some app updates can stop; a Store/Xbox component a game relies on may behave differently (re-enable per app). |
| Security impact | No protection is weakened. Store app security updates for removed or denied apps are deferred until reinstall or update - a real tradeoff, not a win. |
| Servicing impact | Store updates may be deferred; feature updates can restore removed apps (upstream behavior). |
| Rollback | Settings > Privacy & security > Background apps; delete the `AppPrivacy` policy and `GlobalUserDisabled`; reinstall apps from the Store. |
| Measure | Settled idle: `Get-Process | Where-Object { $_.Path -like '*WindowsApps*' }` with `WorkingSet64` and `PrivateMemorySize64`; `\Memory\Committed Bytes`; Task Manager compression; RAMMap Use Counts. Repeat with denial on and off in the same VM. |

### 5.2 Search indexing (`WSearch`) - shipped, Low-RAM

| Field | Detail |
| --- | --- |
| Change | `WSearch` `Start=4` (`feather-lowram-services`). |
| Rationale | The indexer runs for all users, keeps catalog and property-cache data and does background maintenance. Microsoft documents that it throttles on low memory, I/O, CPU, battery and disk [SEARCH], but throttling is not zero. The index is file-backed, so part of its apparent cost is standby cache (already available); the defensible win is the indexer working set, CPU bursts and I/O. |
| Gaming impact | Less background disk and CPU activity. Start-menu and Explorer indexed results degrade and Outlook index search stops. |
| Security impact | No direct impact; the search index is not a protection. |
| Servicing impact | None. Re-enabling requires an index rebuild. |
| Rollback | `sc.exe config WSearch start= delayed-auto` (match the image default), `Start-Service WSearch`, rebuild from Indexing Options. |
| Measure | `Get-Service WSearch`; `Get-Process SearchIndexer,SearchHost` working set and private bytes; index size; `\Memory\Pages Input/sec` during a fixed file copy; available and committed after a settled indexing window. |

### 5.3 SysMain / prefetch - shipped, Low-RAM

| Field | Detail |
| --- | --- |
| Change | `SysMain` `Start=4` (`feather-lowram-services`). |
| Rationale | SysMain maintains prefetch data and preloads memory based on usage [SG]. Disabling removes its resident process and background I/O. Honesty: much of what it holds is standby cache, which already counts as available, so a "more free RAM" screenshot after disabling it proves little. The measurable question is working set, hard faults and launch latency. |
| Gaming impact | Steady-state gaming unaffected; cold app launches may be slower, more so on HDD than SSD. |
| Security impact | None. |
| Servicing impact | None. |
| Rollback | `sc.exe config SysMain start= auto`. |
| Measure | `Get-Process SysMain`; standby/cache counters; stopwatch on a fixed cold app launch; `\Memory\Pages Input/sec` after that launch. |

### 5.4 Telemetry collector and task set - shipped

| Field | Detail |
| --- | --- |
| Change | `DiagTrack` `Start=4`, `AllowTelemetry=0`, feedback and WER policies, AppCompat inventory/AIT/UAR off, nine task XML edits (`feather-telemetry-off`, `feather-tasks`, `feather-lowram-tasks`). |
| Rationale | Removes a resident collector, its uploads and scheduled activations. The win is small but real, and it is one of the few levers that is both safe and already shipped. |
| Gaming impact | None. Feedback Hub and some diagnostic flows are lost. |
| Security impact | WER upload is disabled; Defender and Update are untouched. Update-failure diagnostics are no longer sent to Microsoft (a support impact, not a security one). |
| Servicing impact | No servicing break; less diagnostic data for troubleshooting. |
| Rollback | `sc.exe config DiagTrack start= auto`; delete the policy values; flip the task `Enabled` XML back to `true`. |
| Measure | `Get-Service DiagTrack`; running task states; the collector process working set; writes to `ProgramData\Microsoft\Diagnosis`. |

### 5.5 Edge background runtime, messaging and OneDrive sync - shipped

| Field | Detail |
| --- | --- |
| Change | `DODownloadMode=0`, Edge `StartupBoostEnabled=0` and `BackgroundModeEnabled=0`, `AllowMessageSync=0`, `CloudServiceSyncEnabled=0`, `DisableFileSyncNGSC=1`, activity-history and cross-device clipboard values. |
| Rationale | Stops background runtimes and sync clients at logon while keeping the binaries and foreground apps intact. |
| Gaming impact | Edge does not preload (first launch slower). OneDrive is absent until started. |
| Security impact | None; Edge and WebView2 remain and update. |
| Servicing impact | None; OneDrive updates when started. |
| Rollback | Delete the values and start the apps; sign in again. |
| Measure | `Get-Process msedge,OneDrive`; the policy values; startup impact. |

### 5.6 Application prelaunch - proposed

| Field | Detail |
| --- | --- |
| Change | `Set-MMAgent -ApplicationPreLaunch $false` [MMAGENT]. The offline registry mapping is `UNVERIFIED`; implement as an explicit opt-in first-logon action, or find the documented mapping before baking it into an image. |
| Rationale | Windows prelaunches UWP apps at logon to speed first launch. Prelaunched apps hold commit before the user asks for them. `Get-MMAgent` exposes the state, so the change is observable and reversible. |
| Gaming impact | UWP first launch slower; games unaffected. |
| Security impact | None. |
| Servicing impact | None. |
| Rollback | `Set-MMAgent -ApplicationPreLaunch $true`. |
| Measure | `Get-MMAgent`; suspended process list; `\Memory\Committed Bytes`; compression composition. |

### 5.7 Print Spooler - proposed, opt-in only

| Field | Detail |
| --- | --- |
| Change | `Spooler` `Start=4` only behind an explicit "this machine never prints" option. |
| Rationale | The spooler is an automatic resident and one of the largest remaining non-protected candidates (`ultra-services-review.md`). Printing is a core desktop function, so this can never be a default. |
| Gaming impact | No printer enumeration and no print-to-PDF/XPS; the game itself is unaffected. |
| Security impact | On a no-printer machine, disabling the spooler removes a historically large attack surface (print-path vulnerabilities). On a printing machine it breaks a basic function, so it is opt-in. |
| Servicing impact | Print driver updates no longer apply; Windows Update may still offer them. |
| Rollback | `sc.exe config Spooler start= auto`. |
| Measure | `Get-Process spoolsv` working set and private bytes; service state; a print test before and after. |

### 5.8 Ultra service trio - shipped, Ultra

| Field | Detail |
| --- | --- |
| Change | `TrkWks`, `PcaSvc`, `DPS` `Start=4` (`feather-ultra-services`). |
| Rationale | Three automatic residents with small, documented purposes: link tracking, compatibility mitigations, diagnostics hosting. Disabling prevents their background work entirely. |
| Gaming impact | PCA compatibility prompts for old games are lost; Windows troubleshooters do not run; shortcut/link repair stops. |
| Security impact | No direct impact; problem reports are no longer generated. |
| Servicing impact | No update impact; troubleshooters and diagnostic repairs are unavailable. |
| Rollback | `sc.exe config <name> start= auto` (use `demand` if that is the image default; `PcaSvc`/`DPS` defaults are `UNVERIFIED`). |
| Measure | Service and process state at idle. Expect the effect to be within VM noise; report "no measurable difference" if so. |

### 5.9 Legacy optional services - shipped, Low-RAM

| Field | Detail |
| --- | --- |
| Change | `RetailDemo`, `RemoteRegistry`, `WMPNetworkSvc`, `Fax`, `dmwappushservice` `Start=4` (`feather-legacy-services`). |
| Rationale | Most are manual or trigger-start, so the expected idle-RAM return is near zero. The real value is preventing trigger-starts and removing optional surface (Remote Registry in particular). |
| Gaming impact | None. |
| Security impact | Disabling Remote Registry is a small attack-surface reduction; media sharing and fax are removed. |
| Servicing impact | None on an unmanaged machine; MDM/WAP push routing is lost. |
| Rollback | `sc.exe config <name> start= demand` (or the documented default). |
| Measure | Service states and process list at idle; confirm no change and record it honestly rather than claiming a win. |

### 5.10 Store automatic updates - proposed, opt-in

| Field | Detail |
| --- | --- |
| Change | `WindowsStore\AutoDownload=2` (`ultra-services-review.md`; ADMX mapping `UNVERIFIED`). |
| Rationale | Stops background app installs and updates and their transient CPU/disk/RAM spikes. It is not an idle-RAM change. |
| Gaming impact | Fewer background spikes; apps go stale until the Store is opened. |
| Security impact | Store app security fixes are delayed. That is a real cost. |
| Servicing impact | Store apps only; Windows Update is untouched. |
| Rollback | Set the value to `4` or delete it. |
| Measure | During a fixed idle window when the Store would update: processes, CPU, disk and commit. Do not present it as a settled-idle metric. |

### Boot-phase pressure is a separate question

Early boot and the first minutes after sign-in are where a 2-4 GB machine
actually feels pressure (Defender update, Update scan, indexer, startup apps).
Delaying services or trimming startup work shifts that peak but does not change
the settled idle inventory, and after Low-RAM/Ultra there is little automatic,
non-protected work left to delay. Treat it as a separate measurement: run
`Measure-FeatherVM.ps1` with a short warmup as well as the standard 10-minute
one, and record the commit curve and hard-fault rate for the first minutes.
Do not claim a RAM reduction from a shifted peak.

## 6. Examined and rejected

### 6.1 Required rejections

| Rejected change | Why it is rejected | What is done instead |
| --- | --- | --- |
| **Disabling the pagefile** (or a tiny fixed one) | The commit limit is RAM plus pagefiles [PF]. Without it, apps with large reservations fail, crash dumps are lost, and the system can freeze when commit is exhausted. A "no pagefile" benchmark may look fine until it does not. | Keep the pagefile system-managed; measure committed bytes and commit limit together. |
| **Disabling memory compression or page combining** | Compression trades CPU for fewer pagefile writes, which matters most at 2-4 GB; page combining deduplicates identical pages [MMAGENT]. Disabling can make "in use" look lower while hard faults rise. | Leave both enabled; record their state with `Get-MMAgent`. |
| **Flushing the standby list** (RAMMap "Empty Standby List", `EmptyStandbyList.exe`, "RAM cleaner" tools) | Standby pages are clean cached file data that already count as available [RAMMAP]. Purging them makes the next launch re-read from disk. It is a placebo that reduces a number nobody should optimize. | Leave the standby cache alone; read it as available memory. |
| **Disabling Microsoft Defender** | Security is a hard requirement; the guard protects `WinDefend`, `WdFilter`, `WdNisSvc` and `SecurityHealthService` [MDEF][FEATHER]. | Keep it; never add exclusions or restrictions as a "performance" change. |
| **Process hiding** (hiding processes from Task Manager or the process list) | It does not free one byte. It makes the system unauditable, resembles rootkit behavior and can hide malware. | Measure real processes with real counters; report what is there. |
| **Fake-RAM tricks** (`SecondLevelDataCache`, `IoPageLockLimit`, `LargeSystemCache=1`, `DisablePagingExecutive=1`, BCD memory-limit edits, "RAM multiplier" registry values, ReadyBoost as RAM, RAM disks) | These either change a cache heuristic with no modern effect, force *more* kernel memory to stay resident (`DisablePagingExecutive`, `LargeSystemCache`), hide memory (BCD `truncatememory`/`removememory`), or consume RAM to emulate a disk. None adds usable memory. | Leave memory-manager policy at defaults; measure what the system actually does. |

### 6.2 Also examined and rejected

| Rejected change | Why it is rejected |
| --- | --- |
| Disabling VBS / HVCI / Credential Guard | It can return real memory on some systems (`UNVERIFIED` amount), but it is a security regression of the same kind as disabling Defender. Not a Feather11 change. |
| Merging service hosts (`SvcHostSplitThresholdInKB`) | Grouping services into fewer `svchost` processes can reduce per-process overhead and share pages, but it weakens fault and security isolation between services. Not a supported optimization; reject. |
| `ClearPageFileAtShutdown=1` | Writes the pagefile at shutdown; slower shutdown for zero RAM benefit. |
| `LargeSystemCache=1` | Grows the system cache; the opposite of low-RAM tuning on a client. |
| `DisablePagingExecutive=1` | Keeps kernel code resident; uses more RAM, not less. |
| Hibernation off presented as a RAM optimization | Saves `hiberfil.sys` disk space and disables fast startup; idle RAM is unchanged. A disk/power decision, not a memory one. |
| Turning off animations/transparency/visual effects | The brief requires the Windows 11 look; these are composition and GPU work, not a documented RAM reduction. |
| `/ResetBase` or Core-style WinSxS pruning | Irreversible and breaks servicing; it is a storage change, not a RAM change. |
| Removing Edge/WebView2, OneDrive binaries, WOW64, .NET, IMEs, speech or print drivers | Forbidden by the contract; breaks apps, languages, accessibility or devices for no RAM win. |
| Removing reserved storage or the WinRE payload | Disk/recovery changes; not RAM. |
| Disabling protected services (`WpnService`, `EventLog`, `Power`, update, security, networking, audio, input, licensing) | Breaks the contract; see `FeatherCatalog.ProtectedServices`. |
| Enlarging the pagefile to "make the system faster" | Only raises the commit limit and disk usage; it does not add RAM [PF]. |
| "Game booster" tools that trim working sets of other apps | They push active pages out and cause faults when those apps are used again; no verified net win. |

## 7. Measurement plan for the VM harness

### 7.1 Fixed VM configuration

The repository's automated harness is Hyper-V (`VM-MATRIX.md`). The guest-side
procedure is hypervisor-agnostic and applies unchanged under QEMU, but QEMU is
not currently scripted in this repository, so a QEMU run must be configured and
recorded by hand:

| Setting | Hyper-V (existing harness) | QEMU equivalent |
| --- | --- | --- |
| Firmware | Generation 2, UEFI, Secure Boot | OVMF UEFI, Secure Boot |
| TPM | Virtual TPM 2.0 | `swtpm` TPM 2.0 |
| vCPU | 4, fixed | 4, fixed |
| RAM | Fixed (2/3/4/8 GB), no dynamic memory | Fixed `-m`, no balloon driver |
| Disk | 64 GB VHDX | 64 GB disk, same interface |
| Guest tools | None beyond inbox drivers | None beyond inbox drivers |
| Checkpoints | None during a run | No snapshots during a run |

Record the hypervisor, its exact version and the machine type. **Never compare
numbers across hypervisors.**

### 7.2 What to capture per run

The current `Measure-FeatherVM.ps1` summary (schemaVersion 1) records CPU,
available, committed, standby, cache, process/service counts, startup entries,
disk, pagefile and hiberfile. It does **not** record kernel pools, compression,
per-process working set/private bytes or hard-fault rates. Until it does, those
rows are captured manually and attached to the run record; they are never
guessed.

| Category | Guest command or counter |
| --- | --- |
| Working set | `Get-Process` `WorkingSet64`; `\Process(*)\Working Set` |
| Private bytes | `Get-Process` `PrivateMemorySize64`; `\Process(*)\Private Bytes` |
| Shared pages | `\Process(*)\Working Set - Private` compared with working set; RAMMap Processes |
| Commit and limit | `\Memory\Committed Bytes`, `\Memory\Commit Limit`, `\Memory\% Committed Bytes In Use` |
| Paged pool | `\Memory\Pool Paged Resident Bytes` (and `Pool Paged Bytes` for virtual size) |
| Nonpaged pool | `\Memory\Pool Nonpaged Bytes` |
| Driver/kernel | `\Memory\System Driver Resident Bytes`, `System Driver Total Bytes` |
| Compression | `Get-MMAgent`; Task Manager composition; discover counters with `Get-Counter -ListSet Memory` |
| Standby / cache | `\Memory\Standby Cache Normal Priority Bytes`, `Standby Cache Reserve Bytes`, `Modified Page List Bytes`; RAMMap Priority Summary |
| Paging and faults | `\Memory\Pages Input/sec`, `Pages Output/sec`, `Page Faults/sec` |
| Per-process detail | `Get-Process` with `WorkingSet64`, `PrivateMemorySize64`, `PagedSystemMemorySize64`, `NonpagedSystemMemorySize64` |

### 7.3 Decision rule

- Two runs per configuration, interleaved (A/B/A/B), same ISO, edition,
  hypervisor, VM settings, settling steps and script.
- A lever counts as **measured** only when the change exceeds run-to-run spread
  and moves committed bytes, private bytes, active working set or hard faults in
  the predicted direction.
- A change only in standby cache or "free RAM" is **not** a memory win.
- Null and negative results are reported, not omitted.
- One change at a time. Profile-vs-profile runs (Balanced vs Low-RAM vs Ultra)
  are cumulative and are reported separately from single-lever runs.
- At 2/3 GB, also record resource-exhaustion events (System log,
  Resource-Exhaustion-Detector) and any app allocation failures.

### 7.4 Matrix

- **4096 MB** - required primary comparison [VM].
- **8192 MB** - comparison; a pass here says nothing about 4 GB.
- **2048/3072 MB** - experimental, below Microsoft's documented minimum [REQ],
  requiring clearly labelled test media with the upstream hardware bypass. No
  support is implied.

## 8. Open questions

1. Which levers beat run-to-run noise at 4 GB, and which only move standby?
2. Is the Ultra service trio measurable at all, or is it noise by design?
3. Is there a documented offline registry mapping for application prelaunch?
4. Should the Spooler opt-in ship, and how is "never prints" confirmed?
5. Can `Measure-FeatherVM.ps1` be extended to capture pools, compression and
   per-process private bytes so the report matches this analysis?
6. What are the Windows 11 client default start types for `PcaSvc`, `DPS`,
   `CDPSvc`, `OneSyncSvc` and `DoSvc`? Restore commands depend on them.
7. Does background-app denial reduce settled commit, or only move work later?
8. Are deferred Store app security updates acceptable for the denial profile?
9. Which QEMU configuration will be recorded as the official alternative, if
   any?

## 9. Bottom line

- The preserved stack (Defender, shell, DWM, kernel, drivers, protected
  services) is the floor. Feather11 cannot honestly promise large RAM
  reductions while keeping it, and no Feather11 document claims any.
- The largest legitimate levers are already shipped in the Low-RAM profile:
  fewer background apps, no Search indexer, no SysMain, no telemetry collector.
  The remaining new levers are small and may be within noise.
- Every expected effect in this document is qualitative. There is no RAM
  measurement yet. Only a booted VM with `Measure-FeatherVM.ps1` and
  `feather-memreport` can turn a direction into a result.
- Pagefile disabling, compression disabling, standby flushing, Defender
  disabling, process hiding and fake-RAM tricks are rejected, not deferred.
