# Servicing, compression and ISO size - Feather11 v0.3.0

| Field | Value |
| --- | --- |
| Project | Feather11 (Windows 11 image builder, fork of Tiny11 Builder) |
| Branch | `feather11-v0.3.0-optimization` |
| Role | ISO and servicing engineer (subagent 6 of 10) |
| Date | 2026-12-23 |
| Method | Static review of `feather/docs/BUILDING.md`, `BENCHMARKING.md`, `ARCHITECTURE.md`, `BuildEngine*.cs`, `InstallationMedia.cs`, `MediaStager.cs`, `IsoStructure.cs`, the Feather recipes and the recorded run reports. **No build was run for this document.** |
| Deliverable | This file only |

Evidence is labelled throughout:

- **[CODE]** - behaviour read from the source on this branch.
- **[MEASURED]** - a number recorded by a real run and kept in this repository
  (`ACCEPTANCE.md`, `LOW-RAM-REPORT.md`, `RAM-BENCHMARKS.md`, `docs/usage.md`).
- **[EXPECTED]** - an engineering expectation that has **not** been measured on
  the current media. It is never presented as a result.

No number in this document is invented. Where nothing was measured, the text
says so.

---

## 1. Why this document exists

v0.3.0 asks where the remaining size can be taken safely and what it would cost.
The useful answer has to separate four different "sizes", say which one each
lever actually moves, and refuse the levers that trade away servicing,
recovery, security or game compatibility for a smaller file.

This document does that in five parts: the pipeline as implemented (§2), the
four sizes and how the project measures them (§3), the safe levers with their
benefit and risk (§4), what must stay for Windows Update and WinRE (§5), and
the recommended v0.3.0 settings per profile (§6).

---

## 2. The current pipeline, stage by stage

### 2.1 Source and edition selection

- `feather11 download` resolves Microsoft's current Windows 11 ISO through
  Microsoft's own catalog and verifies the published SHA-256 when one exists
  [CODE] (`OfficialImageDownloader`, `LatestWindowsMedia`). Third-party
  mirrors are rejected by URL validation.
- `feather11 inspect --source <iso>` mounts the ISO read-only through the
  virtual-disk API [CODE] (`IsoMedia` in `InstallationMedia.cs`) and runs
  `dism /Get-WimInfo` on `sources\install.wim` or `sources\install.esd`
  [CODE] (`BuildEngine.InspectAsync`).
- The CI workflow selects the edition whose `Edition` is `Professional` and
  passes its index as `--index` [CODE] (`.github/workflows/build.yml`). The CLI
  override wins over `ImageIndex` in the recipe [CODE]
  (`FeatherCli.ApplyOverrides`).
- `BuildEngine` then validates the chosen image: Windows 11 client, build
  22621 or newer, x64 or ARM64 [CODE] (`WindowsImage.Validate`). Server images
  are refused.

Media must contain `sources\boot.wim` and a single `install.wim` or
`install.esd`; split `install.swm` input is explicitly rejected [CODE]
(`InstallationMedia.ImageFile`, `MediaStager.CopyAsync`).

### 2.2 Media staging

`MediaStager.CopyAsync` copies every source file except
`sources\install.wim` and `sources\install.esd` into the job's `media`
directory [CODE]:

- reparse points in the source are refused;
- split SWM media is refused;
- with `OmitNetFx3SetupPayload`, `sources\sxs\*` is skipped and the omitted
  file count and bytes are logged and reported;
- files are copied largest-first with 4-8 parallel workers (Turbo: half the
  logical processors, clamped to 4-8; Standard: 4).

This staged tree becomes the ISO payload later. The original multi-edition
installation image is never copied.

### 2.3 Exporting the edition and the intermediate compression

The engine opens the source installation image and reads its WIM header to
choose the **working** compression [CODE] (`InstallationMedia.WorkingCompression`):

| Source header flags | Working compression |
| --- | --- |
| LZX (`0x00040000`) | `/Compress:max` |
| XPRESS (`0x00020000`) | `/Compress:fast` |
| LZMS, i.e. ESD (`0x00080000`) | `/Compress:fast` |
| uncompressed | `/Compress:none` |

The edition is then exported alone [CODE]:

