# QA and safety review - Feather11

| Field | Value |
| --- | --- |
| Project | Feather11 (Windows 11 optimization fork of Tiny11 Builder) |
| Branch | `feather11` |
| Revision reviewed | `15301f5` (`refine: separate risky background denial, align guard policy, add report comparison`) |
| Compared against | `origin/winui-preview` |
| Size | 48 files, about 6.2k added lines |
| Reviewers (roles) | Regression Engineer (33), Security Testing Engineer (34), Compatibility Engineer (4), Lead Architect |
| Date | 2026-12-18 |
| Method | Static review of `git diff origin/winui-preview...HEAD`, every changed C#/PowerShell/Rust/workflow/config/recipe/doc file. No build, no test run, no network, no VM. |
| Verdict | No BLOCKER and no HIGH finding at this revision. 8 MEDIUM, 9 LOW and 3 NIT findings. |

The branch moved while this review was running (`b20815b` -> `aa41fed` -> `15301f5`). All
findings and line numbers below were re-verified against `15301f5`. Three issues that
existed at `b20815b` - `XboxGipSvc` disabled by the `xbox` option, `MapsBroker` disabled by
`feather-legacy-services`, and `LetAppsRunInBackground=2` in the Balanced recipe - are no
longer present at `15301f5` and are not reported as defects.

Severity used here: **BLOCKER** build/boot/security broken; **HIGH** serious risk or
user-facing breakage in a common scenario, or a false safety claim; **MEDIUM** real defect
or misleading artifact with limited blast radius, or a missing guard/test where a
regression would be silent; **LOW** robustness, test-gap or documentation drift; **NIT**
polish.

## Findings summary

| ID | Severity | Area | Finding |
| --- | --- | --- | --- |
| FE-01 | MEDIUM | Task XML | Task rewrite is destructive on failure and only detects BOM encodings |
| FE-02 | MEDIUM | Localization | zh-Hans Feather strings are literally `"????????"` |
| FE-03 | MEDIUM | CI security | `benchmark.yml` interpolates free-text inputs into a `run:` script |
| FE-04 | MEDIUM | CI safety | `cleanup.yml` can delete every artifact when `keep` is not numeric |
| FE-05 | MEDIUM | Reporting | Offline audit records DISM counts as 0 when DISM fails |
| FE-06 | MEDIUM | WinUI UX | Feather policy options trigger the "direct file removal" consent |
| FE-07 | MEDIUM | Secrets | Signed `SOURCE_ISO_URL` is echoed to the Actions log |
| FE-08 | MEDIUM | Compatibility | `dmwappushservice` disabled in Balanced; MDM/Intune risk is documented but unguarded |
| FE-09 | LOW | Reporting | `scheduledTasks.disabled` is not attributable to Feather |
| FE-10 | LOW | CLI | Valueless options are silently ignored |
| FE-11 | LOW | CLI | Source ISO is downloaded before required paths are validated; no Ctrl+C cancellation |
| FE-12 | LOW | CLI | `--filename` is used unconfined in `Path.Combine` |
| FE-13 | LOW | Tests | The new CLI has no automated tests |
| FE-14 | LOW | Guard | `ProtectedServices` has a phantom entry and missing core services |
| FE-15 | LOW | Build | `Feather11.Cli` and `Feather11.Tests` are missing from the solution |
| FE-16 | LOW | Tests | Protected-service sweep excludes `PolicyCatalog` service writes |
| FE-17 | LOW | Tests | Test gaps: Defender not asserted, task option IDs unchecked, only UTF-16 BOM covered |
| FE-18 | LOW | Docs | Several documents contradict the code (details below) |
| FE-19 | LOW | Scripts | `Compare-FeatherReports.ps1` throws under StrictMode for a report without `policies` |
| FE-20 | LOW | CI | `test.yml` and `upstream-ci.yml` duplicate the same push/PR pipelines |
| FE-21 | NIT | WinUI | No Feather category in the option filter; Feather options count as "removals" |
| FE-22 | NIT | Docs | Privacy map key-count sentence is inaccurate |
| FE-23 | NIT | Docs | `feather-options.md` still lists the maps broker under `feather-legacy-services` |

