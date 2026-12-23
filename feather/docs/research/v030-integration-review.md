# v0.3.0 integration and security review

| Field | Value |
| --- | --- |
| Project | Feather11 (Windows 11 image builder, fork of Tiny11 Builder) |
| Branch reviewed | `feather11-v0.3.0-optimization` |
| HEAD reviewed | `94f182c` (`fix(v0.3): rename QEMU accel local to avoid parameter validation collision`) |
| Base | `feather11` (merge base `42f5b39`); `feather11-lowram-v0.2.0` used for the v0.2 split |
| Diff size | 53 files, 12,368 insertions, 11 deletions (`git diff feather11...HEAD --shortstat`) |
| Role | Integration and security engineer (subagent 10 of 10) |
| Method | Static review only: diff, source, recipes, workflows, docs, localization. **No build, test suite or VM was run**, per the review instructions. |
| Date | 2026-12-23 |

## 1. Verdict

**No BLOCKER was found.** The shipped image recipes are safe: all six are Regular/Custom, acknowledge nothing, select no Core or irreversible option, and touch no protected service or protected registry area.

The real problems are in the VM/QEMU evidence harness and in documentation drift:

- **2 HIGH** - the VM workflow destroys the VMs it was told to keep, and the QEMU workflow never uploads the screenshots it exists to collect.
- **5 MEDIUM** - a missing measurement artifact, a false hardware-bypass claim, a QEMU default that tests Microsoft's stock ISO instead of Feather11, dispatch-input command injection, and one research doc that misdescribes the Ultra profile.
- **9 LOW** and **5 NIT** - stale research-doc statements, one inaccurate README claim, one option description that diverges from its code, absent CI coverage for the bash harness, thin tests around the new policy values, and small documentation mismatches.

## 2. Findings

### HIGH

#### F1. `keep_vms=true` keeps the VMs but deletes their disks, config and evidence

Evidence:

- `.github/workflows/vm-test.yml:80` always passes `Force = $true` to the matrix.
- `.github/workflows/vm-test.yml:82` passes `KeepVms = $true` when the input is true.
- `.github/workflows/vm-test.yml:98-108`: the "Clean up" step skips `Remove-VM` when `keep_vms` is true, but **always** runs `Remove-Item -LiteralPath D:\feather-vm -Recurse -Force`.
- `feather/scripts/Invoke-FeatherVmMatrix.ps1:258` puts the VHDX at `<WorkRoot>\<N>GB\disk-<id>.vhdx`, i.e. under `D:\feather-vm\matrix`.
- `feather/scripts/Invoke-FeatherVmMatrix.ps1:262-270`: with `-Force` the script itself deletes `<WorkRoot>\<N>GB` (warning only, no refusal).
- `feather/docs/VM-MATRIX.md:206-210` documents the opposite contract: `-KeepVms` keeps VM and VHDX, and `-Force` must not be combined with kept VMs.

Impact: a run with `keep_vms=true` leaves a VM object whose VHDX, configuration folder, screenshots and JSON have been deleted at job end - the kept VM is dead. A second run can also delete the VHDX of a VM kept by an earlier run, because the workflow always passes `-Force`.

Fix: guard the workflow's `Remove-Item` with the same `keep_vms -ne 'true'` condition (and keep only non-VM evidence otherwise); do not pass `Force` when `KeepVms` is set; optionally make the script refuse `-Force` when a kept `Feather11-*` VM still references files under the config dir.

#### F2. The QEMU workflow uploads no screenshots

Evidence:

- `.github/workflows/qemu-test.yml:153-156` uploads `D:\feather-qemu\evidence\screenshots\*.png`.
- `feather/qemu/run-qemu-test.ps1:453-454` writes every PNG directly into the output directory (`Join-Path $script:OutputDirFull $png`).
- `feather/qemu/run-qemu-test.sh:380` does the same on Linux.
- No code creates a `screenshots` subdirectory (`screenshots` appears only in JSON field names and docs).

Impact: the PNGs - the primary evidence of the run - are silently excluded from the artifact. Because `qemu-run.json` and the logs do match the other patterns, `if-no-files-found: warn` will not warn. `qemu-run.json` will reference screenshots that are not in the artifact.

Fix: change the path to `D:\feather-qemu\evidence\*.png` (optionally also `*.ppm`), or make both scripts write into an `evidence\screenshots` subdirectory.