```
dism /Export-Image /SourceImageFile:<source install> /SourceIndex:<index>
     /DestinationImageFile:<job>\working.wim <working compression> /CheckIntegrity
```

Turbo can force a fast intermediate instead of the inherited compression when
the flavor is Core, the final compression is Fast, or a component-payload
expert action is selected [CODE] (`BuildExecutionPlan`). The final compression
is never silently changed: a Turbo build still finishes with the compression
chosen in the recipe.

The working image always has exactly one index, so everything after this point
addresses `/Index:1` [CODE].

### 2.4 Mount and servicing

The working WIM is mounted read-write with `/CheckIntegrity` [CODE]. Lazy
mounting (`/Optimize`) is a host opt-in development seam only; one failed
production probe cost over 12 minutes and is documented in `docs/usage.md`
[MEASURED]. The mount is then serviced:

| Work | Implementation |
| --- | --- |
| Windows updates (optional) | `.cab`/`.msu` staged and added with `/Add-Package /NoRestart`; pending states are read back and retained for first boot [CODE] |
| Expert actions (optional) | package/app/capability/feature actions validated against the mounted inventory [CODE] |
| Provisioned apps | exact identities from `CleanupCatalog`, removed with `/Remove-ProvisionedAppxPackage` [CODE] |
| Optional features | `/Disable-Feature /Remove /NoRestart`; Turbo batches them and verifies each state [CODE] |
| Capabilities | `/Remove-Capability`; removals that return *Uninstall Pending* are recorded as **deferred**, not absent [CODE] (`BuildEngine.Capabilities.cs`) |
| Component cleanup | `/Cleanup-Image /StartComponentCleanup` (see §2.5) [CODE] |
| .NET 3.5 (optional) | `/Enable-Feature /FeatureName:NetFx3 /All /LimitAccess /Source:<source>\sources\sxs` [CODE] |
| Policies and tasks | offline hive writes, verified by reading the value back [CODE] |
| Answer file | `UnattendBuilder.Create` is written to the staging root, so it ships in the ISO [CODE] |
| Payload removal | original-builder groups and expert file/component actions on the offline mount only [CODE] (`ImageOperations.RemoveOriginalFiles`) |
| Redundant data | cache, temp, archived CBS/DISM logs, dumps and WER archives, with a fixed allowlist [CODE] (`OfflineDataCleaner`) |

### 2.5 Component cleanup without ResetBase

All shipped recipes select `cleanup`, and `Flavor` is `Regular`, so the engine
runs [CODE] (`BuildEngine.Cleanup.cs`):

```
dism /Image:<mount> /Cleanup-Image /StartComponentCleanup
```

`/ResetBase` is executed only for Core [CODE], which the shipped recipes never
use. If DISM reports `0x800F0806` (pending operations), the engine keeps the
pending work, reports the stage as skipped with a warning and continues; it
never deletes or reverts the pending actions to get past it [CODE].

### 2.6 Commit and the saved checkpoint

`/Unmount-Image /Commit /CheckIntegrity` writes the changes back to
`working.wim` [CODE]. The committed image is hashed and recorded in a resume
checkpoint together with the staged media manifest, so an interruption after
this point does not repeat the servicing [CODE] (`CreateCommittedCheckpointAsync`).

### 2.7 Setup image (only when required)

`SetupInstaller.RequiresBootEdit` is true only for `ShrinkBootImage`,
`hardware-bypass`, or a legacy-installer need (Core or native/file payload
removals) [CODE]. **None of the three shipped recipes triggers it today:**
they use `Flavor: Regular`, no `hardware-bypass`, and `ShrinkBootImage: false`.
When it does run, it edits a private copy of `sources\boot.wim`, verifies the
index list afterwards, and only then replaces the staged file atomically
[CODE]. With `ShrinkBootImage`, the stock Setup index is exported into a fresh
maximum-compressed single-index bootable WIM and both before/after byte counts
are reported [CODE].

### 2.8 Final compression

After the commit, stale `install.wim`/`install.esd` files in staging are
deleted and the working image is exported into a fresh folder [CODE]
(`CompressImageAsync`):

```
dism /Export-Image /SourceImageFile:<job>\working.wim /SourceIndex:1
     /DestinationImageFile:<job>\compress\install.<esd|wim>
     /Compress:<recovery|max|fast> /CheckIntegrity
```

