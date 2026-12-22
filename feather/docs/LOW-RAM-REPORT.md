# Feather11 Low-RAM report (v0.2.0)

Branch `feather11-lowram-v0.2.0`, forked from the preserved `feather11`
branch and the `v0.1.0` release. This report covers what was changed, what was
rejected, what was measured, and what is still unproven.

> **No RAM measurement exists yet.** Nothing in this document is a RAM result.
> The 2/3/4 GB targets are unverified until the VM matrix in `VM-MATRIX.md` is
> run on a Hyper-V host with enough disk.

## What changed in v0.2.0

| Change | Where | Purpose |
| --- | --- | --- |
| `feather11-ultra-lowram` recipe | `feather/recipes/` | Low-RAM set plus residual optional services |
| `feather-ultra-services` | `src/Tiny11Builder.Core/FeatherCatalog.cs` | Disable `TrkWks`, `PcaSvc`, `DPS` only |
| Hyper-V VM matrix harness | `feather/scripts/Invoke-FeatherVmMatrix.ps1`, `Get-FeatherVmScreenshot.ps1` | Create 2/3/4/8 GB VMs, capture console screenshots |
| VM matrix workflow | `.github/workflows/vm-test.yml` | Runs the harness on a self-hosted Hyper-V runner |
| Rust memory report comparator | `feather/tools/feather-memreport` | Validate and compare real guest reports |
| RAM benchmark record | `feather/docs/RAM-BENCHMARKS.md` | Every RAM cell is NOT TESTED until measured |
| Memory analysis | `feather/docs/research/low-ram-memory-analysis.md` | What actually consumes memory and what can be reduced safely |
| Ultra service review | `feather/docs/research/ultra-services-review.md` | Why only three services were added |

The v0.1.0 implementation (recipes, CLI, Rust WIM reader, PowerShell tooling,
workflows, release) is preserved. No repository was recreated and no test was
deleted.

## How to build the Ultra Low-RAM recipe

GitHub Actions: run **Feather11 Build** and choose `feather11-ultra-lowram`
(the ISO is generated and verified on the runner; keep it only if your storage
allows it).

Windows host with enough disk:

```powershell
feather11 build --recipe feather\recipes\feather11-ultra-lowram.json `
  --source D:\feather\source\Win11.iso --index <windows-11-pro-index> `
  --workspace D:\feather\work --output D:\feather\out\Feather11-Ultra.iso `
  --tools D:\feather\tools --report D:\feather\out\ultra-report.json