### MEDIUM

#### F3. The VM workflow never uploads the guest measurement report

Evidence:

- `.github/workflows/vm-test.yml:91-94` uploads `**\vm-matrix.json`, `**\screenshots\*.png` and `**\guest-report.json`.
- Nothing creates `guest-report.json` (the only occurrence in the repository is that workflow line).
- The measurement report is `measure-<id>.json` in the configuration folder (`feather/scripts/Invoke-FeatherVmMatrix.ps1:260`, copied back at `:535-539`, summarized at `:641-643`).

Impact: the only quantitative guest output (the `Measure-FeatherVM.ps1` JSON that `feather-memreport` consumes) is discarded, so a matrix run cannot be compared.

Fix: replace `**\guest-report.json` with `**\measure-*.json` (and consider uploading `**\vm\*.vmcx`-adjacent metadata only if needed).

#### F4. QEMU harness claims Feather11 images carry the hardware-check bypass

Evidence:

- `feather/qemu/README.md:91-93`: "Feather11/Tiny11 images carry the hardware check bypass".
- `feather/qemu/README.md:279`: "Use a Feather11/Tiny11 ISO with the bypass".
- `feather/qemu/run-qemu-test.ps1:136` and `feather/qemu/run-qemu-test.sh:243` repeat it in `hardwareCheckNote`.
- `feather/config/guard-policy.json:12` forbids `hardware-bypass`; no shipped recipe selects it; `README.md:60-61` and `feather/config/feather-options.md:47` say so.
- `src/Tiny11Builder.Core/BuildEngine.Tail.cs:197-198` applies the setup bypass only when `hardware-bypass` is selected.
- `feather/docs/RAM-BENCHMARKS.md:44-47` and `feather/docs/research/v030-benchmarks.md:291-292` explicitly say 2/3 GB runs need bypass test media because shipped recipes do not bypass.

Impact: an operator can attach a shipped-recipe Feather11 ISO expecting Setup to proceed, and the recorded note misstates the product's behavior. (Upstream Tiny11 built by `tiny11maker.ps1` does inject `LabConfig`, so "Tiny11" is half true; "Feather11" is not.)

Fix: reword to "Tiny11 images built by the upstream script carry a bypass; shipped Feather11 recipes do not. Use clearly labelled bypass test media or attach a vTPM." Also mention `swtpm`/vTPM (the README currently says swtpm is optional and unused).

#### F5. The QEMU workflow's default tests Microsoft's stock ISO, not Feather11, and cannot get past the hardware check

Evidence:

- `.github/workflows/qemu-test.yml:25-29`: `source` defaults to `microsoft`.
- `.github/workflows/qemu-test.yml:88-95`: with `source=microsoft` the CLI downloads Microsoft's current Windows 11 ISO.
- The harness attaches no TPM and no Secure Boot (`run-qemu-test.ps1:519-538`, `README.md:91`), so stock Windows 11 Setup stops at "This PC can't run Windows 11".
- `feather/qemu/README.md:63` says "An ISO is never downloaded: pass one you built yourself", which the workflow contradicts.
- The workflow is named "Feather11 QEMU Boot Test" although its levels never claim a boot (`run-qemu-test.ps1:587-634`).

Impact: the default workflow run is guaranteed to be a firmware/spinner screenshot exercise against an ISO that is not a Feather11 image. It spends up to 200 minutes of CI to produce no Feather11 evidence.

Fix: default `source` to `artifact` (a built Feather11 ISO) or require `SOURCE_ISO_URL`; state in the workflow description that a stock ISO stops at the hardware check; consider attaching a vTPM so the harness can actually install.

#### F6. `workflow_dispatch` string inputs are interpolated directly into PowerShell

Evidence:

- `.github/workflows/qemu-test.yml:121` `-RamMb ${{ inputs.ram_mb }}` and `:124` `-TimeoutMinutes ${{ inputs.timeout_minutes }}`.
- `.github/workflows/vm-test.yml:76` `Configurations = '${{ inputs.configurations }}'`.

Impact: a dispatcher can break out of the argument with `4096; <command>` or `'` and run arbitrary PowerShell on the runner. Dispatching requires write access, so this is not a privilege boundary on a hosted runner - but `vm-test.yml` runs on a **self-hosted** runner, where injected code can persist and reach host secrets. `keep_vms`/`mode` are choices/booleans and safe.