| Recipe `Compression` | DISM switch | Output |
| --- | --- | --- |
| `Recovery` (all shipped recipes) | `/Compress:recovery` | `sources\install.esd` |
| `Maximum` | `/Compress:max` | `sources\install.wim` |
| `Fast` | `/Compress:fast` | `sources\install.wim` |

The result must still be a single image with the same edition, architecture
and build, and is hashed before a compressed checkpoint is saved [CODE]. The
working image is kept when the compressed checkpoint could not be saved; once a
verified checkpoint exists (or nothing was checkpointed) it is deleted [CODE].

### 2.9 ISO creation and verification

`oscdimg.exe` is acquired from Microsoft's symbol server with a pinned SHA-256
[CODE] (`OscdimgAcquirer`; see `BUILDING.md`). The command is [CODE]:

```
oscdimg -m -o -u2 -udfver102 -bootdata:<...> <staging> <job>\output.iso
```

- `-m` ignores the maximum ISO size.
- `-o` encodes duplicate files only once.
- `-u2 -udfver102` produces a UDF-only image, UDF 1.02.
- Boot data is BIOS+EFI (`2#p0,e,b<etfsboot>#pEF,e,b<efisys>`) on x64 when
  `boot\etfsboot.com` exists, otherwise EFI only (`1#pEF,e,b<efisys>`).
  `efi\microsoft\boot\efisys.bin` or `efisys_noprompt.bin` is required.

The finished ISO is then [CODE] (`VerifyAndPublishAsync`):

1. structurally validated: at least 34,816 bytes, a multiple of 2048, with a
   recognized ISO/UDF volume descriptor (`CD001`, `BEA01`, `NSR02`, `NSR03`)
   [CODE] (`IsoStructure.ValidateAsync`);
2. checked against the optional `IsoSizeLimitBytes` budget - the error text
   explicitly says "the installation image alone is not the ISO size" [CODE];
3. SHA-256 hashed;
4. published without overwriting an existing file (atomic rename on the same
   volume, verified copy otherwise) [CODE].

`feather11 verify` repeats the boot-file and edition checks later: it requires
`boot\etfsboot.com`, `efi\microsoft\boot\efisys.bin`, `bootmgr` and
`sources\boot.wim`, lists the contained WIM editions and hashes the ISO [CODE]
(`FeatherCli.VerifyAsync`).

### 2.10 What each stage costs

| Stage | Time cost | Size affected |
| --- | --- | --- |
| Copy media | Minutes; parallel, largest-first, 4-8 workers | ISO payload (minus original install image; minus `sources\sxs` when omitted) |
| Export edition | One full read/write of the edition; minutes | Install image (drops every other edition) |
| Mount | Seconds to minutes; a failed lazy-mount probe cost >12 min [MEASURED] | none |
| Inventory / updates / apps / features / capabilities | Minutes each; updates can be longer | Install image (small to medium) |
| Component cleanup | Minutes | Install image (superseded components) |
| Commit | The expensive write-back of all changes; a recorded Core run took 3m54s with a fast intermediate vs 29m38s earlier [MEASURED] | Install image |
| Setup image | Only when required (never for the shipped recipes today) | ISO setup media |
| Final compression | The longest single stage with Recovery ESD [EXPECTED] | Install image (the largest single lever) |
| Create ISO | Minutes; writes every staged byte plus UDF metadata | ISO |
| Verify output | Reads and hashes the whole ISO | none |

A recorded Turbo Core build (not a shipped profile) took 31m44s end to end,
versus 90m31s for the earlier non-Turbo path; the same record shows Core
pruning at 37s versus about 4m38s and commit at 3m54s versus 29m38s [MEASURED]
(`docs/usage.md`). Per-stage timings for the Feather profiles are written to
`timings.json` in each job, but no such artifact is published in this
repository, so no stage-level number for the shipped recipes is claimed.

### 2.11 The size chain of a recorded build

From the Ultra Low-RAM audit (`LOW-RAM-REPORT.md`, run `51071753768`):

