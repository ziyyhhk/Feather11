# Audit script review - Invoke-FeatherAudit.ps1

Line-by-line review of `feather/scripts/Invoke-FeatherAudit.ps1` and of how
`.github/workflows/build.yml` and `.github/workflows/benchmark.yml` consume it.
No script or workflow file was changed; this document is the only output.

| Field | Value |
| --- | --- |
| Project | Feather11 (based on Tiny11 Builder) |
| Branch | `feather11` |
| Owners (roles) | Benchmark Engineer (31), Storage Optimization Engineer (13), DISM Engineer (27) |
| Artifacts reviewed | `feather/scripts/Invoke-FeatherAudit.ps1` (240 lines), `.github/workflows/build.yml`, `.github/workflows/benchmark.yml`, `feather/docs/BENCHMARKING.md` |
| Method | Line-by-line read; strict-mode behaviour probed in isolated PowerShell 5.1 snippets on the reference host; real DISM output labels cross-checked against the repository's own parsers (`src/Tiny11Builder.Core/DismClient.cs`, `ImageInventory.cs`) |
| Executed? | **No.** The script needs a Windows ISO; this host has no ISO and DISM refuses to run without elevation. DISM-format claims below are marked where they need a real 24H2/25H2 image. |
| Date | 2026-12-18 |
| Status | Review complete; findings ranked below |

## 1. Verdict

The design (mount the ISO read-only, apply one index to scratch, measure the
volume delta, read the offline hives, query DISM) is sound and genuinely
read-only. The implementation is not yet trustworthy:

- On a real Windows image the audit **cannot finish**: line 155 dereferences a
  missing `Start` value under `Set-StrictMode -Version Latest` (BLOCKER). Real
  images have dozens of such keys.
- When it fails, `.github/workflows/build.yml` keeps the run green
  (`continue-on-error`) and the summary only says "NOT TESTED" (HIGH).
- If it did finish, at least one reported field would always be wrong
  (`image.version` is the DISM tool version, HIGH) and the five DISM inventory
  counts would silently report `0` on any DISM error (HIGH).
- The footprint method is the right cheap idea but its caveat overstates what
  it measures (MEDIUM), and the scratch WIM copy is unnecessary for the common
  case and makes the documented "25 GB free" too optimistic (MEDIUM).

## 2. Findings

Severity: **BLOCKER** = the audit cannot produce a report on a real image;
**HIGH** = wrong or lost data in the normal path; **MEDIUM** = wrong in specific
but realistic conditions; **LOW** = edge case or hardening; **NIT** = cosmetic.