Fix: pass the values through `env:` and reference `$env:RAM_MB`, `$env:TIMEOUT_MINUTES`, `$env:CONFIGURATIONS`, then validate them in the script (the scripts already do numeric validation).

#### F7. `v030-components.md` misdescribes the shipped Ultra profile

Evidence:

- `feather/docs/research/v030-components.md:180`: "Ultra-Low-RAM Experimental ... 4-8 GB test machine ... The only profile allowed to try irreversible component trimming".
- `feather/docs/research/v030-components.md:214-295`: the Ultra column proposes removing `media`, `utilities`, `language-extras` and `legacy-capabilities`, and `:319-323` states Ultra "may delete language extras, media assets and legacy capabilities" and that Privacy-Hardened removes Xbox apps.
- Reality: `feather/recipes/feather11-ultra-lowram.json` is Low-RAM plus exactly one option, `feather-ultra-services` (three service start values). `feather11-privacy-hardened.json` is Balanced plus `feather-privacy-hardened` and does not select `xbox`.
- `README.md:30` targets 2-4 GB machines for Ultra; `v030-memory.md` frames 2/3/4 GB as the pressure range.

Impact: a reader would believe the shipped Ultra recipe performs irreversible component trimming and that it targets 4-8 GB, contradicting both the recipe and the guard policy. The document's own header says the code wins, but the specific claims are still wrong and alarmist.

Fix: label the matrix as an unshipped proposal, align the target range with `README.md`/`v030-memory.md`, and add a sentence stating what the shipped Ultra recipe actually adds.

### LOW

#### F8. `v030-gaming.md` contradicts the shipped `feather-gaming-tuned` option

Evidence:

- `feather/docs/research/v030-gaming.md:158-161`: "no option writes Game Mode settings ... Exact Game Mode registry names are `UNVERIFIED`".
- Same doc `:310`, `:330` ("Game Mode | untouched"), `:439` ("Game Mode / Game Bar keys | not written"), `:447-449` ("Never written by the Gaming Kit: any Game Bar/Game Mode policy") and `:465-466` ("Assert no Game Bar/Game Mode policy").
- `src/Tiny11Builder.Core/FeatherCatalog.cs:181-187` writes `HKCU\Software\Microsoft\GameBar\AutoGameModeEnabled=1`, `ShowStartupPanel=0`, `AllowGameDVR=0`, `AppCaptureEnabled=0`, `GameDVR_Enabled=0`.

Impact: the doc both forbids and requires the same writes depending on the section; the value name is called `UNVERIFIED` while the code depends on it. If the name is wrong, "Ensure Game Mode is on" silently does nothing.

Fix: update the doc to the shipped values, or drop/verify the Game Mode write. The recipe-level intent (keep Game Mode on) is fine, but the claim needs one source of truth.

#### F9. `v030-services.md` records pre-integration facts

Evidence:

- `feather/docs/research/v030-services.md:78`: "Privacy | no separate recipe" - `feather11-privacy-hardened.json` exists.
- `:103`: "all three shipped recipes" - there are six.
- `:144-147` and `:530-534`: the four tasks (`PcaPatchDbTask`, `StartupAppTask`, `AitAgent`, `Device Information\Device`) are listed as "proposed ... not permitted until accepted" while `FeatherCatalog.cs:68-75` ships them.
- `:76-77` maps "Balanced Gaming"/"Low-RAM Gaming" to the non-gaming recipes even though `feather11-gaming-balanced.json` and `feather11-gaming-low-ram.json` now exist.

Impact: the allowlist section reads like an enforced guard, but it is stale and the exact-tuple allowlist is not implemented anywhere (only protected lists are).

Fix: regenerate the "shipped today" blocks from the catalog, or add a prominent "superseded by HEAD" note.

#### F10. `v030-privacy.md` says the hardened profile is "not implemented"

Evidence: `feather/docs/research/v030-privacy.md:400` ("Proposed shape, not implemented") while `feather11-privacy-hardened.json` selects `feather-privacy-hardened` and every value in that row exists in `FeatherCatalog.cs:188-209`.

Impact: minor, but it is the document a user reads to understand the shipped privacy profile.

Fix: change the label to "implemented in v0.3.0" and keep the values as the audit record.