| Step | Bytes | Derived note |
| --- | --- | --- |
| Microsoft source ISO (multi-edition) | 8,628.2 MiB [MEASURED] | about 9.05 x 10^9 bytes |
| Feather11 ISO | 6,330,802,176 [MEASURED] | about 2.5 GiB smaller than the source in this comparison |
| Install image inside it | 5,528,503,550 [MEASURED] | |
| Everything else in the ISO | 802,298,626 (derived) | staged setup files, boot files, `autounattend.xml`, UDF overhead |
| Applied footprint | 14.04 GiB [MEASURED] | expansion of the compressed image on disk |

The source-to-Feather ISO difference includes single-edition export, ESD
compression, app/feature removals and a different staging set; it is **not** an
isolated A/B of any one lever.

---

## 3. The four sizes

These numbers answer different questions and must never be substituted for
each other.

| Term | Definition | Measured by | Recorded example |
| --- | --- | --- | --- |
| **ISO size** | Bytes of the final `.iso` file: compressed install image + setup media + boot files + UDF overhead | `feather11 build` (`OutputBytes` in the report, `IsoSizeLimitBytes` check), `feather11 verify`, and the audit's `iso.bytes`/`iso.sha256` | 6,330,802,176 bytes (Ultra); 6,417,090,560 bytes (Balanced v0.1.0); 3,259,584,512 bytes (Turbo Core) [MEASURED] |
| **Install image size** | Bytes of `sources\install.esd` or `install.wim` inside the ISO - the compressed edition only | Audit `image.wimBytes`; the compressed checkpoint entry also stores its length and hash | 5,528,503,550 bytes (Ultra); 8,155,984,950 bytes (stock source) [MEASURED] |
| **Applied footprint** | NTFS allocated-bytes delta on a scratch volume around `dism /Apply-Image`, before first boot | Audit `installed.appliedBytesByVolumeDelta` = `Get-PSDrive Used` after minus before | 14.04 GiB (Ultra), 14.19 GiB (Balanced v0.1.0), 14.84 GiB (stock) [MEASURED] |
| **Post-boot disk usage** | Used bytes on `C:` after first boot, OOBE and settling - including created files, pagefile, hiberfile, Compact OS effects and reserved storage | Only inside a booted VM (`Measure-FeatherVM.ps1` reads `Win32_LogicalDisk`; the v0.3.0 QEMU workflow can boot the media) | **NOT TESTED** in CI; no post-boot figure is recorded |

Why they diverge:

- ISO size is a **transport** number. It is what is downloaded and written to
  USB, and it is the only number the `IsoSizeLimitBytes` budget controls.
- Install image size is a **compression** number. Changing `Recovery` to
  `Maximum` or `Fast` moves this and the ISO, but nothing else.
- Applied footprint is a **layout** number. It counts hard links once and
  honours compression, but DISM expansion, NTFS metadata and the image's
  content determine it. Removing 1 GB of ISO (e.g. by stronger compression)
  need not remove any applied bytes.
- Post-boot disk usage is the **user-visible** number. It is larger than the
  applied footprint because Windows creates files on first boot, and it can be
  smaller than the applied footprint when Compact OS is in effect.

The project measures the first three automatically (audit in
`Invoke-FeatherAudit.ps1`, summarised in `BENCHMARKING.md`). The fourth is
measured only by a VM run, and no VM run is recorded. `Compact OS` is requested
in the answer file, but the audit applies the image with DISM and never runs the
answer file, so the audit's applied footprint is **without** Compact OS
[BENCHMARKING.md, OPTIMIZATIONS.md].

The 8 GiB installed-system target is therefore currently **NOT MET** on the
applied footprint (14.04-14.19 GiB), and the acceptance report explains why:
the serviceable image keeps WinSxS, Defender, WinRE, Edge/WebView2, WOW64,
.NET, IMEs, speech and print drivers [ACCEPTANCE.md, MEASURED].

---

## 4. Safe size levers

"Safe" here means: the image stays serviceable, WinRE and Defender are kept,
the change is either reversible or clearly documented, and no manual deletion of
servicing structures is involved.

Legend for the summary table - benefit: **L** large, **M** medium, **S** small,
**0** none (all [EXPECTED] unless marked); risk: none / low / medium.

