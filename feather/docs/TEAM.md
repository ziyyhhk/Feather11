# Feather11 engineering team

The Feather11 rebuild was run as one coordinated program. The platform cannot
execute 40 agents concurrently, so the 40 responsibilities were grouped into
workstreams and run in coordinated batches by specialist subagents plus the
lead. A role is only listed as covered when a deliverable or verified result
exists; a role with no runnable evidence says so.

| # | Role | Workstream | Executed by | Evidence |
| --- | --- | --- | --- | --- |
| 1 | Lead Architect | Architecture and integration | Lead | `feather/docs/ARCHITECTURE.md`, this repository |
| 2 | Repository Engineer | Fork, structure, upstream tracking | Lead | `ziyyhhk/Feather11`, fork of `ntdevlabs/tiny11builder`, `NOTICE.md` |
| 3 | Windows Architecture Engineer | Component dependencies | Subagent | `feather/docs/research/privacy-policy-map.md`, `service-task-risk-matrix.md` |
| 4 | Compatibility Engineer | App/hardware/driver compatibility | Subagent + Lead | Kept Edge/WebView2, WOW64, .NET, IMEs, speech, print drivers in shipped recipes |
| 5 | Documentation Engineer | Technical documentation | Lead + Subagents | `README.md`, `feather/docs/*.md` |
| 6 | RAM Optimization Engineer | Memory usage | Subagent + Lead | `feather/docs/research/service-task-risk-matrix.md`, low-RAM recipe |
| 7 | CPU Optimization Engineer | Background CPU | Subagent + Lead | Background-app, Edge and task policies |
| 8 | Service Optimization Engineer | Services | Subagent + Lead | Service matrix, `FeatherCatalog` service policies |
| 9 | Startup Optimization Engineer | Startup apps | Subagent | Service matrix, startup counts in `Invoke-FeatherAudit.ps1` |
| 10 | Scheduled Tasks Engineer | Scheduled tasks | Subagent + Lead | Task matrix, reversible task disabling in `FeatherCatalog` |
| 11 | Package Removal Engineer | App packages | Lead | Feather recipes using the upstream verified removal catalog |
| 12 | Component Store Engineer | WinSxS | Lead | Supported `StartComponentCleanup` only; no manual WinSxS deletion |
| 13 | Storage Optimization Engineer | Installed size | Lead | Compact installation, recovery compression, audit volume-delta |
| 14 | Boot Optimization Engineer | Boot performance | Subagent + Lead | Boot-file verification in the build; VM procedure |
| 15 | UI Responsiveness Engineer | Shell responsiveness | Lead | `feather-shell-responsiveness` (delays only; animations preserved) |
| 16 | Windows Shell Engineer | Explorer and shell | Lead | Shell policies preserved; startup delay trimmed |
| 17 | File Explorer Engineer | Navigation | Lead | Explorer policies kept; no shell package removal |
| 18 | Search Engineer | Search tradeoffs | Lead | Web search off by policy; index preserved in Balanced, disabled only in Low-RAM |
| 19 | Networking Engineer | Networking | Lead + Subagent | Networking services on the protected list; VM procedure |
| 20 | Driver Engineer | Drivers | Lead | No driver payload removal in shipped recipes; driver count in the audit |
| 21 | Windows Update Engineer | Servicing | Lead | No update-blocking policies; protected-service tests; `cleanup` without ResetBase |
| 22 | Security Engineer | Defender, firewall | Lead | Defender/firewall preserved; protected lists in `FeatherCatalog`; recipes reject `device-encryption` |
| 23 | Privacy Engineer | Telemetry and privacy | Subagent | `feather/docs/research/privacy-policy-map.md` |
| 24 | Recovery Engineer | Recovery | Lead | WinRE kept; Regular flavor only; recovery services protected |
| 25 | Rust Engineer | Rust utilities | Subagent | `feather/tools/feather-wiminfo` |
| 26 | PowerShell Engineer | Image automation | Subagent | `feather/scripts/Feather11.Validation.psm1`, `Test-FeatherRepository.ps1` |
| 27 | DISM Engineer | Image servicing | Lead | `src/Feather11.Cli`, DISM smoke test in `test.yml` |
| 28 | XML Engineer | Unattend configuration | Subagent | Unattend validation in `Feather11.Validation.psm1` |
| 29 | Build Engineer | GitHub Actions | Lead | `.github/workflows/build.yml`, `test.yml`, `benchmark.yml`, `cleanup.yml`, `release.yml` |
| 30 | ISO Engineer | ISO generation and validation | Lead | `feather11 verify` boot-file and WIM checks in `build.yml` |
| 31 | Benchmark Engineer | Memory/CPU benchmarks | Subagent + Lead | `Measure-FeatherVM.ps1`, `Invoke-FeatherAudit.ps1` |
| 32 | VM Testing Engineer | VM boot and install | Subagent | `feather/docs/VM-TESTING.md` (external VM; not runnable in CI) |
| 33 | Regression Engineer | Regression checks | Lead | Upstream tests + `tests/Feather11.Tests` |
| 34 | Security Testing Engineer | Security validation | Lead | Protected-component tests, forbidden-option tests |
| 35 | Installation Testing Engineer | Clean installation | Subagent | VM procedure (external; NOT TESTED in CI) |
| 36 | Application Testing Engineer | App compatibility | Subagent | VM procedure (external; NOT TESTED in CI) |
| 37 | Hardware Testing Engineer | Drivers and hardware | Subagent | VM procedure (external; NOT TESTED in CI) |
| 38 | Performance Analyst | Baseline comparison | Lead | `feather/docs/BENCHMARKING.md`, build summary JSON |
| 39 | Cleanup Engineer | Remove dead files | Lead | `.github/workflows/cleanup.yml`, runner cleanup, `.gitignore` |
| 40 | Release Engineer | Artifacts and reproducibility | Lead | `.github/workflows/release.yml`, release notes template |