```

## What the ultra profile adds

On top of `feather11-low-ram`:

- `feather-ultra-services`: `TrkWks` (Distributed Link Tracking),
  `PcaSvc` (Program Compatibility Assistant) and `DPS` (Diagnostic Policy
  Service) set to disabled. These are the only automatic, unprotected services
  the ultra review could defend. Restore with
  `sc config <name> start= auto`.

Nothing else was added by default. The review rejected Store auto-update
changes, location, feedback and search leftovers as either risky or without an
idle-RAM benefit.

## What was already reduced in v0.1.0

- Telemetry: `AllowTelemetry=0`, Error Reporting off, AppCompat inventory off,
  `DiagTrack` disabled.
- Background activity: Delivery Optimization peering off, Edge background mode
  and startup boost off, message sync off.
- Privacy: activity history off, cross-device clipboard off.
- Apps: Copilot, Teams, Outlook, News/Weather, Office promos, Clipchamp,
  Solitaire, Phone Link, Feedback Hub, Dev Home, social apps, Maps, Quick
  Assist and OEM promo apps removed.
- Ads/Copilot/Widgets suppressed; web search off while local search stays.
- In the Low-RAM profile only: Xbox apps/services, OneDrive sync, Search
  indexing (`WSearch`) and `SysMain`.

## What was rejected, and why

| Idea | Why rejected |
| --- | --- |
| Disable Defender, Firewall, Windows Update or WinRE | Security, servicing and recovery are requirements |
| Core-style WinSxS pruning / `ResetBase` | Irreversible and breaks servicing |
| Remove the modern shell, DWM, Start, Settings or Explorer | The result must still be Windows 11 |
| Disable audio, networking, input, notifications or boot services | Core functionality |
| Remove Edge/WebView2, WOW64, .NET, IMEs, speech, print drivers | Application, language and accessibility compatibility |
| Remove languages/fonts/drivers for a smaller image | Not a RAM win and breaks devices |
| Disable `Spooler` | Printing is a basic desktop function |
| Disable `WpnService` | Notifications are required |
| Disable `lfsvc`, `WbioSrvc`, `SensrSvc`, `WalletService`, `wisvc`, `diagnosticshub...` | Manual/trigger-start; no idle RAM return |
| Remove every app for a smaller image | The brief explicitly says a smaller image is not lower RAM |
| Disable all animations/transparency | The brief requires the Windows 11 look |

## Feasibility of under 4 GB

**UNVERIFIED reasoning**, based on documented facts:

- Microsoft documents **4 GB** as the Windows 11 minimum, including for VMs,
  with 2+ virtual processors, Gen 2, Secure Boot and TPM 2.0. That is a support
  floor, not a capability limit, but below it the configuration is unsupported.
- Commit limit = RAM + pagefile. At 2 GB with a 2 GB pagefile the limit is
  roughly 4 GB. The resident stack (kernel, Defender, DWM, Explorer, shell
  hosts, service groups) has an unmeasured floor.
- Preserving Defender, Update, WinRE and the modern shell removes the largest
  available reductions. What remains is largely protected or negligible.
- Therefore: **4 GB** is the only supported size and the realistic target;
  **3 GB** is plausible for light desktop work but likely to page under
  updates/Defender scans; **2 GB** is experimental and expected to be
  uncomfortable or unusable for sustained multi-app work. These expectations
  are NOT results.

Windows Setup enforces the 4 GB check, so 2/3 GB runs require test media with
the upstream `hardware-bypass` option. That option is not in any shipped
Feather recipe.

## What was measured

Offline only (see `RAM-BENCHMARKS.md` and the build reports):

- v0.1.0 Balanced applied footprint: 14.19 GiB vs 14.84 GiB stock.

### Ultra Low-RAM offline audit (run `51071753768`)

| Metric | Microsoft source | Feather11 Ultra |
| --- | --- | --- |
| ISO | 8,628.2 MiB (multi-edition) | **6,330,802,176 bytes (5.90 GiB)**, SHA-256 `6230B1E8503E5D65AB7AA42BA35FA2BFB61B1594F5135EFB8A93F2C7AD3FB084` |
| Final install WIM | 8,155,984,950 bytes | **5,528,503,550 bytes** |
| Applied installed footprint | 14.84 GiB | **14.04 GiB (-0.80 GiB, -5.4%)** |
| Provisioned apps | 47 | **27** |
| Services automatic / disabled | 81 / 15 | **75 / 28** |
| Enabled features | 13 | 12 |
| Startup entries | 2 Run + 1 folder | 2 Run + 1 folder |
| `WinDefend` / `wuauserv` | - | **automatic / manual**, no Defender or Update restriction values |
| Privacy policies | defaults | telemetry 0, background deny 2, activity feed 0, clipboard sync 0, Delivery Optimization peering 0, web search off, Edge background off, Copilot/Widgets off |
| Idle RAM, committed memory, CPU, boot time | **NOT TESTED** | **NOT TESTED** |

These are storage and configuration measurements. They do not prove lower RAM
usage, and no RAM figure is claimed.

These are storage/configuration measurements, not RAM.

## Configurations successfully tested

**None yet.** No 2, 3, 4 or 8 GB VM has been booted for v0.2.0. Screenshots
are NOT COLLECTED. The matrix requires a self-hosted Windows runner with
Hyper-V and 120+ GB free disk; GitHub-hosted runners cannot provide it, and the
development machine must not host multi-GB VMs.

To produce the missing evidence:

1. Attach a self-hosted runner labelled `windows` and `hyperv` with Hyper-V and
   enough disk.
2. Keep an ISO artifact from a build (`keep_iso=true`) if your Actions storage
   allows it, or build on the VM host.
3. Run **Feather11 VM Matrix** with the artifact name and run id.
4. The harness installs each configuration, captures console screenshots and
   runs `Measure-FeatherVM.ps1` when guest credentials are supplied.
5. Compare the reports with `feather-memreport`.

## Known compatibility limitations

- 2/3 GB installs need hardware-bypass test media; no support is implied.
- Ultra disables Search indexing and `SysMain`: Start-menu/Explorer search is
  degraded and prefetching stops.
- Ultra disables `DPS`: Windows troubleshooting and diagnostic repair may not
  work.
- Ultra disables `PcaSvc`: compatibility remediation for legacy apps is lost.
- Ultra disables `TrkWks`: shortcut/link tracking across volumes is lost.
- Low-RAM/Ultra disable OneDrive sync and Xbox services.
- Feature updates can restore removed apps (upstream behavior).

## Restoring changes

- Services: `sc config <name> start= auto|demand|disabled`.
- Scheduled tasks: set `<Enabled>true</Enabled>` in
  `C:\Windows\System32\Tasks\<task>`.
- Policies: delete the value or set the Windows default (each value is listed
  in `feather/docs/research/privacy-policy-map.md`).
- Use `feather11-balanced` instead of a low-RAM profile for the safe default.