| Lever | Expected size benefit | Servicing / recovery risk | Gaming risk | Rollback |
| --- | --- | --- | --- | --- |
| Index selection | L on ISO and install image when the source is multi-edition; no isolated measurement | None | Edition-dependent (avoid N/KN) | Rebuild with another index |
| Single-edition export | L, already always on | None | None | n/a |
| Language/capability-aware removal | M, unmeasured | Low | Low | Re-add capability from Windows Update |
| Component cleanup without ResetBase | S on clean media, M after updates | Low | None | None needed; uninstallability preserved |
| Compact OS at install | 0 for ISO/install image; M-L for post-boot disk (unverified) | Low | Low | `compact /compactos:never` |
| Recovery ESD vs WIM | L for ISO/install image (smallest), unmeasured A/B | None for installed OS; slower apply; solid ESD cannot be mounted read-write | None (install-time only) | Rebuild with Maximum/Fast |
| Duplicate payload removal | S; `-o` already deduplicates; caches are near zero on clean media | Low | None | Rebuild |
| Setup-media payload omission | S-M; 68.3 MiB measured for `sources\sxs` | Low | Medium (.NET 3.5 games/launchers) | Keep payload / enable .NET 3.5 during build |
| Split-WIM requirements | 0 (delivery constraint, not a lever) | n/a | n/a | Use NTFS USB or split output |

Each lever is examined below.

### 4.1 Index selection

**What it is.** Choosing which edition of the multi-edition source is serviced.
The workflow selects Professional; the index can be overridden per build.

**Benefit.** A multi-edition `install.wim` shares file data between editions,
so the saving is not proportional to the number of editions - the export copies
only files the chosen edition references [CODE]. The whole-ISO comparison
(8,628.2 MiB source versus 5.90 GiB Ultra output) shows the combination is
about 2.5 GiB smaller, but no run isolates the index choice [MEASURED
comparison, not an A/B].

**Servicing/recovery risk.** None. The exported edition is a complete image
with its own servicing stack. Recovery is unaffected.

**Gaming risk.** Depends on the edition. Pro and Home keep the full gaming
stack. N/KN editions lack media components and are a real risk for games that
need Media Foundation; they are supported by the engine but are a poor choice
for a gaming machine.

**Rollback.** Rebuild with a different `--index`; nothing in the image depends
on the earlier choice. A recipe change invalidates the resume checkpoint
[CODE] (`BuildEngine.Resume.cs` compares the recipe hash), so this is a rebuild,
not a resume.

### 4.2 Single-edition export

**What it is.** Exporting exactly one image into `working.wim` and then into the
final `install.esd/wim`, instead of shipping the multi-edition source image.

**Benefit.** Large; already always on [CODE]. Every other edition's unique
payload is dropped. Combined with the export, the final image contains one
index - the audit confirms this and falls back to the only index when the
requested source index is out of range [CODE] (`Invoke-FeatherAudit.ps1`).

**Servicing/recovery risk.** None.

**Gaming risk.** None.

**Rollback.** n/a - this is the core design.

### 4.3 Language/capability-aware removal

**What it is.** Removing optional capability payloads while keeping base
language support. The catalogue offers `language-extras` (Handwriting, OCR,
Speech, TextToSpeech in every language) and `legacy-capabilities` (WordPad,
Steps Recorder, Math Recognizer, legacy Media Player, extended wallpapers)
[CODE] (`CleanupCatalog`). No shipped recipe selects either today; the only
capability removal in the shipped recipes is `recall-feature`. Removals can
return *Uninstall Pending* and are then reported as **deferred** with their
payloads retained [CODE].

**Benefit.** Medium [EXPECTED], unmeasured. Capability payloads are often
hundreds of MB for speech models; the audit counts capabilities but no run has
compared with and without them.

**Servicing/recovery risk.** Low. Removed capabilities can be reinstalled by
Windows Update; deferred removals are not forced. Do not remove language packs
themselves or input methods - the catalogue does not.

**Gaming risk.** Low. OCR, handwriting and TTS are rarely required by games,
but TTS/voice recognition matter for accessibility and voice-driven tools.
Anti-cheat is unaffected.

**Rollback.** Settings > Apps > Optional features, or the matching Windows
Update capability.

### 4.4 Component cleanup without ResetBase

**What it is.** `/StartComponentCleanup` on the mounted image, already selected
by every shipped recipe [CODE].

**Benefit.** Small on clean Microsoft media, medium after updates are
integrated or features removed [EXPECTED]. Superseded components are removed
from WinSxS but the current servicing base stays.