#### F11. `v030-servicing.md` stale counts and QEMU overclaim

Evidence:

- `feather/docs/research/v030-servicing.md:575`: "all three shipped recipes are Regular" - six exist.
- `:583-592`: settings table covers only Balanced/Low-RAM/Ultra.
- `:266`: "the v0.3.0 QEMU workflow can boot the media" - the QEMU scripts have never been executed (`feather/qemu/README.md:13-17`), and without bypass/vTPM a stock ISO does not reach Setup.

Fix: update the counts and say "the QEMU workflow is designed to boot the media; it has not been run yet".

#### F12. `README.md` says Feather options are `CustomOnly`; they are not

Evidence:

- `README.md:49-50`: "Feather options are marked `CustomOnly` and can never leak into the upstream ... presets."
- `src/Tiny11Builder.Core/CleanupCatalog.cs:75-76` constructs Feather options without `CustomOnly`; only `NativePayloadOptions.cs:17` sets it.

Impact: no functional leak - `CleanupCatalog.ForPreset` excludes Feather options via `Balanced/Minimal=false` and `IsFeatherOption` (`CleanupCatalog.cs:86-94`), which the tests confirm. But the README describes a mechanism that does not exist, and `CustomOnly` also drives the app's expert-acknowledgement flow (`MainWindow.xaml.cs:1126`, `MainWindow.CustomMedia.cs:11`), so the distinction matters.

Fix: either set `CustomOnly = true` on Feather options (then verify the UI/acknowledgement consequences) or correct the README to describe the actual exclusion.

#### F13. `feather-options.md` and `OPTIMIZATIONS.md` drift from the code

Evidence:

- `feather/config/feather-options.md:16`: `feather-shell-responsiveness` claims it removes "Store suggestions in Open-with / new-app alerts"; the code only writes `StartupDelayInMSec=0` and `MenuShowDelay=200` (`FeatherCatalog.cs:161-164`), and no other code implements the Store suggestion change.
- `feather-options.md:20`: `feather-lowram-tasks` is said to disable CEIP tasks; the CEIP tasks (`Consolidator`, `UsbCeip`) belong to `feather-tasks` (`FeatherCatalog.cs:54-57`), while lowram-tasks has only the two Feedback tasks and the disk-diagnostic task (`:62-67`).
- `feather-options.md:12` and `feather/docs/OPTIMIZATIONS.md:16` omit the two new `LimitDiagnosticLogCollection`/`LimitDumpCollection` writes (`FeatherCatalog.cs:138-139`).
- `OPTIMIZATIONS.md:89-90` promises each policy's restore action is in the privacy map, but `feather/docs/research/privacy-policy-map.md` only covers `feather-telemetry-off`, `feather-background-apps` and `feather-activity-history`; the v0.3 options (`ultra-services`, `gaming-tuned`, `privacy-hardened`, `deny-background-apps`, ...) are not there (the restore data lives in `v030-privacy.md` instead).

Fix: correct the two option rows, add the Limit* values, and either extend the privacy map or point OPTIMIZATIONS at `v030-privacy.md`/`v030-services.md`.

#### F14. `run-qemu-test.sh` is never syntax-checked in CI

Evidence: `.github/workflows/test.yml:31-44` runs cargo tests; `:46-71` parses only `*.ps1`/`*.psm1`. The bash harness is 1,007 lines and has never been executed (`feather/qemu/README.md:13-17`); its only verification was a local syntax check.

Impact: a syntax error in the bash harness ships unnoticed. The recent `$accel`/`-Accel` collision in the PowerShell script (`94f182c`) shows parser-only coverage catches little.

Fix: add `bash -n feather/qemu/run-qemu-test.sh` (and optionally shellcheck) to the Ubuntu job.

#### F15. Tests do not pin the new behavior

Evidence and gaps:

