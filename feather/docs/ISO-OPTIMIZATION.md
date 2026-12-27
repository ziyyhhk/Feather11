# Feather11 ISO Size Reduction Strategy

Current ISO: 6,325,592,064 bytes (~5.89 GiB). Current WIM: 5,523,292,538 bytes.
Target: below 5 GB (stretch ~4 GB).

This document describes the safe size-reduction levers available in Feather11,
how they map to code, and the expected savings of each. All changes preserve
servicing, cumulative updates, recovery components, gaming dependencies, and
drivers. Nothing here deletes from WinSxS by hand.

## 1. ESD vs WIM compression (Compression enum)

`Compression` in `Models.cs:6` (`Recovery`, `Maximum`, `Fast`) controls the
final `/Export-Image /Compress:` mode in `BuildEngine.Tail.cs:241-265`:

| Value | DISM flag | Output file | Typical ratio | Notes |
|---|---|---|---|---|
| `Recovery` | `/Compress:recovery` | `install.esd` | Best | Microsoft recovery-image format. Smallest output. |
| `Maximum` | `/Compress:max` | `install.wim` | Good | WIM format, widely mountable. Typically 5-15% larger than recovery. |
| `Fast` | `/Compress:fast` | `install.wim` | Lowest | Fastest build, largest output. Not suitable for size targets. |

The current low-RAM recipe uses `Recovery` (ESD), which is already the best
compression mode. Switching to `Maximum` produces a WIM instead of an ESD and
usually **increases** the install image by several hundred megabytes. Use
`Maximum` only if downstream tooling requires a WIM; keep `Recovery` for the
smallest possible ISO.

## 2. Export only the required edition

`BuildEngine.cs:216-217` runs `DISM /Export-Image` with a single
`/SourceIndex`, copying only one edition (Pro by default via
`ImageDefaults.cs:12-13`) into the working WIM. The source multi-edition
install.wim/esd is never carried into the ISO.

Savings: ~1-2 GB (eliminates Home, Pro for Workstations, Enterprise, etc. from
the install image). Already applied in all recipes.

## 3. Removing language packs

### language-extras (Capability, already in CleanupCatalog)

Removes `Language.Handwriting`, `Language.OCR`, `Language.Speech`,
`Language.TextToSpeech` payloads for every image language. Basic language
support is retained.

Savings: ~100-250 MB. Already selected in the low-RAM recipe.

### language-packs (new Capability option — see CleanupCatalog additions)

Removes basic language packs for the most common non-English locales
(es-ES, fr-FR, de-DE, it-IT, ja-JP, ko-KR, zh-CN, zh-TW, ru-RU, pt-BR) while
retaining en-US. Matched by DISM capability identity prefix
(`Language.Basic~<lang>~`).

Savings: ~300-600 MB depending on how many locale packs are present in the
source.

## 4. Features on Demand removal

Existing options (CleanupCatalog, OptionKind.Feature):

| Option | Targets | Savings |
|---|---|---|
| `legacy` | Internet-Explorer-Optional-* | ~30-60 MB |
| `xps` | Printing-XPSServices-Features | ~20-40 MB |
| `workfolders` | WorkFolders-Client | ~10-25 MB |
| `recall-feature` | Recall | ~10-30 MB |

New options (see CleanupCatalog additions):

| Option | Targets | Savings |
|---|---|---|
| `print-to-pdf` | Printing-PrintToPDFServices-Features | ~30-60 MB |
| `printing-foundation` | Printing-Foundation-Features | ~40-80 MB |
| `open-ssh-client` | OpenSSH.Client | ~5-10 MB |

All use `/Disable-Feature /FeatureName:<name> /Remove /NoRestart` via
`BuildEngine.cs:381-383`. Features already disabled-with-payload-removed are
skipped (`BuildEngine.cs:362-364`).

## 5. Optional capabilities removal

Existing `language-extras` (Capability) removes speech/OCR/handwriting/TTS.
New `language-packs` (Capability) removes non-en-US basic language packs.

Capabilities are removed via `RemoveCapabilitiesAsync` in
`BuildEngine.Capabilities.cs`, using `DISM /Remove-Capability`. Deferred
uninstalls are detected and not counted as complete
(`DismClient.cs:107-117`).

Savings: ~100-600 MB combined with language-extras.

## 6. Provisioned app removal

Existing App options remove ~20 provisioned apps (Copilot, Outlook, Teams,
Xbox, Bing apps, Office promos, Clipchamp, Solitaire, Phone Link, Feedback,
Dev Home, social apps, Maps, Quick Assist, OEM promos, Media Player,
utilities, Camera).

Removal uses `DISM /Remove-ProvisionedAppxPackage /PackageName:<id>` via
`BuildEngine.cs:325-327`. Only apps actually present in the image are removed;
missing ones are logged and skipped.

New options (see CleanupCatalog additions):

| Option | Targets | Savings |
|---|---|---|
| `calculator` | Microsoft.WindowsCalculator | ~30-50 MB |
| `photos` | Microsoft.Windows.Photos | ~100-150 MB |
| `paint` | Microsoft.Paint, MSPaint, 3D Viewer, OneNote | ~80-120 MB |
| `terminal` | Microsoft.WindowsTerminal | ~60-100 MB |

Gaming dependencies are preserved: Xbox sign-in, Game Bar, and related gaming
components remain unless the `xbox` app option is explicitly selected (already
present). .NET, WOW64, DirectX, and graphics/audio/input drivers are never
touched by these options.

## 7. Eliminating duplicated files