| ID | Severity | Location | Finding |
| --- | --- | --- | --- |
| B1 | BLOCKER | `Invoke-FeatherAudit.ps1:155` | `.Start` on a $null `Get-ItemProperty` result throws under StrictMode for service keys without a `Start` value |
| H1 | HIGH | `build.yml:113-123,141,157-162` | `continue-on-error` swallows audit failure; run stays green; summary cannot say why |
| H2 | HIGH | `Invoke-FeatherAudit.ps1:112-118` | `image.version` captures the DISM banner version, not the image version |
| H3 | HIGH | `Invoke-FeatherAudit.ps1:187-198` | Exit codes of the five DISM inventory queries are ignored; failures become `0` counts |
| H4 | HIGH | `Invoke-FeatherAudit.ps1:226-240` | Report is written only on success and only after scratch deletion; any failure or timeout loses everything and deletes the DISM log |
| M1 | MEDIUM | `Invoke-FeatherAudit.ps1:104,109,126` | After ESD export the image is index 1, but `$Index` is reused against the exported WIM |
| M2 | MEDIUM | `Invoke-FeatherAudit.ps1:23,106` | WIM copy into scratch is unnecessary; "25 GB free" is too low; no free-space check |
| M3 | MEDIUM | `Invoke-FeatherAudit.ps1:123-135` | Volume delta includes the DISM log and any other volume writer; `Used` can be $null; caveat wording is wrong |
| M4 | MEDIUM | `Invoke-FeatherAudit.ps1:128-129` | Recursive enumeration can abort the run after the expensive apply (long paths, ACLs) and walks the tree twice |
| M5 | MEDIUM | `Invoke-FeatherAudit.ps1:227,232-235` | Hive unload failures ignored; scratch deletion then fails silently |
| M6 | MEDIUM | `Invoke-FeatherAudit.ps1:94-97,228-231` | An ISO already mounted before the run is dismounted by the `finally` |
| M7 | MEDIUM | `Invoke-FeatherAudit.ps1:193-197` | Counts ignore DISM states: capabilities include "Not Present", packages include superseded/staged |
| M8 | MEDIUM | `Invoke-FeatherAudit.ps1:190,196` | `Get-Drivers` default output format is unverified; a table format yields `drivers = 0` |
| M9 | MEDIUM | `Invoke-FeatherAudit.ps1:49,110,142-148` | Errors carry only an exit code, never the tool output; CI failures are undebuggable |
| L1 | LOW | `Invoke-FeatherAudit.ps1:34-44,94,141` | No elevation pre-check although mount, DISM apply and `reg load` require admin |
| L2 | LOW | `Invoke-FeatherAudit.ps1:52-60` | `Get-RegValue` returns `$null` for absent, unreadable and hive-missing alike |
| L3 | LOW | `Invoke-FeatherAudit.ps1:218,224` | `$tasks.Count` throws if the Tasks directory is missing or holds one file |
| L4 | LOW | `Invoke-FeatherAudit.ps1:96` | `($disk \| Get-Volume).DriveLetter` throws a raw StrictMode error if no volume is returned |
| L5 | LOW | `Invoke-FeatherAudit.ps1:238` | Non-atomic write; UTF-8 BOM under 5.1; summary step does not tolerate a truncated file |
| L6 | LOW | `build.yml:120-123`, `benchmark.yml:69-72` | `-Index` is never passed from the workflow |
| L7 | LOW | `Invoke-FeatherAudit.ps1:141-149` | Fixed hive names and a volume-wide delta make concurrent audits collide |
| L8 | LOW | `Invoke-FeatherAudit.ps1:100-107` | Split WIM (`install.swm`/`install2.swm`) is not handled |
| L9 | LOW | `Invoke-FeatherAudit.ps1` overall | No parsing tests; every regex is only exercised by a real ISO run |
| N1 | NIT | `Invoke-FeatherAudit.ps1:192` | `packages.packages` naming |
| N2 | NIT | `Invoke-FeatherAudit.ps1:166` vs `BENCHMARKING.md:16` | `Audiosrv` in the script, "Audio" in the docs |
| N3 | NIT | `Invoke-FeatherAudit.ps1:73` | `generatedAt` is the start time, not the report time |
| N4 | NIT | `Invoke-FeatherAudit.ps1:240` | Full JSON echoed into the step log |
| N5 | NIT | `Invoke-FeatherAudit.ps1:193-197` | Patterns anchored at column 0 without `\s*` tolerance (in-repo parsers allow it) |

### 2.1 BLOCKER

#### B1 - Service loop crashes on keys without `Start` (`Invoke-FeatherAudit.ps1:155`)

```powershell
$start = (Get-ItemProperty -LiteralPath $service.PSPath -Name Start -ErrorAction SilentlyContinue).Start
```

`Get-ItemProperty -Name Start -ErrorAction SilentlyContinue` returns nothing when
a service key has no `Start` value. Under `Set-StrictMode -Version Latest`
(line 44) the following `.Start` is a property access on `$null` and throws
`The property 'Start' cannot be found on this object.` The
`-ErrorAction SilentlyContinue` only silences the cmdlet, not the property
access (reproduced locally).

Evidence: on the reference host, 57 of 742 direct children of
`HKLM\SYSTEM\CurrentControlSet\Services` have no `Start` value - for example
`adsi`, `crypt32`, `Lsa`, `Winsock`, `WinSock2`, `xmlprov`, `.NET CLR Data`,
`PerfOS`. These are legacy COM/performance/namespace registrations that exist
across Windows versions, so Windows 11 24H2/25H2 images have them too.

Impact: the audit throws before the report is written. In `build.yml` the step
is `continue-on-error`, so the build stays green (see H1).

Fix - read the property defensively (the pattern already exists in this repo as
`Get-PropertyValue` in `feather/scripts/Measure-FeatherVM.ps1:70-76`):

```powershell
$item = Get-ItemProperty -LiteralPath $service.PSPath -Name Start -ErrorAction SilentlyContinue
$start = if ($null -ne $item) { $item.PSObject.Properties['Start'].Value } else { $null }
$starts[$service.PSChildName] = if ($null -eq $start) { -1 } else { [int]$start }
```

Optionally skip keys without `Start` from the service statistics entirely: they
are not services (see L10/N2 note in section 3.3).

### 2.2 HIGH

#### H1 - Audit failure is swallowed by the build workflow (`build.yml:113-123,141,157-162`)

The audit step is `continue-on-error: true` (line 115). A failed or timed-out
audit therefore does not fail the job, the run is reported green, and
`benchmark.json` is simply absent. The summary step (lines 141 and 157-162)
prints `NOT TESTED (audit failed or skipped)` - it does distinguish success from
failure, but not failure from skip (there is no skip path in `build.yml`), and
it never prints the error. The only other signal is the yellow step annotation;
the audit's `dism.log` is deleted by the script's own `finally` before anyone
can read it, and no audit transcript is uploaded.