---

## MEDIUM findings

### FE-01 - Task XML rewrite is destructive on failure and only detects BOM encodings

**Evidence:** `src/Tiny11Builder.Core/FeatherCatalog.cs:184-186` (catch that logs
"Feather task left unchanged"), `:191-221` (`DisableTask`, `TaskEncoding`). Specifically
`:212-213` (`XmlWriter.Create(path, settings)` then `document.Save(writer)`) and
`:217-220` (`TaskEncoding` checks only `FF FE` / `FE FF`).

**Why it matters:** `XmlWriter.Create(path, ...)` truncates the existing task file before
`document.Save(writer)` writes anything. If the save throws (disk full is realistic during
image builds, or any I/O error), the catch at `:184` logs that the task was *left
unchanged* while the file is actually truncated - the build then succeeds with a corrupted
task XML and a log that says the opposite. Separately, `TaskEncoding` only inspects the
BOM: a BOM-less UTF-16LE task (which `XDocument.Load` accepts via XML byte-pattern
detection) is rewritten as UTF-8 with a BOM, and a BOM-less UTF-8 file silently gains a
BOM. Windows' own tasks are UTF-16LE with a BOM, so the encoding risk is mostly for
third-party tasks, but the destructive-write risk applies to every task.

**Fix:** serialize into a `MemoryStream` with an `XmlWriter`, re-load and assert
`Settings/Enabled == false`, then replace the file atomically (`File.WriteAllBytes` to a
temp file in the same directory + `File.Replace`, or at least write all bytes at once).
Detect encoding from the BOM or the first bytes (`3C 00` = UTF-16LE, `00 3C` = UTF-16BE)
and preserve the original encoding; never log "unchanged" after opening the file for
write.

### FE-02 - zh-Hans Feather strings are literally "????????"

**Evidence:** `src/Tiny11Builder.App/Languages/zh-Hans.json:687-704` at `15301f5`; for
example `:687` `"Option.feather-telemetry-off.Title": "????????"`. The surrounding
Chinese strings in the same file are intact. The only test is
`tests/Tiny11Builder.Core.Tests/UiRefinementTests.cs:244-248`, which asserts that the
keys exist, not that the values are meaningful.

**Why it matters:** a Chinese-language user sees question marks for every Feather option,
and CI stays green because key presence is all that is checked. This is shipped,
user-facing text.

**Fix:** translate the 18 values (or fall back to the English text deliberately), and add
a test that rejects a value consisting only of `?`/whitespace (or that compares each
localized value against a placeholder pattern).

### FE-03 - `benchmark.yml` interpolates free-text inputs into a `run:` script

**Evidence:** `.github/workflows/benchmark.yml:55`:

```yaml
run: gh run download ${{ inputs.run_id }} --name ${{ inputs.artifact_name }} --dir D:\feather\iso
```

Both inputs are plain `string` inputs (`workflow_call` and `workflow_dispatch`).

**Why it matters:** this is the classic GitHub Actions script-injection pattern. A value
such as `artifact_name=x; Remove-Item -Recurse D:\feather` is executed by the shell. Today
only users with write access can dispatch the workflow, so the practical exposure is
limited, but `workflow_call` exists and any future caller that forwards untrusted data
(e.g. a PR-controlled artifact name) turns this into a real code-execution path on a
runner with a token.

**Fix:** pass the inputs through `env:` (`RUN_ID`, `ARTIFACT_NAME`) and use
`"$env:RUN_ID"`/`"$env:ARTIFACT_NAME"`; validate `run_id` with `^[0-9]+$` and the artifact
name with an allowlist pattern before use.

### FE-04 - `cleanup.yml` can delete every artifact when `keep` is not numeric

**Evidence:** `.github/workflows/cleanup.yml:25` (`KEEP: ${{ inputs.keep || '3' }}`),
`:32` (`[ "$total" -le "$KEEP" ]`), `:33` (`tail -n +$((KEEP + 1))`).