### RemoveRedundantData (`OfflineDataCleaner`)

Cleans `Windows\SoftwareDistribution\Download`, `Windows\Temp`,
`Users\Default\AppData\Local\Temp`, CBS/DISM logs, memory dumps, WER reports.
Skipped entirely when pending servicing operations are detected
(`OfflineDataCleaner.cs:50-57`), so cumulative updates are never endangered.

Savings: ~50-150 MB. Already enabled (`RemoveRedundantData: true`).

### remove-extra-media (NativePayloadOption, File kind)

Removes `Windows\Web`, `Windows\Media`, `Windows\Help`, `Windows\Cursors`
(bundled wallpapers, system sounds, help files, cursor artwork). Does not
remove drivers, fonts, or recovery components.

Savings: ~150-300 MB. Requires `ExpertAcknowledged` and `Mode: Custom`.

### ShrinkBootImage

Rebuilds `boot.wim` with a single bootable Setup index at `/Compress:max`
via `SetupInstaller.ExportSmallerBootImageAsync` (`SetupInstaller.cs:13-31`).
Setup, GUI, and native driver files are retained. Safe — not a WinSxS deletion.

Savings: ~100-300 MB.

## 8. Servicing optimization

- `/StartComponentCleanup` is run **without** `/ResetBase`
  (`BuildEngine.Cleanup.cs:27-29`), so superseded components are removed while
  installed updates remain uninstallable. Cumulative updates continue to work.
- WinSxS is never manually deleted. Component payload trimming (`TrimCore`)
  is only used by the Core flavor, which requires explicit acknowledgement
  and is **not** part of the low-RAM recipe.
- `OmitNetFx3SetupPayload: true` removes `sources\sxs\*` from the staged
  ISO media (`MediaStager.cs:19`), saving the .NET 3.5 setup source while
  keeping `.NET 3.5` enablement possible from external media.
- Recovery (`winre.wim`) is retained. `TrimCore` removes it only in Core
  flavor, which is acknowledged as unserviceable and not used here.

## 9. oscdimg settings

`BuildEngine.Tail.cs:325-341` calls oscdimg with:

```
-m -o -u2 -udfver102 -bootdata:2#p0,e,b<etfsboot.com>#pEF,e,b<efisys.bin> <staging> <output.iso>
```

- `-m`: no maximum size check (allows large ISOs during build).
- `-o`: optimize for duplicate files (hard-link dedup within the ISO).
- `-u2`: UDF version 2.
- `-udfver102`: UDF 1.02 for broad UEFI/BIOS compatibility.
- Boot data includes both BIOS (`etfsboot.com`) and UEFI (`efisys.bin`) boot
  images for hybrid boot support.

These settings already minimize ISO overhead. No further oscdimg flags are
recommended; `-compress` is not supported by oscdimg and compression happens
at the WIM/ESD level, not the ISO level.

## 10. Compression.Maximum vs Recovery — decision

| Goal | Recommended setting |
|---|---|
| Smallest ISO (<5 GB target) | `Recovery` (ESD, `/Compress:recovery`) |
| WIM compatibility | `Maximum` (WIM, `/Compress:max`) |
| Fastest build | `Fast` (not suitable for size targets) |

`Recovery`/`ESD` achieves the best compression ratio. Switching to
`Maximum` may add 300-700 MB to the install image. If the <5 GB target is at
risk, prefer `Recovery` and rely on the other levers below.

## 11. Expected size savings summary

Baseline ISO: ~6,325,592,064 bytes (~5.89 GiB)

| Change | Est. savings | Safe? | Already in recipe? |
|---|---|---|---|
| Export single edition | ~1-2 GB | Yes | Yes |
| `language-extras` (capabilities) | ~100-250 MB | Yes | No — add |
| `legacy-capabilities` | ~50-100 MB | Yes | No — add |
| `language-packs` (non-en-US) | ~300-600 MB | Yes (en-US kept) | No — add |
| `calculator` app | ~30-50 MB | Yes | No — add |
| `photos` app | ~100-150 MB | Yes | No — add |
| `paint` app | ~80-120 MB | Yes | No — add |
| `terminal` app | ~60-100 MB | Yes | No — add |
| `print-to-pdf` feature | ~30-60 MB | Yes | No — add |
| `printing-foundation` feature | ~40-80 MB | Yes | No — add |
| `open-ssh-client` feature | ~5-10 MB | Yes | No — add |
| `remove-extra-media` | ~150-300 MB | Yes | No — add (expert) |
| `ShrinkBootImage` | ~100-300 MB | Yes | No — add |
| `RemoveRedundantData` | ~50-150 MB | Yes | Yes |
| **Subtotal (new changes)** | **~1.1-2.4 GB** | | |
| Compression Recovery→Maximum | **+300-700 MB** (penalty) | | Change requested |

Projected result: **~4.4-5.4 GiB** depending on source image composition and
whether `Recovery` or `Maximum` compression is used. With `Recovery` compression
and all new options, sub-5 GB is achievable. With `Maximum`, it is tighter but
still plausible if language packs and media payloads are present in the source.

## 12. Constraints respected

- No manual WinSxS deletion.
- `/StartComponentCleanup` without `/ResetBase` — servicing preserved.
- Recovery components (`winre.wim`) retained.
- Gaming dependencies (Xbox, .NET, WOW64, DirectX, drivers) untouched.
- Printer/scanner drivers not removed unless `remove-print-drivers` is
  explicitly selected (not in shipped recipe).
- IME/speech/print-driver native payload options are available but not
  selected by default; they require `ExpertAcknowledged`.