**Servicing/recovery risk.** Low. Without `/ResetBase`, installed updates can
still be uninstalled and WinRE is untouched. Cleanup is skipped (not forced)
when operations are pending [CODE].

**Gaming risk.** None.

**Rollback.** None needed. The operation cannot be undone, but it removes only
superseded data.

### 4.5 Compact OS at install

**What it is.** `CompactInstallation: true` writes `<Compact>true</Compact>`
into the answer file's Setup component [CODE] (`UnattendBuilder`), so Windows
Setup applies the image with Compact OS compression.

**Benefit.** **Zero for ISO size and install image size.** It can reduce
post-boot disk usage substantially [EXPECTED, unverified]: Microsoft's Compact
OS compresses system files. The audit cannot see it because it applies the
image without the answer file.

**Servicing/recovery risk.** Low. Microsoft supports servicing compact images;
updates can be slower and temporarily need more free space. Reserved storage
is kept. WinRE is unaffected.

**Gaming risk.** Low. Decompression adds some CPU overhead on file reads;
imperceptible on SSD, possibly noticeable on slow HDD. No compatibility issue.

**Rollback.** `compact.exe /compactos:never` after installation, or set
`CompactInstallation` to false and rebuild.

### 4.6 Recovery ESD vs WIM

**What it is.** The final format: solid LZMS ESD (`Recovery`), LZX WIM
(`Maximum`) or XPRESS WIM (`Fast`) [CODE].

**Benefit.** Recovery is the smallest Microsoft-tool output; Maximum is larger
but mountable; Fast is the largest but quickest [EXPECTED - the repository has
no same-image A/B]. The documented descriptions in `docs/usage.md` say the
same. "Recovery" here is about compression of `install.esd`; it has nothing to
do with WinRE, and WinRE stays in the image either way.

**Servicing/recovery risk.** None to the installed OS. A solid ESD cannot be
mounted read-write for offline servicing, and applying it is slower; DISM does
not support `/CheckIntegrity` when applying a solid ESD, which the audit already
handles [CODE] (`Invoke-FeatherAudit.ps1`). Windows Setup applies ESD media
normally.

**Gaming risk.** None at runtime; only installation is slower.

**Rollback.** Rebuild with `Maximum` or `Fast` (a recipe change invalidates the
checkpoint).

### 4.7 Duplicate payload removal

**What it is.** Three existing mechanisms:

1. `oscdimg -o` stores identical files once in the ISO [CODE];
2. the original installation image is never staged, and the final export
   replaces it [CODE] (`MediaStager`, `CompressImageAsync`);
3. `RemoveRedundantData` deletes update caches, temp files, archived
   CBS/DISM logs, memory dumps and WER archives/queues from the image [CODE]
   (`OfflineDataCleaner`).

**Benefit.** Small [EXPECTED]. On a clean Microsoft source the redundant-data
cleaner found nothing extra to remove in the documented Core example
(`docs/usage.md`), and its removed logical bytes are explicitly not a
prediction of ISO savings. On a source that already contains update caches, the
benefit is larger.

**Servicing/recovery risk.** Low. Servicing-sensitive paths are retained when
pending operations exist or cannot be assessed [CODE]. `Windows\System32\Recovery`
is never a cleanup target.

**Gaming risk.** None.

**Rollback.** Rebuild; caches are not needed after first boot anyway.

### 4.8 Setup-media payload omission

**What it is.** Leaving optional setup files out of the ISO staging tree.
Implemented today: `OmitNetFx3SetupPayload` (skips `sources\sxs`) and the
optional `ShrinkBootImage` (re-exports only the Setup index of `boot.wim` into a
maximum-compressed single-index bootable WIM) [CODE].

**Benefit.**
- `sources\sxs`: **71,656,916 bytes (about 68.3 MiB) measured** on the
  documented media [MEASURED] (`docs/usage.md`).
- `ShrinkBootImage`: medium [EXPECTED], unmeasured; the engine reports both
  boot-image sizes and warns when no reduction occurred [CODE]. It is off in
  all shipped recipes.