## Coordination rules used

- The lead owned integration and every shared file. Subagents wrote only to
  isolated paths and never committed or pushed.
- No agent removed another agent's work.
- Every change is covered by the upstream test suite, the Feather test suite,
  the PowerShell validator or the build workflow.
- Results that cannot be measured on a hosted runner are recorded as
  **NOT TESTED** with the external procedure that would measure them.
- Agent count is not progress: the matrix above is the progress record.

## v0.3.0 engineering round (10 specialist roles)

All ten roles ran in coordinated batches led by the lead engineer. Each wrote
only isolated files; the lead integrated every shared file and reviewed the
reports.

| # | Role | Deliverable |
| --- | --- | --- |
| 1 | Windows memory engineer | `feather/docs/research/v030-memory.md` |
| 2 | Windows component engineer | `feather/docs/research/v030-components.md` |
| 3 | Service and scheduled-task engineer | `feather/docs/research/v030-services.md` |
| 4 | Privacy engineer | `feather/docs/research/v030-privacy.md` |
| 5 | Gaming compatibility engineer | `feather/docs/research/v030-gaming.md` |
| 6 | ISO and servicing engineer | `feather/docs/research/v030-servicing.md` |
| 7 | QEMU and virtualization engineer | `feather/qemu/run-qemu-test.sh`, `run-qemu-test.ps1`, `README.md` |
| 8 | Rust tooling engineer | `feather/tools/feather-evidence` |
| 9 | Benchmark and QA engineer | `feather/docs/research/v030-benchmarks.md` |
| 10 | Integration and security engineer | final integration review after all changes |

The lead also implemented the v0.3.0 profile layer (`feather-privacy-hardened`,
`feather-gaming-tuned`, reviewed task targets), the four profile recipes, the
QEMU GitHub Actions workflow and the evidence documentation.