- `tests/Feather11.Tests/FeatherCatalogTests.cs:61-66` checks conflicts only *within* Feather policies. The `AllowTelemetry` overlap between `privacy` (1, `PolicyCatalog.cs:33`) and `feather-telemetry-off` (0, `FeatherCatalog.cs:131`) is not asserted; every shipped recipe selects both and relies on `OfflineRegistry.cs:34-41` applying Feather last. That order is correct today but untested.
- No test asserts the actual values of the new options (location/AppPrivacy/SettingSync/Edge/GameBar), so a typo in a value name would pass.
- `feather-options.md:51-52` says `reserved-storage` and `remove-extra-media` are allowed only in an explicitly named experimental recipe, but neither `guard-policy.json` nor `FeatherCatalogTests.cs:11-15, 98-114` enforces it.
- `FeatherCatalog.ProtectedServices` is enforced by tests and the PowerShell validator, not by the build engine. A user recipe with `ExpertAction(Service, "WinDefend", Disable)` would build (consistent with Core mode already disabling Defender at `OfflineRegistry.cs:45-63`, but worth stating explicitly).

Fix: add a small theory asserting the exact `(key, name, value)` set for the new options; assert the final `AllowTelemetry` value for each shipped recipe; add experimental-only options to a recipe-name-aware guard; document that protected lists are repository-validation contracts, not runtime enforcement.

#### F16. `feather-evidence`: documented exit code differs from the code, and nothing consumes the tool

Evidence:

- `feather/tools/feather-evidence/README.md:46` says exit 0 means "Valid (warnings allowed), or the summary was printed".
- `feather/tools/feather-evidence/src/main.rs:172-176` returns exit 1 from `summarize` when the schema is invalid, even though the summary was printed.
- The only reference to the tool outside its own folder is `cargo test` in `.github/workflows/test.yml:42-44`; no release or validation workflow uses it.

Impact: low, but a release gate that trusts the README would misread the exit code, and the tool currently cannot gate anything.

Fix: align the README with the code (or always return 0 from summarize), and wire `feather-evidence validate` into the release workflow when a manifest exists.

### NIT

- **N1.** `.gitattributes:1-14` has no `*.png binary`. `real.png` is currently intact (`git hash-object` matches the index), because Git detects the NUL bytes, but an explicit rule would protect the fixture from future attribute changes.
- **N2.** `.github/workflows/qemu-test.yml:142` interpolates `$report.accelerator` and `$report.guest.ramMb` from objects, so the step summary shows `@{requested=...; chosen=...}` rather than a value. Use `$report.accelerator.chosen` and `$report.guest.ramMb`.
- **N3.** `feather/tools/feather-memreport` and `feather-evidence` both round-trip only `schemaVersion` 1 and ignore unknown fields (documented). Fine today; bump deliberately when `Measure-FeatherVM.ps1` changes.
- **N4.** `feather/qemu/README.md:146-158` lists `qemu-img.log` for both platforms, but only the bash script writes it; the PowerShell script keeps the output in memory (`run-qemu-test.ps1:813-816`).
- **N5.** `feather/docs/research/v030-benchmarks.md:331` labels level 1's environment `github-hosted-qemu-tcg` although level 1 is explicitly a no-QEMU hosted-runner check, and `:338` marks level 8 `BLOCKED` while the results template `:359` shows `NOT TESTED`.

## 3. Verified correct

These were checked and are right at `94f182c`:

**Recipes (all six, including the v0.2 Low-RAM and Ultra)**

- All are `Flavor: Regular`, `Mode: Custom`, `CoreAcknowledged: false`, `ExpertAcknowledged: false`, `ExpertActions: []`.
- No recipe selects `remove-wow64`, `remove-desktop-netfx`, `remove-ime-files`, `remove-speech-files`, `remove-print-drivers`, `edge-files`, `onedrive-files`, `device-encryption`, `hardware-bypass`, `reserved-storage` or `remove-extra-media`.
- No recipe selects `media` or any native payload group; the `oem` option removes Dolby/Intel promotional apps only (no drivers).
- Every selected ID is unique and resolves to a `CleanupCatalog` entry (checked against the catalog IDs; `BuildRecipe.ValidateOptions` also rejects duplicates and unknown IDs, `Models.cs:115-130`).
- The v0.3 deltas are exactly as documented in the README: Ultra = Low-RAM + `feather-ultra-services`; Gaming Balanced = Balanced + `feather-gaming-tuned`; Privacy-Hardened = Balanced + `feather-privacy-hardened`; Gaming Low-RAM = Low-RAM + `feather-gaming-tuned` - `xbox`, `legacy`, `xps`, `workfolders`, `feather-deny-background-apps`.

**Services and registry**