**Servicing/recovery risk.** Low. Omitting `sources\sxs` means .NET 3.5 cannot
be enabled offline from this media; Windows Update can still supply it, and it
can still be enabled *during* the build from the original source [CODE].
Shrinking `boot.wim` keeps the Setup index, its fonts, input languages and
native drivers, but drops the other index (normally the WinPE index);
"Repair your computer" tooling from the media should be verified in a VM before
making it a default.

**Gaming risk.** Medium for the `sxs` omission: many older games and launchers
require .NET Framework 3.5. Shrinking Setup media has no runtime effect.

**Rollback.** Rebuild with `OmitNetFx3SetupPayload: false`, or set
`EnableNetFx3: true` to integrate .NET 3.5 during the build.

### 4.9 Split-WIM requirements

**What it is.** Not a size lever. A FAT32 USB volume cannot hold a single file
over 4 GiB, and `install.wim`/`install.esd` is several GiB. The ISO itself is
UDF (`-u2`), so a multi-GiB install image is fine inside it [CODE].

**Benefit.** None - splitting adds a little overhead.

**Requirement.** To deliver the image on FAT32, the install image must be
split (`dism /Split-Image`, producing `install.swm`, `install2.swm`, ...) and
Windows Setup reads split SWM media. Alternatively use an NTFS USB volume. The
builder **rejects SWM as input** and does not produce split output today
[CODE]; the audit also refuses SWM input [CODE].

**Servicing/recovery risk.** n/a.

**Gaming risk.** n/a.

**Rollback.** n/a.

### 4.10 Rejected levers

These are refused on purpose and must not be reintroduced as "size hacks":

| Rejected | Why |
| --- | --- |
| Manual deletion of `Windows\WinSxS` folders | WinSxS is hard-link backed; deleting "old" folders can corrupt current components, break Windows Update, servicing and WinRE, and is unsupported by Microsoft. The shipped guard forbids ComponentPayload/FilePayload expert actions and the shipped recipes never select them |
| `/ResetBase` in shipped profiles | Installed updates become permanently uninstallable; only Core uses it, with an explicit acknowledgement |
| Core pruning / removing `winre.wim` | Destroys servicing and recovery; Core only, never shipped |
| Deleting `pending.xml` or faking CBS state to make cleanup run | Corrupts servicing; the engine refuses instead and keeps pending work |
| Reservicing/copying "prepared" installers or reusing the source install image | No longer supported; recipes are rejected with migration guidance |
| Reserved-storage removal, hardware bypass, Defender/Update disabling | Not size optimizations: they weaken updates, security or supportability; `hardware-bypass` and `device-encryption` are forbidden in shipped profiles by `guard-policy.json` |
| Registry tricks to make DISM skip verification, taking ownership of TrustedInstaller files, removing component manifests by hand | Unsupported and unverifiable; the engine verifies every DISM operation instead |

---

## 5. What must remain for Windows Update and WinRE

### 5.1 Windows Update

Keep:

- `Windows\WinSxS` and its manifests, and the `COMPONENTS` hive - the component
  store is the update database.
- `Windows\servicing` (CBS and the servicing stack), `TrustedInstaller`,
  `wuauserv`, `UsoSvc`, `WaaSMedicSvc`, `BITS`, `CryptSvc`, `msiserver`,
  `Winmgmt`, `sppsvc` (activation state).
- `AppXSvc` and `ClipSVC` if Store apps must update.
- The network stack (`Dhcp`, `Dnscache`, `NlaSvc`, `netprofm`, `Nsi`) and
  `mpssvc`/`BFE` for update delivery and security.
- Defender (`WinDefend`, `WdFilter`, `WdNisSvc`, `SecurityHealthService`).
- Reserved storage (kept by the shipped recipes) so updates have space.
- No `/ResetBase` if update uninstallability matters. `/StartComponentCleanup`
  alone is compatible with it.
- A settled servicing state: pending operations are allowed to complete at
  first boot rather than being deleted.

The listed services and the servicing registry areas are protected by
`FeatherCatalog` and `guard-policy.json`, and the offline audit records their
actual state (`wuauserv` manual, `WinDefend` automatic in the recorded runs)
[MEASURED].

### 5.2 WinRE

Keep:

- `Windows\System32\Recovery\winre.wim` and `ReAgent.xml`.
- The `WinREAgent` service (protected).
- The recovery partition created by Setup (outside the image, but it receives
  `winre.wim`).