**Why it matters:** `keep` is a free-text dispatch input. With `keep=abc`,
`[ "$total" -le "$KEEP" ]` prints "integer expression expected" (non-fatal inside `if`)
and `$((KEEP + 1))` evaluates the undefined name `abc` as 0, yielding `tail -n +1`, which
deletes **all** artifacts in the repository - including build reports that release runs
and benchmarks reference. A negative number has the same effect. The workflow also
prunes artifacts from every workflow, not only Feather11's, so the blast radius is the
whole repository.

**Fix:** validate first: `[[ "$KEEP" =~ ^[0-9]+$ ]] && [ "$KEEP" -ge 0 ] || { echo "invalid keep"; exit 1; }`;
prefer deleting by artifact-name prefix and never below a hard floor.

### FE-05 - Offline audit records DISM counts as 0 when DISM fails

**Evidence:** `feather/scripts/Invoke-FeatherAudit.ps1:187-191`:

```powershell
$packages = & dism.exe /English "/Image:$apply" /Get-Packages
$apps = & dism.exe /English "/Image:$apply" /Get-ProvisionedAppxPackages
...
```

No `$LASTEXITCODE` check, unlike `Invoke-Checked` used for apply at `:126`.

**Why it matters:** a failing DISM query yields empty output, the regex counts become 0,
and `benchmark.json` plus the build summary report "packages: 0, drivers: 0" as if
measured. `BENCHMARKING.md:22` promises the report "never contains invented values". A
changed DISM output format has the same effect.

**Fix:** check `$LASTEXITCODE` after each call and either throw or record
`{ count = $null, error = ... }`; surface the DISM output on failure.

### FE-06 - Feather policy options trigger the "direct file removal" consent in the WinUI app