Fix (any of these; the first two are cheap):

```yaml
- name: Measure installed footprint and offline configuration
  id: audit
  continue-on-error: true
  ...
```

then, in "Compose build summary" (around line 141):

```powershell
$auditOutcome = '${{ steps.audit.outcome }}'
if ($auditOutcome -ne 'success') {
  Write-Host "::warning title=Feather11 audit $auditOutcome::The offline audit did not produce a report."
}
$summary.audit = $auditOutcome
```

and add an `- Audit: <outcome>` line to `build-summary.md`. Better: drop
`continue-on-error` now that `benchmark.yml` exists as a strict path, or keep the
build green but upload the audit transcript/DISM log on failure. Also consider
`-Index $env:FEATHER_IMAGE_INDEX` (L6) while touching the step.

#### H2 - `image.version` is the DISM tool version (`Invoke-FeatherAudit.ps1:112-118`)

DISM prints a banner before the image details:

```
Deployment Image Servicing and Management tool
Version: 10.0.26100.1742
...
Version : 10.0.26100
```

The pattern `(?m)^Version\s*:\s*(.+)$` allows zero spaces before the colon, so
it matches the banner first, and `-match` returns the first match. The
repository's own parser already knows this: `DismClient.cs:134` says
*"The tool banner uses 'Version:', while image metadata uses 'Version :'"* and
`ParseImage` deliberately takes the last match.

Fix: require whitespace before the colon, or take the last match:

```powershell
$field = { param($pattern)
    $m = [regex]::Matches($text, $pattern)
    if ($m.Count -gt 0) { $m[$m.Count - 1].Groups[1].Value.Trim() } else { $null } }
# or: '(?m)^Version\s+:\s*(.+)$'
```

#### H3 - DISM inventory exit codes are ignored (`Invoke-FeatherAudit.ps1:187-198`)

`/Get-Packages`, `/Get-ProvisionedAppxPackages`, `/Get-Capabilities`,
`/Get-Drivers` and `/Get-Features` are invoked without checking
`$LASTEXITCODE`. If DISM fails (image in use, unsupported option, servicing
error), the output is an error message, `Select-String` finds nothing, and the
report states `packages = 0`, `provisionedApps = 0`, `drivers = 0`, ... Those
look like measurements. (`Select-String` on `$null` returns 0 matches without
error, verified locally.)

Fix: a small helper that captures output and throws on failure:

```powershell
function Invoke-Dism {
    param([string[]]$Arguments)
    $output = & dism.exe /English @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "dism $($Arguments -join ' ') failed with exit code $LASTEXITCODE`n$($output | Select-Object -Last 20 | Out-String)"
    }
    return $output
}
$packages = Invoke-Dism @("/Image:$apply", '/Get-Packages')
# ...
```

This also covers M9 for these calls.

#### H4 - The report is written only after cleanup and only on success (`Invoke-FeatherAudit.ps1:226-240`)

The JSON write (line 238) is outside the `try/finally`, so it runs only if the
`try` completed. Any failure - apply error, hive error, B1 - reaches `finally`,
which deletes the scratch tree including `dism.log`, and then the exception
propagates: nothing is written. A step timeout (60 min in both workflows) has
the same effect. On a successful run, the multi-GB scratch deletion happens
*before* the report is written, so a slow or killed deletion also loses a
completed measurement.

Fix: always write, write before deleting, and keep the original exception:

```powershell
$failure = $null
try {
    ... collect everything ...
} catch {
    $failure = $_
} finally {
    ... unload hives / dismount ISO ...
}
$report.status = if ($failure) { 'failed' } else { 'ok' }
if ($failure) { $report.error = $failure.Exception.Message }
$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $outputFull -Encoding UTF8
... remove scratch (best effort) ...
if ($failure) { throw $failure }
```

Consumers already test `$benchmark.installed`, so a partial report is safe for
`build.yml`; add `status` checks in `benchmark.yml` (see L5).

### 2.3 MEDIUM

#### M1 - ESD export renumbers the image, but `$Index` is kept (`Invoke-FeatherAudit.ps1:104,109,126`)

`/Export-Image /SourceIndex:$Index /DestinationImageFile:$wim` writes a new WIM
containing only the exported image - its index is 1. Lines 109 and 126 then use
`/index:$Index` and `/Index:$Index` against `$wim`. With any source index other
than 1 this fails ("The specified index does not exist"). This does not affect
the CI path (Feather11.iso is a single-edition export), but
`BENCHMARKING.md` advertises `-Index <index>` for comparing against stock
Windows media, and the default recipe compression is `Recovery`
(`Models.cs:67`), so the ESD branch is the normal one.

Fix: after the export, operate on index 1 of `$wim` (keep `$Index` for the
source), or re-read the exported WIM's index list before applying.

#### M2 - The install.wim copy is unnecessary and the space estimate is too low (`Invoke-FeatherAudit.ps1:23,106`)

For the WIM case, `Copy-Item` duplicates the compressed image into scratch even
though DISM can apply directly from the read-only ISO (`/Apply-Image
/ImageFile:<mounted>\sources\install.wim`), and the ISO stays mounted until the
`finally`. The copy costs the compressed WIM's size in scratch plus I/O time.
The ESD export is the same kind of intermediate, and `/Apply-Image` can read an
ESD directly (Windows Setup applies `install.esd`), so the export is only needed
if `/CheckIntegrity` cannot run against a solid ESD - verify on a real image.

Space consumed: the compressed WIM size - exactly the value the report later
records as `image.wimBytes`. The applied image then adds its uncompressed size
(`Size` in `/Get-WimInfo`). The documented "at least 25 GB free" (line 23) is
therefore borderline: WIM + applied image + log can exceed it.

Fix:

- In the WIM branch set `$wim = $sourceWim` (no copy); keep an export only when
  an ESD really must be materialized.
- Parse `Size` from `/Get-WimInfo` and fail fast:
  `if ((Get-PSDrive -Name $volumeName).Free -lt $size + $wimBytes + 2GB) { throw ... }`.
- Update the help text and `BENCHMARKING.md` with the formula, not a fixed 25 GB.

#### M3 - Volume delta: measurement bookkeeping and caveat (`Invoke-FeatherAudit.ps1:123-135`)

Answers to the specific questions:

- **Is `(Get-PSDrive).Used` valid for the scratch volume?** Yes for a local NTFS
  volume: it is the whole-volume allocated byte count (size minus free space),
  returned as `UInt64` (verified on the reference host). It is `$null` for
  network drives and other providers - the script would then compute
  `[long]($null - $null)` and report `0` without warning.
- **Does it double count hard links?** No. NTFS allocates one file record and
  one set of clusters per file; every hard link points at it, so the volume
  delta counts the WinSxS links once. That part of the note is correct.
  (`logicalFileBytes`, line 132, is the opposite: it sums per link and ignores
  compression.)
- **What else writes to the volume during apply?** The DISM log at `$dismLog`
  (inside the measured scratch tree), NTFS metadata growth ($MFT, $LogFile, USN
  journal), the pagefile if it lives on that volume, the Actions runner and any
  other process writing to the same drive, and cluster rounding. The scratch
  WIM is correctly excluded because `$before` is taken after it is written
  (lines 106/124).
- **What the report does not record:** the volume name, used/free before and
  after, the DISM log size, and any guard against a negative or `$null` delta.

Suggested caveat wording (replaces line 135):

> Allocated-bytes delta of the whole scratch volume (`Get-PSDrive Used` = size
> minus free space) across the DISM apply. Hard-linked files are counted once
> and allocation honours compression, but the value is volume-wide, not
> isolated to the apply directory: NTFS metadata, the DISM log, the pagefile if
> it is on this volume, and anything else writing to the volume during the
> apply are included. The scratch copy of install.wim is excluded because the
> baseline is taken after it is written. This is a pre-first-boot figure;
> Windows creates more files on first boot, so it is not the final installed
> size.

Cheap improvements (in priority order):

1. Move the DISM log out of the measured volume (for example next to
   `$outputFull`): removes its inflation *and* preserves it for debugging.
2. Record `volume`, `usedBefore`, `usedAfter`, `freeBefore`, `freeAfter` and
   `dismLogBytes`; assert `usedDelta` equals `freeBefore - freeAfter` and is
   positive.
3. Sanity-check the delta against the WIM's uncompressed `Size` and warn when
   they differ by more than a sensible band.
4. If isolation is wanted, apply into a dedicated dynamic VHDX
   (`diskpart`/`Mount-DiskImage`), where the delta cannot be polluted by other
   writers - more code, so only worth it if the number becomes a headline.

#### M4 - Enumeration can abort the run after the apply (`Invoke-FeatherAudit.ps1:128-129`)

`Get-ChildItem -LiteralPath $apply -Recurse -Force -File` runs with
`$ErrorActionPreference = 'Stop'`. A Windows image contains paths longer than
`MAX_PATH`; Windows PowerShell 5.1 cannot read those at all, and PowerShell 7
only can when the OS long-path setting is enabled. One `PathTooLongException`
(or a transient ACL/IO error) kills the run after the multi-minute apply and
before any hive is read. The two calls also walk the ~150k-file tree twice.

Fix: one walk inside `try/catch`, record `enumerationError` instead of
throwing, and split files/directories from the same result:

```powershell
$entries = @()
try { $entries = Get-ChildItem -LiteralPath $apply -Recurse -Force -ErrorAction Stop }
catch { $enumerationError = $_.Exception.Message }
$files = @($entries | Where-Object { -not $_.PSIsContainer })
$directories = @($entries | Where-Object { $_.PSIsContainer })
```

(Never use `@(...)`-less results here: in strict mode `.Count` on a single
object throws, see L3.)

#### M5 - Hive unload result ignored; scratch deletion then fails silently (`Invoke-FeatherAudit.ps1:227,232-235`)

`reg.exe unload` is piped to `Out-Null` and its exit code is never checked. The
registry provider's `RegistryKey` objects are not disposed deterministically, so
an unload can fail with access denied; the hive stays loaded, `Remove-Item
-ErrorAction SilentlyContinue` then cannot delete the hive files, and the
script reports success anyway. On CI the ephemeral runner hides this; on a
development machine it leaves a loaded hive and a partial scratch tree.

Fix: retry with a GC between attempts and warn on failure:

```powershell
foreach ($hive in $loaded) {
    $ok = $false
    foreach ($attempt in 1..3) {
        [GC]::Collect(); [GC]::WaitForPendingFinalizers()
        & reg.exe unload $hive | Out-Null
        if ($LASTEXITCODE -eq 0) { $ok = $true; break }
        Start-Sleep -Milliseconds 500
    }
    if (-not $ok) { Write-Warning "Could not unload $hive; the scratch tree may not be removable." }
}
```

#### M6 - A pre-mounted ISO is dismounted by the script (`Invoke-FeatherAudit.ps1:94-97,228-231`)

`Mount-DiskImage` on an already-attached image normally returns the existing
object instead of failing, and `$mounted` is then `$true` - so the `finally`
dismounts a mount the script did not create (for example an ISO mounted in
Explorer on a developer machine). Conversely, if the mount was made elsewhere,
`Dismount-DiskImage` failing is hidden by `-ErrorAction SilentlyContinue`.

Fix: only touch what you mounted:

```powershell
$alreadyMounted = [bool](Get-DiskImage -ImagePath $iso -ErrorAction SilentlyContinue).Attached
if (-not $alreadyMounted) { $disk = Mount-DiskImage -ImagePath $iso -Access ReadOnly -PassThru }
else { $disk = Get-DiskImage -ImagePath $iso }
...
} finally {
    if ($mounted -and -not $alreadyMounted) { Dismount-DiskImage -ImagePath $iso | Out-Null }
}
```

Also consider dismounting right after the WIM is materialized instead of keeping
the ISO mounted through the whole apply.

#### M7 - Counts ignore DISM states (`Invoke-FeatherAudit.ps1:193-197`)

`/Get-Capabilities` lists every capability the image knows about, including
`State : Not Present`; the script counts identity lines, so the number is "known
capabilities", not "installed capabilities" - a large overcount on a real image.
`/Get-Packages` likewise includes `Superseded`/`Staged`/pending-removal entries.
The repository's own `ImageInventory.ParseIdentityStates` pairs identity with
state for exactly this reason.

Fix: parse identity+state pairs and report both totals:

```powershell
$capabilities = Invoke-Dism @("/Image:$apply", '/Get-Capabilities')
$capabilityStates = @($capabilities | Select-String -Pattern '^Capability Identity\s*:\s*(.+)$').Matches |
    Group-Object { ... } # or reuse the same pair-walking logic as ImageInventory