- The only services any Feather option targets are `DiagTrack`, `RetailDemo`, `RemoteRegistry`, `WMPNetworkSvc`, `Fax`, `dmwappushservice`, `WSearch`, `SysMain`, `TrkWks`, `PcaSvc`, `DPS` - none is in `ProtectedServices` (`FeatherCatalog.cs:79-90`), and all writes are `Start=4` only (no delete/rename/stop).
- No policy key contains any `ProtectedRegistryFragments` entry (`FeatherCatalog.cs:93-107`; scripted check over all 95 catalog writes).
- Cross-catalog duplicates are only: `AllowTelemetry` (privacy 1 vs telemetry-off 0 - deterministic, Feather applied last, `OfflineRegistry.cs:34-41`), Edge `StartupBoostEnabled`/`BackgroundModeEnabled` (both 0), and the three Game DVR values (both 0, and `xbox`/`feather-gaming-tuned` are never co-selected in a shipped recipe).
- Phantom service writes are guarded: `OfflineRegistry.Set` probes the service key and logs a skip instead of creating it (`OfflineRegistry.cs:80-99`).
- Task targets are an allowlist with no protected task folders, and missing task files are logged, never invented (`FeatherCatalog.cs:219-289`; `FeatherCatalogTests.cs:89-95`).

**Localization**

- `en.json` and `zh-Hans.json` each have 713 strings and identical key sets.
- Every one of the 58 option IDs has `Option.<id>.Title` and `.Description` in both files; the three v0.3 additions are present and the zh text is a real translation. No `TODO`/`TBD`/placeholder values. The only untranslated titles are `Teams` and `Clipchamp` (brand names).

**Rust tools**

- Neither crate is referenced by any image build path, script or csproj - only by their own docs/tests and `cargo test` in `test.yml`. Dependencies are only `serde`/`serde_json`; no `unsafe`; no build scripts.
- `feather-evidence` rejects absolute/drive-qualified paths, `..`, ADS (`:`), NUL, reserved device names, trailing dots/spaces, and symlink escapes via canonical root checks (`lib.rs:994-1045`, `377-417`); a `PASS` level needs at least one existing non-empty evidence file (`lib.rs:646-655`).
- `feather-memreport` rejects unsupported schema versions and reports missing/`null` metrics as `NOT TESTED` with a reason, never `0` (`lib.rs:412-438`, `639-665`).

**Harness and workflows**

- QEMU deletion is confined to the output directory (`run-qemu-test.ps1:570-583`, `run-qemu-test.sh:683-690`).
- Hyper-V cleanup is scoped by the `Feather11-` name prefix and `disk-*.vhdx` inside the config dir (`Invoke-FeatherVmMatrix.ps1:107-110`, `576-607`).
- The QEMU harness never claims a boot or desktop from a screendump (`run-qemu-test.ps1:587-634`), and always writes `qemu-run.json` when it reaches the finally block.
- The `$accel`/`-Accel` parameter collision is fixed at HEAD (`94f182c`), and no remaining local assignment shadows a declared parameter in the reviewed scripts.
- Workflow permissions are minimal and correct: `contents: read` for build/test, `contents+actions: read` for qemu-test/vm-test, `actions: write` for the artifact-pruning cleanup. `run_id` and `artifact_name` are validated before `gh run download`, and cleanup inputs are validated as integers and passed via `env`, not interpolated.

**Documentation honesty**

- All `v030-*.md` documents state that no RAM, boot, FPS or screenshot result exists; every result cell is `NOT TESTED`/`BLOCKED`, and no MB/FPS number is invented.
- The measured numbers quoted in `v030-servicing.md` (ISO bytes, install-image bytes, applied footprint) match `ACCEPTANCE.md` and `LOW-RAM-REPORT.md`.
- `RAM-BENCHMARKS.md`, `LOW-RAM-REPORT.md` and `ACCEPTANCE.md` keep RAM/boot/screenshots at `NOT TESTED`/`NOT COLLECTED`, and the QEMU/Hyper-V docs say the scripts were never executed.

## 4. Review limits

- No build, `dotnet test`, `cargo test`, PowerShell validation or VM was run; compile-level and runtime behavior is inferred from source.
- GitHub Actions semantics were reviewed statically; the workflows were not executed.
- The v0.3 branch moved during the review (`7f475d4` -> `94f182c`); every line reference above is relative to `94f182c`.