**Evidence:** `src/Tiny11Builder.App/MainWindow.CustomMedia.cs:11`
(`RequiresExpertAcknowledgement => ... option.Option.CustomOnly`),
`MainWindow.xaml.cs:1126-1128` (`directGroups` drives `NativePayloadWarning` and
`NativePayloadConsent`), `MainWindow.xaml:280-285` (warning titled "Direct file
removals", consent text "I accept the risks of these direct file removals"),
`MainWindow.xaml.cs:240,302` (navigation blocked until accepted),
`src/Tiny11Builder.Core/CleanupCatalog.cs:75-76` (every Feather option is
`CustomOnly = true`).

**Why it matters:** selecting a Feather registry-policy option (or loading a shipped Feather
recipe, whose `ExpertAcknowledged` is `false`) opens a warning about removing 32-bit
support, .NET, input methods, speech or drivers and requires accepting "direct file
removals". The exported recipe then carries `ExpertAcknowledged = true`
(`MainWindow.xaml.cs:402`) although no expert action exists. This is false-risk messaging and
blocks the normal UI flow for the project's own recipes.

**Fix:** do not overload `CustomOnly` for consent. Add a separate flag (e.g.
`DirectPayload`) set only by `NativePayloadOptions`, and use it in
`RequiresExpertAcknowledgement` and `directGroups`; Feather options can keep
`CustomOnly` for preset isolation.

### FE-07 - Signed `SOURCE_ISO_URL` is echoed to the Actions log

**Evidence:** `src/Feather11.Cli/FeatherCli.cs:57-59` prints the download descriptor
including `Url = media.Url.AbsoluteUri`; `.github/workflows/build.yml:23-28` exposes
`SOURCE_ISO_URL` as workflow-level `env`, and `:62-64` passes it on the command line.

**Why it matters:** the secret is a signed Microsoft download URL - a credential while it
is valid. GitHub masks exact secret strings in logs, but the URL is printed through
`System.Text.Json`, whose default encoder escapes characters (`&` becomes `\u0026`), so the
masked secret text often will not match the logged text; public-repository logs are
public. Workflow-wide `env` also exposes the secret to every step of the job rather than
only the download step.

**Fix:** never print the URL (print scheme, host and file name only); scope the secret to
the single step that needs it; keep passing it via `env:` rather than argv.

### FE-08 - `dmwappushservice` is disabled in the Balanced profile without an MDM guard

**Evidence:** `src/Tiny11Builder.Core/FeatherCatalog.cs:124`
(`Service("dmwappushservice", 4)` under `feather-telemetry-off`),
`feather/docs/research/privacy-policy-map.md:45` ("MDM/Intune enrollment and device sync
can fail"), `feather/docs/research/service-task-risk-matrix.md:70` ("keep if
MDM-enrolled") and `:196` (open question: add an MDM-enrollment check).

**Why it matters:** the project's own research says the service is required on managed
devices, and the Balanced recipe - the recommended default - disables it unconditionally.
A work/school machine built with Feather11 can fail Intune enrollment. No recipe, test or
runtime check distinguishes managed from unmanaged devices.

**Fix:** either keep the service enabled in Balanced and disable it only in a profile
that documents the MDM loss, or detect enrollment (`Provisioning\OMADM\Accounts`,
`Enrollments\...` in the offline hives) before writing `Start=4`, logging the skip.

---

## LOW findings

### FE-09 - `scheduledTasks.disabled` in the audit is not attributable to Feather

**Evidence:** `feather/scripts/Invoke-FeatherAudit.ps1:218-224` counts every task file that
matches `<Enabled>\s*false\s*</Enabled>`, and `build.yml` prints it as "Disabled scheduled
tasks: X / Y".

**Why it matters:** Windows ships tasks that are already disabled, and trigger elements
contain their own `<Enabled>` element, so a task with one disabled trigger is counted as a
disabled task. The number does not measure what Feather's task edits did.

**Fix:** count only the task paths in `FeatherCatalog.TaskTargets` and only the
`Settings/Enabled` element; report pre-existing disabled tasks separately, or run the same
count on a baseline image.

### FE-10 - Valueless options are silently ignored

**Evidence:** `src/Feather11.Cli/CommandLine.cs:22-24` stores `null` when the next token
starts with `--`; `:37-44` `GetInt` returns `null` for a missing value, so
`--index --turbo` silently builds index 1.

**Why it matters:** a typo (`--index` without a number) is accepted instead of rejected, and
`--key=value` is not supported at all. The CLI is the pipeline entry point, so silent
misconfiguration is a real failure mode.

**Fix:** mark which options take values and throw `UsageException` when the value is
missing; optionally accept `--key=value`.

### FE-11 - Source ISO is downloaded before required paths are validated; no Ctrl+C cancellation

**Evidence:** `src/Feather11.Cli/FeatherCli.cs:86-95` downloads the source (potentially
multi-GB) for `--auto-source` before checking `WorkspacePath`/`OutputPath` at `:94-95`;
`src/Feather11.Cli/Program.cs:3` passes `CancellationToken.None`, so the
`OperationCanceledException` handler at `FeatherCli.cs:37-41` is dead code.

**Why it matters:** a missing `--workspace` costs a full ISO download first; Ctrl+C kills
the process instead of cancelling the build cleanly (the engine supports safe-boundary
cancellation). `--auto-source` also defaults to the system temp directory, usually `C:`,
while the docs tell users to use a large NTFS scratch drive.

**Fix:** validate required paths before any download; create a `CancellationTokenSource`
wired to `Console.CancelKeyPress` and pass its token; default the auto-source directory to
the workspace drive.

### FE-12 - `--filename` is used unconfined in `Path.Combine`

**Evidence:** `src/Feather11.Cli/FeatherCli.cs:52-55` (filename from the option or the URL)
and `:176` (`Path.Combine(directory, media.FileName)`).

**Why it matters:** `--filename ..\..\x.iso` writes outside `--directory`; a Microsoft-host
URL whose path contains `..%2F` is unescaped into a traversal name. It is a local CLI, so
the impact is self-inflicted, but the confinement is cheap.

**Fix:** reject names containing directory separators or `..` and resolve the final path
under the requested directory before downloading.

### FE-13 - The new CLI has no automated tests

**Evidence:** `src/Feather11.Cli/CommandLine.cs`, `FeatherCli.cs` (about 300 lines);
`tests/Feather11.Tests` contains only `FeatherCatalogTests.cs`.

**Why it matters:** argument parsing, exit codes (0/1/2/130), path handling and error paths
of the component the build workflow depends on are untested, while the rest of the repo is
heavily tested. Regressions here are silent until a workflow run fails.

**Fix:** unit-test `CommandOptions.Parse`/`GetInt`, and cover `RunAsync` with a fake engine;
at minimum assert the usage-error exit code and unknown-command behavior.

### FE-14 - `ProtectedServices` has a phantom entry and missing core services

**Evidence:** `src/Tiny11Builder.Core/FeatherCatalog.cs:65-75` contains
`"SystemRestore"` (a scheduled-task folder/WMI name, not a service), and omits core
services such as `CryptSvc`, `Schedule`, `LSM`, `SamSs`, `StateRepository`, `AppXSvc`,
`ClipSVC`.

**Why it matters:** the guard is only as good as this list. A future Feather policy that
disabled Task Scheduler or the cryptographic service would pass every test.

**Fix:** remove the phantom name, add the omitted core services, and state in the doc
comment that the list is a minimum, not an exhaustive definition of "protected".

### FE-15 - `Feather11.Cli` and `Feather11.Tests` are missing from the solution

**Evidence:** `Tiny11Builder.sln` has no Feather project (search for "Feather" returns
nothing); the workflows build the csproj files directly.

**Why it matters:** `dotnet build`/`dotnet test` on the solution - the natural developer
command and the upstream CI pattern - silently skips the new code.

**Fix:** add both projects to the solution (and keep the workflow csproj invocations if
desired).

### FE-16 - Protected-service sweep excludes `PolicyCatalog` service writes

**Evidence:** `tests/Feather11.Tests/FeatherCatalogTests.cs:40-50` iterates
`AllPolicies()`, defined as `FeatherCatalog.Options.SelectMany(...)` only. The service
writes added to `PolicyCatalog.cs` (`maps`, `xbox`) are not covered.

**Why it matters:** a protected service added to an upstream policy case would not be
caught by the test whose name says Feather policies never target protected services. The
`xbox` case is exactly where such a mistake already happened once (`XboxGipSvc`).

**Fix:** sweep `CleanupCatalog.Options.SelectMany(o => PolicyCatalog.ForOption(o.Id)
.Concat(FeatherCatalog.PoliciesForOption(o.Id)))`, or add a separate assertion for every
`PolicyCatalog` case.

### FE-17 - Test gaps and over-claiming test names

**Evidence:** `tests/Feather11.Tests/FeatherCatalogTests.cs:106-113`
(`Low_ram_recipe_stays_serviceable_and_keeps_defender` never asserts anything about
Defender); no test asserts that every `TaskTargets.OptionId` exists in
`FeatherCatalog.Options`; `:116-140` covers only UTF-16LE with BOM (no UTF-8, no BOM-less
UTF-16, no missing task, no already-disabled task).

**Why it matters:** the names and the task-editing claim are stronger than the assertions.
A typo in a `TaskTargets.OptionId` would silently never apply a task, and an encoding
regression would only be caught for one of four cases.

**Fix:** assert the Defender-relevant recipe invariants explicitly, add
`Assert.All(TaskTargets, t => Assert.Contains(t.OptionId, FeatherCatalog.Options.Select(o => o.Id)))`,
and extend the task test to UTF-8 and BOM-less UTF-16 inputs.

### FE-18 - Documentation drift across the Feather documents

Several documents state things the code no longer does. Individually small, together they
mislead a reader who trusts the docs:

| Document | Claim | Reality at `15301f5` |
| --- | --- | --- |
| `feather/config/feather-options.md:4` | The contract is shared with "the Rust guard" | There is no Rust guard; the only Rust code is the WIM reader |
| `feather/config/feather-options.md:36` | Recipes are rejected by `feather-guard validate-recipe` | No such tool exists; enforcement is the C# tests and `Feather11.Validation.psm1` |
| `feather/config/feather-options.md:18` | `feather-legacy-services` disables the maps broker | It no longer does (the `maps` option does) |
| `feather/docs/OPTIMIZATIONS.md:17` | `feather-background-apps` sets `LetAppsRunInBackground=2`/`GlobalUserDisabled=1` | Those moved to `feather-deny-background-apps`, which the table doesn't list |
| `feather/docs/OPTIMIZATIONS.md:21` | `feather-legacy-services` disables the maps broker | Not any more |
| `feather/docs/OPTIMIZATIONS.md:61` | The .NET 3.5 setup payload is omitted | Balanced now keeps it (`OmitNetFx3SetupPayload: false`) |
| `feather/docs/research/service-task-risk-matrix.md:19` | Services are only disabled through the upstream `Service`+`Disable` expert action | `FeatherCatalog` writes `Start` values directly |
| `feather/docs/research/service-task-risk-matrix.md:156` | Enforced by `feather-guard validate-recipe` | No such tool |
| `service-task-risk-matrix.md:121,126-127` | Lists `PcaPatchDbTask`, `DmClient`, `DmClientOnScenarioDownload` under `feather-tasks` | `TaskTargets` disables neither `PcaPatchDbTask` nor `StartupAppTask`/`AitAgent`/`Device Information\Device`, and puts `DmClient*` under `feather-lowram-tasks` |
| `feather/docs/research/recipe-compatibility-review.md:3-9` | Its own note says the tables below are not updated; the tables still list `XboxGipSvc`, `MapsBroker` in `feather-legacy-services`, `LetAppsRunInBackground` under `feather-background-apps`, `media` in Low-RAM, and `OmitNetFx3SetupPayload: true` for both recipes | All superseded by the code |

**Fix:** either regenerate these documents from the code (the task matrix can be generated
from `TaskTargets`/`ProtectedServices`) or mark the stale sections as superseded. The
`recipe-compatibility-review.md` pattern - an admission at the top and wrong tables below -
is the worst of both.

### FE-19 - `Compare-FeatherReports.ps1` throws under StrictMode for a report without `policies`

**Evidence:** `feather/scripts/Compare-FeatherReports.ps1:78-80` accesses
`$baselineReport.policies` / `$candidateReport.policies` directly while the script sets
`Set-StrictMode -Version Latest`.

**Why it matters:** the script documents that missing fields are reported as `n/a`, but a
report object without a `policies` property (older or hand-trimmed JSON) throws
`PropertyNotFoundException` instead. `Get-PathValue` already handles this correctly for
the metric rows.

**Fix:** use `Get-PathValue $report 'policies'` or check
`$report.PSObject.Properties['policies']` before accessing it.

### FE-20 - `test.yml` and `upstream-ci.yml` duplicate the same push/PR pipelines

**Evidence:** `.github/workflows/test.yml:3-5` and `.github/workflows/upstream-ci.yml:3-5`
both trigger on `push` and `pull_request`; both run the upstream .NET test suite, and
`upstream-ci.yml` also packages x64/arm64 archives.

**Why it matters:** every push/PR runs the upstream suite twice and burns Windows-runner
minutes; the two copies can also diverge.

**Fix:** keep `upstream-ci.yml` for the preserved upstream pipeline and trigger it only on
`workflow_dispatch`/schedule, or fold its unique packaging job into `test.yml`.

---

## NIT findings

### FE-21 - No Feather category in the option filter; Feather options count as "removals"

**Evidence:** `src/Tiny11Builder.App/MainWindow.xaml:288-291` lists only the upstream
categories; `MainWindow.xaml.cs:1124` counts every selected option in
`Removals.SelectionCount`.

**Fix:** add a `Feather11` filter item and exclude Feather policy options from the
"removals" count if a removal count is meant.

### FE-22 - Privacy map key-count sentence is inaccurate

**Evidence:** `feather/docs/research/privacy-policy-map.md:77` says "All four values live
under the same OS Policies key"; `feather-activity-history` writes four machine policy
values plus two default-user values (`FeatherCatalog.cs:139-145`).

**Fix:** correct the sentence.

### FE-23 - `feather-options.md` still lists the maps broker under `feather-legacy-services`

Same root cause as FE-18; called out because it is the contract document. The line should
name the `maps` option only.

---

## What I verified as correct

- **Policy ordering.** Upstream options are applied first and Feather options last
  (`OfflineRegistry.cs:34-41`), and the Feather IDs are excluded from the upstream loop;
  the final value is deterministic regardless of recipe order.
- **No phantom services.** `Set` probes a `\Services\` key before writing, skips a missing
  key with a log, and treats an ACL-protected key as existing (`OfflineRegistry.cs:80-95`
  at `15301f5`). `maps` and `xbox` service writes go through it.
- **Protected sets in sync.** `guard-policy.json` now matches both
  `FeatherCatalog.ProtectedServices` and `ProtectedRegistryFragments`, and
  `FeatherCatalogTests.Guard_policy_json_matches_the_csharp_protected_sets` asserts both.
- **Shipped recipes.** Both recipes are `Regular`/`Custom`, have no expert actions, no
  forbidden removal IDs, and pass the documented `BuildRecipe.ValidateOptions` invariants
  (checked by reading the recipes and the tests). Balanced keeps update/security/recovery
  options and does not select the low-RAM service or background-deny options.
- **Feather options cannot leak into presets.** They are `CustomOnly`, `ForPreset` filters
  `CustomOnly` (`CleanupCatalog.cs:86`), and a test asserts it for Balanced/Minimal/Original.
- **Task XML structure.** The edit uses `XDocument` with `PreserveWhitespace`, so the task
  namespace and formatting are kept; the UTF-16LE-with-BOM round trip is tested and
  preserves `FF FE`.
- **WIM reader.** The 0x48 XML resource offset, 56-bit size extraction, offset+size bounds
  checks, odd-length UTF-16 rejection, lossy decode guard (`<WIM` required) and manual JSON
  escaping are correct; the Rust tests cover bad magic, missing XML, truncation, odd length
  and entities.
- **PowerShell validation.** The self-test harness covers positive and negative cases for
  recipes (Core flavor, forbidden/duplicate/unknown option, protected service, disallowed
  expert mode), unattend XML (malformed, namespace, missing pass, product key), policy
  entries (protected area, conflicting duplicate) and workflow heuristics.
- **Workflow hygiene.** Besides `benchmark.yml:55`, no workflow interpolates an expression
  into `run:`; `release.yml` passes validated values through `env:`, `build.yml` uses
  `env:` for the recipe name and source secret, and permissions are scoped
  (`contents: read` for build/test, `contents: write` + `actions: read` for release,
  `actions: write` for cleanup).
- **Tool pinning.** The oscdimg SHA-256 in `feather/docs/TROUBLESHOOTING.md:34` matches
  `OscdimgAcquirer.ApprovedSha256`.
- **Audit hygiene.** The volume delta is measured around the DISM apply (the WIM copy is
  excluded), and the enumerations that could return a single object are wrapped in `@()`.
- **No licensing bypass.** No activation, licensing or hardware-bypass change is in the
  shipped recipes; `device-encryption` and `hardware-bypass` are rejected by the guard and
  tests.

## Deliberate tradeoffs, not counted as defects

These are documented, opt-in profile choices rather than defects, but they remain
unverified in a VM (this review could not boot anything):

- `WSearch` and `SysMain` disabled in Low-RAM (`FeatherCatalog.cs:155-158`). The project's
  own compatibility review ranks Low-RAM search `SHELL:high` and recommends VM testing.
- `feather-deny-background-apps` in Low-RAM only, with Microsoft's documented app/Search
  caveat in the option text.
- Telemetry service disables (`DiagTrack`, and `dmwappushservice` covered in FE-08) and
  scheduled-task disabling. All are reversible per the docs.

## What this review did not test

- No build, no `dotnet test`, no `cargo test`, no PowerShell execution, no VM boot, no
  network access - per the task constraints. The xUnit `Assert.Single(collection,
  predicate)` overload, the C# 12 collection-expression spread in `CleanupCatalog`, and
  the DISM behavior on the hosted runner were checked by reading, not by compiling.
- Runtime behavior of the produced image (OOBE, shell, audio, controllers, search,
  Windows Update) cannot be established statically; `VM-TESTING.md` remains the only way
  to produce those numbers.