# report: capabilities = total identities, capabilitiesInstalled = State Installed
```

Minimum fix: add `installedCapabilities` counting
`^State\s*:\s*Installed` between capability blocks, and keep the raw total
clearly named.

#### M8 - `Get-Drivers` format is unverified (`Invoke-FeatherAudit.ps1:190,196`)

The count relies on list output (`Published Name : oem0.inf`). DISM supports
`/Format:{Table|List}`; if the default is a table, the header is a column line
and the count is always 0. This cannot be checked here (no image, no elevation),
so treat it as unverified.

Fix: `Invoke-Dism @("/Image:$apply", '/Get-Drivers', '/Format:List')`, keep the
exit-code check, and assert the count is greater than 0 on stock media (a clean
image always has third-party drivers), throwing or warning if it is 0.

#### M9 - Errors lose the tool output (`Invoke-FeatherAudit.ps1:49,110,142-148`)

`Invoke-Checked` throws `"$FilePath failed with exit code $LASTEXITCODE"` and the
`reg.exe` checks throw one-line messages. Because `build.yml` hides the failure,
the log is the only evidence a user gets - and it has no DISM/reg error text.
DISM writes the useful `Error: 0x...` text to stdout, which is currently
discarded.

Fix: capture output and include its tail in the exception message (see the
`Invoke-Dism` helper under H3; do the same for `reg.exe load`).

### 2.4 LOW

- **L1 - No elevation pre-check (`Invoke-FeatherAudit.ps1:34-44,94,141`).**
  `Mount-DiskImage`, DISM `/Apply-Image` and `reg load` all require an elevated
  session. A non-elevated run fails with an "access denied" from the first
  command that needs it. Fix: check `WindowsPrincipal.IsInRole(Administrator)`
  up front and throw a one-line message (Measure-FeatherVM.ps1 already computes
  this at lines 170-177).
- **L2 - `Get-RegValue` flattens every failure to `$null` (`:52-60`).** An
  unreadable value, a missing hive and an absent value are indistinguishable in
  the report. Fix: return `$null` only for "value not found"; write a warning
  for other exceptions (`$_.CategoryInfo.Category`).
- **L3 - `$tasks.Count` can throw (`:218,224`).** `Get-ChildItem
  -ErrorAction SilentlyContinue` returns `$null` if the Tasks directory is
  missing, and `.Count` on `$null` throws in strict mode (verified); a single
  task file would throw too. Fix: `$taskList = @($tasks)` and use
  `$taskList.Count`. Same `@()` hardening is worth applying to `$files` and
  `$directories` (lines 133-134), even though a real image always has many.
- **L4 - `Get-Volume` nullability (`:96`).** If `Get-Volume` returns nothing,
  `($disk | Get-Volume).DriveLetter` throws a raw strict-mode property error
  before the friendly check on line 97. Fix: `$volume = $disk | Get-Volume;
  $drive = if ($volume) { $volume.DriveLetter } else { $null }`. `Get-Volume`
  does accept a DiskImage from the pipeline (`ByDiskImage` parameter set).
- **L5 - Report write (`:238`).** `Set-Content` is not atomic (a timeout can
  leave truncated JSON, and `build.yml:132`/`benchmark.yml:79` call
  `ConvertFrom-Json` without a guard), and `-Encoding UTF8` writes a BOM under
  Windows PowerShell 5.1 (Measure-FeatherVM.ps1 writes BOM-less UTF-8
  explicitly at lines 500-501). Fix: write to a temp file, `Move-Item -Force`,
  and wrap the consumers' parse in `try/catch`.
- **L6 - `-Index` is never passed (`build.yml:120-123`, `benchmark.yml:69-72`).**
  The workflows rely on the default 1. Feather11.iso has a single edition so it
  is correct today, but a multi-edition output would silently measure the wrong
  image. Fix: pass `-Index $env:FEATHER_IMAGE_INDEX` in `build.yml`.
- **L7 - Concurrency (`:141-149`).** Fixed hive names `HKLM\FeatherAuditSystem`
  etc., and a whole-volume delta, mean two audits running on one machine would
  interfere (the second `reg load` fails; both deltas see both applies). Fix:
  suffix hive names with the run GUID and/or a named mutex; document
  single-instance on a volume.
- **L8 - Split WIM not handled (`:100-107`).** An ISO with
  `sources\install.swm` (+ `install2.swm`) is a valid Windows image but is
  rejected with "no install.wim or install.esd". Fix: detect `.swm` and use
  `/SWMFile:` when applying, or state the limitation in the help.
- **L9 - No tests (`:109-224`).** The regexes and the state parsing are pure
  functions of text and could be tested with fixture strings (the repo already
  has Pester tests for `Feather11.Validation.psm1`). A real-ISO run is not
  needed to catch H2/M7/M8 regressions.

### 2.5 NIT

- **N1 (`:192`)** `packages.packages` reads oddly; prefer
  `packages.total` / `packages.installed`.
- **N2 (`:166` vs `BENCHMARKING.md:16`)** The script lists `Audiosrv`, the docs
  say `Audio`; align them.
- **N3 (`:73`)** `generatedAt` is captured at the start; rename to `startedAt`
  or add `finishedAt`.
- **N4 (`:240`)** Printing the whole JSON duplicates the file content in the CI
  log; a one-line path is enough (the file is uploaded).
- **N5 (`:193-197`)** Patterns such as `^Package Identity` assume column 0. Real
  DISM output has no leading spaces, but the repository's own parsers use
  `^[ \t]*` for safety. Cheap to match that. The `^State\s*:\s*Enabled` pattern
  also lacks an end anchor (harmless today, exact states are `Enabled`,
  `Disabled`, `Enable Pending`, `Disable Pending`, `Removed`).

## 3. Requested deep dives

### 3.1 Strict mode (`Set-StrictMode -Version Latest`, line 44)

Probed locally with PowerShell 5.1 (`Latest` = 3.0 there, same family as 7):

| Construct | Line | Behaviour under strict mode | Verdict |
| --- | --- | --- | --- |
| `$Matches` after `-match` | 112 | Only read in the success branch; `-match` sets `$Matches` in the scriptblock's own scope (verified) | Safe |
| `$LASTEXITCODE` | 49, 110, 142-148 | Always read after a native command ran; reading it before any native command would throw (verified) | Safe |
| `$null.Start` | 155 | Throws "property cannot be found" | **B1** |
| `$null.Current` | 151 | `Get-ItemProperty` is terminating first, so the property read is not reached; but the raw DISM/registry message is not explained | Note |
| `$null.DriveLetter` | 96 | Throws if `Get-Volume` yields nothing | L4 |
| `$null.Count` | 224 | Throws when `$tasks` is `$null` | L3 |
| Scalar `.Count` | 133-134, 224 | Throws on a single item (verified with `(Get-Item x).Count`) | L3 |
| `.Property.Count` | 208 | `.Property` is always `string[]` (verified with 0, 1 and 16 values) | Safe |
| Hashtable dot access | - | Not used; `$h.missing` throws under strict mode while `$h['missing']` returns `$null` (verified) | Safe |
| `$starts.ContainsKey(...)`, `$starts[$name]` | 167 | Safe | Safe |

No uninitialized variable is read before assignment: `$mounted`, `$loaded`,
`$start`, `$xml`, `$before`/`$after`, `$volumeName` are all assigned on every
path that reaches them.

### 3.2 ISO mount, hives and scratch lifecycle

- **ISO mount/dismount:** mounted in `try`, dismounted in `finally` (correct).
  If `Mount-DiskImage` itself throws, `$mounted` stays `$false` and nothing is
  dismounted (correct). The already-mounted case is M6. Dismount failure is
  hidden by `-ErrorAction SilentlyContinue`, but `build.yml:189-198` retries at
  job cleanup.
- **Hive unload:** in `finally` (correct order: hives, then ISO, then scratch),
  but the exit code is ignored (M5). If the step is killed (timeout), `finally`
  does not run at all; the runner cleanup then tries to delete `D:\feather` but
  a loaded hive keeps its files locked. Acceptable on an ephemeral runner, not
  on a developer machine.
- **Scratch deletion:** best effort, silent, and happens before the report is
  written (H4). Deleting ~150k files / ~20+ GB takes minutes; a timeout during
  it loses a completed measurement.
- **Already mounted ISO:** see M6 - the script should record whether it mounted
  the image and only dismount what it mounted.

### 3.3 DISM output parsing (English output)

`/English` is passed to every DISM call, which is correct and makes English
label parsing safe even on a localized runner. Real labels are cross-checked
against the repository's own production parsers.

| Call (lines) | Pattern in script | Real English label | Verdict |
| --- | --- | --- | --- |
| `/Get-WimInfo` (109-118) | `^Name`, `^Edition`, `^Architecture` | `Name :`, `Edition :`, `Architecture :` | OK |
| `/Get-WimInfo` (118) | `^Version\s*:\s*(.+)$` | Banner `Version:` comes before image `Version :` (`DismClient.cs:134`) | **H2** |
| `/Get-Packages` (187,193) | `^Package Identity` | `Package Identity :` (`ImageInventory.cs:20`) | Matches; state ignored (M7); exit code ignored (H3) |
| `/Get-ProvisionedAppxPackages` (188,194) | `^PackageName` | `PackageName :` (`DismClient.cs:162`, `tiny11maker.ps1:200`) | Matches; exit code ignored |
| `/Get-Capabilities` (189,195) | `^Capability Identity` | `Capability Identity :` (`ImageInventory.cs:18`) | Matches; state ignored (M7); exit code ignored |
| `/Get-Drivers` (190,196) | `^Published Name` | List format only | **M8** (verify `/Format:List`) |
| `/Get-Features` (191,197) | `^State\s*:\s*Enabled` | `State : Enabled` (`DismClient.cs:179`) | Matches; no end anchor; count only; exit code ignored |

General notes: `$packages` etc. are string arrays, so `Select-String` works line
by line; if DISM returns nothing the count is a silent `0` (verified). Anchoring
at column 0 is slightly less tolerant than the in-repo parsers
(`^[ \t]*`). The service statistics (line 159) also include the non-service keys
from B1 in `total` once the crash is fixed - consider counting them separately.

### 3.4 Volume-delta footprint method

Covered in detail under M3. Summary of the answers:

- `(Get-PSDrive).Used` is a valid whole-volume allocated-byte count on a local
  NTFS volume (`UInt64`, verified); it is `$null` elsewhere and the script does
  not guard that.
- Hard links are **not** double counted by the volume delta (NTFS allocates
  clusters once per file); the note is right about that.
- Other writers during apply: the DISM log (inside the measured tree), NTFS
  metadata, pagefile if present, the Actions runner, any concurrent process,
  plus cluster rounding.
- The note should stop calling it "the real allocated footprint of the applied
  image" and describe a volume-wide pre-first-boot delta instead (wording in
  M3).
- Cheap better method: move the log off the volume, record used/free on both
  sides plus the log size, cross-check with the WIM's uncompressed size; VHDX
  isolation only if the number becomes headline material.

### 3.5 The install.wim copy

Not necessary for the WIM case: `install.wim` is applied directly from the
mounted read-only ISO, and the ISO stays mounted until `finally`. For an
`install.esd` the export exists only because the script chose to export; DISM
can apply an ESD directly (Setup does). Space consumed: the compressed WIM's
size (recorded at runtime as `image.wimBytes`; multi-GB on stock media) - see
M2 for the recommended change and the free-space formula.

### 3.6 Failure handling in the workflows

- `build.yml`: `continue-on-error: true` (line 115) means the job concludes
  success. `build-summary.json`/`.md` record
  `'NOT TESTED (audit failed or skipped)'` when `installed` is missing
  (lines 141, 162). That distinguishes success from failure, but not failure
  from skip, and gives no reason. `benchmark.json` is only uploaded when it
  exists (upload step is `if: always()` with `if-no-files-found: warn`).
- `benchmark.yml`: the audit step is **not** `continue-on-error`, so a failure
  fails the job (good), and the summarize step runs `if: always()` and prints
  "Benchmark produced no report." (lines 89-91). Its success path assumes
  `image`/`installed` are present (lines 83-86); with a partial report from H4
  it would print empty values or `0 GiB` instead of failing.
- Recommended: annotate the outcome (H1), keep the audit log/DISM log (H4, M9),
  and make the summary explicit: `Audit: success|failure|skipped`.

### 3.7 Security

- **No image content is executed.** The script loads hives with `reg.exe
  load`, reads values with `Get-ItemProperty`, runs DISM read-only queries,
  reads task XML as text and lists startup folders. Nothing from `$apply` is
  invoked, imported or sourced.
- **Path handling is good.** Every filesystem access uses `-LiteralPath`;
  `reg.exe` and `dism.exe` receive arguments as array elements (no command
  string interpolation); the only image-derived path component is the drive
  letter from the OS. `IsoPath`, `OutputPath` and `ScratchRoot` are
  caller-controlled by design.
- **Hive loading** attaches the image's registry to the live kernel for the
  duration. That trusts the image (the project's own build) and exercises the
  kernel hive parser; the audit only reads from it. Acceptable, worth stating.
- **Reparse points.** `Get-ChildItem -Recurse` over `$apply` (and the Tasks
  loop that reads every file) follows directory junctions on Windows
  PowerShell 5.1. A crafted image could therefore make the audit read host
  files (read-only; only counts and `<Enabled>false` matches are recorded, so
  nothing leaves the machine). Harden on 5.1 by filtering
  `-Attributes !ReparsePoint` or accept it given the trusted image source.
- **Writes** are confined to `ScratchPath` and `OutputPath` (plus the DISM log
  and hive transaction files in scratch).

## 4. Checked and found clean

- `$Matches` usage (line 112) - guarded and scope-correct.
- `$LASTEXITCODE` reads - all occur after a native command.
- `finally` ordering - hives, then ISO, then scratch is the right order.
- `.Property.Count` (line 208) - `.Property` is always `string[]`.
- WIM copy is excluded from the volume delta (baseline taken after the copy).
- Hard links are counted once by the volume-delta method.
- No execution of image content; `-LiteralPath` used throughout; no
  attacker-controlled command construction.
- `/English` is passed to every DISM call, so English parsing is deliberate.

## 5. What still needs a real 24H2/25H2 image

These could not be confirmed without a Windows ISO (and elevation):

1. `Get-Drivers` default format (M8) and the exact driver line label.
2. Whether DISM offline queries work while hives from the same image are loaded
   (believed yes; not verified).
3. Whether `/CheckIntegrity` is accepted when applying the recovery-compressed
   WIM produced by the ESD export (M1/M2).
4. Long-path enumeration behaviour of the runner (M4) and how much free space
   the runner volume really has (M2).
5. The exact `Start`-less service key list on Windows 11 (B1 is version
   independent, but the count is not).

## 6. Suggested fix order

1. **B1** - one-line guard; without it the audit cannot complete.
2. **H2, H3** - cheap, and remove wrong numbers once B1 is fixed.
3. **H4** - always write the report, before cleanup, keep the original error.
4. **H1** - surface the audit outcome in the workflow summary/annotation.
5. **M2** - drop the WIM copy and add the free-space check; then **M1**.
6. **M7, M8** - state-aware counts and an explicit driver format.
7. **M3, M9** - measurement bookkeeping/caveat and error text.
8. **M4, M5, M6** - robustness of enumeration, unload and mount handling.
9. Everything in LOW/NIT as part of the same patch.