- WinSxS payload that WinRE servicing references - another reason not to delete
  components by hand.
- `VSS` remains protected as well (restore points and backup).

Core is the only flavor that removes `winre.wim` and runs `/ResetBase`
[CODE], and all three shipped recipes are Regular.

---

## 6. Recommendation for v0.3.0

### 6.1 Settings per profile

| Setting | Balanced | Low-RAM | Ultra Low-RAM | Recommendation |
| --- | --- | --- | --- | --- |
| `Compression` | `Recovery` | `Recovery` | `Recovery` | Keep. It is the smallest output; do not switch to Maximum/Fast without a measured A/B |
| `cleanup` option | yes | yes | yes | Keep: `/StartComponentCleanup` without `/ResetBase` |
| `RemoveRedundantData` | yes | yes | yes | Keep: free on clean media, useful on serviced media |
| `CompactInstallation` | true | true | true | Keep: it is the only lever that can reduce post-boot disk usage, and it is invisible to the ISO |
| `TurboMode` | true | true | true | Keep: build time only, final compression unchanged |
| `OmitNetFx3SetupPayload` | false | true | true | Balanced keeps .NET 3.5 availability; the low-RAM profiles document the trade-off |
| `ShrinkBootImage` | false | false | false | Keep off until the WinPE-index loss is VM-verified and the byte saving is measured |
| `IsoSizeLimitBytes` | null | null | null | Only for the extreme `cd700-custom` recipe |

Rationale: every shipped profile already uses the safe maximum for the levers
that keep servicing and recovery intact. What remains is either (a) measurement
of already-implemented choices, or (b) levers whose risk (media repair tools,
.NET 3.5, Xbox services) is not yet VM-verified. None of them justifies
changing a default now.

Do **not** add to shipped recipes: `/ResetBase`, Core pruning, manual WinSxS
deletion, WinRE removal, reserved-storage removal, `edge-files`/WebView2
removal, WOW64/IME/speech/print-driver removal, language-pack removal or any
pending-operations hack. The guard policy already forbids most of them.

### 6.2 Gaming caveat already present

The low-RAM and ultra recipes remove the Xbox apps and disable
`XblAuthManager`, `XblGameSave` and `XboxNetApiSvc`, which is a medium gaming
risk (`recipe-compatibility-review.md`: Game Pass sign-in and Xbox-enabled
Store games may fail; controller accessory management remains an open
question). This is a profile choice, not a size lever, but it must be stated in
any v0.3.0 release note that recommends a low-RAM profile for gaming.

### 6.3 What to measure before changing anything

1. **Compression A/B.** Same source ISO and recipe, three builds with
   `Recovery`, `Maximum`, `Fast`. Record ISO bytes, `image.wimBytes`, applied
   volume delta and `timings.json` per stage. One comparison settles the largest
   open question.
2. **Capability removal.** Audit with and without `language-extras` and
   `legacy-capabilities`; record install-image bytes and capability counts.
3. **ShrinkBootImage.** Record boot.wim before/after (already in the report)
   and verify "Repair your computer" and driver injection in the QEMU workflow.
4. **Post-boot disk usage.** Boot the image in the v0.3.0 QEMU workflow or a
   Hyper-V VM and run `Measure-FeatherVM.ps1`; record `C:` used bytes with
   Compact OS on and off. This is the only way to know whether §4.5's expected
   benefit is real.
5. **Gaming smoke test.** Controller input, an Xbox-enabled Store game and a
   .NET 3.5 game/launcher on each profile. None of this is currently tested.

---

## 7. Open questions

| Question | Status |
| --- | --- |
| How many bytes does Recovery ESD save over Maximum WIM on current media? | UNMEASURED |
| How many bytes do `language-extras` / `legacy-capabilities` save? | UNMEASURED |
| How much does Compact OS reduce post-boot usage? | UNMEASURED (needs a VM) |
| How many bytes does `ShrinkBootImage` save, and does media repair still work? | UNMEASURED |
| Does WinRE still run after installation from a Feather11 ISO? | NOT TESTED in CI (Regular keeps `winre.wim`; VM verification pending) |
| Do the low-RAM Xbox service changes break controllers or Game Pass? | UNVERIFIED (documented open question) |
| What is post-boot disk usage per profile? | NOT TESTED |
