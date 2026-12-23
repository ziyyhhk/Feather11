# Feather11 v0.3.0 report

Development branch `feather11-v0.3.0-optimization`, branched from the v0.2.0
work. `feather11`, `feather11-lowram-v0.2.0` and the `v0.1.0` release are
untouched. No v0.3.0 release is published: the acceptance criteria are not all
met.

## What was built

- **Six recipes**: `feather11-balanced`, `feather11-low-ram`,
  `feather11-ultra-lowram`, `feather11-gaming-balanced`,
  `feather11-gaming-low-ram`, `feather11-privacy-hardened`.
- **New Feather options**: `feather-gaming-tuned` (Game Mode on, Game Bar tips
  off, background recording off, Xbox stack kept) and `feather-privacy-hardened`
  (location, input personalization, speech model updates, sensitive app
  permissions, setting sync, Start recommendations, Edge sync/cookies,
  OneSettings). `feather-ultra-services` remains Ultra-only.
- **More telemetry reduction**: diagnostic log/dump limits, Edge metrics/site
  info/personalization reporting, and four reviewed scheduled tasks
  (`PcaPatchDbTask`, `StartupAppTask`, `AitAgent`, `Device Information\Device`).
- **Three Rust tools**: `feather-wiminfo` (WIM metadata),
  `feather-memreport` (VM report comparison), `feather-evidence` (release
  evidence gate). None is installed into the Windows image.
- **PowerShell tooling**: repository validation, offline image audit, report
  comparison, Hyper-V VM matrix with console screenshots, and a QEMU harness
  for Linux and Windows.
- **Workflows**: build, test, benchmark, source audit, cleanup, release,
  upstream CI, `vm-test.yml` (self-hosted Hyper-V) and `qemu-test.yml`.

## Engineering team

Exactly **10 specialist subagent roles** were used (memory, components,
services/tasks, privacy, gaming, servicing, QEMU, Rust, benchmark/QA,
integration/security), coordinated by the lead. Their deliverables are listed
in `TEAM.md` and `feather/docs/research/v030-*.md`.

## Verified results

| Item | Result |
| --- | --- |
| Branch test suite (upstream .NET, Feather, Rust x3, PowerShell, DISM smoke, YAML) | PASS at `7f475d4` |
| Privacy-Hardened ISO build | PASS, 1h06m, SHA-256 `6BF1B2806E97335C531343024F9A5054F47F48BD0AF2C08F18FF7B04FDA63326` |
| QEMU on a hosted Windows runner | PASS: WHPX acceleration detected, SeaBIOS, 4 GB guest, 60 genuine 1024x768 screendumps |
| Windows 11 Setup reached | **PASS (OCR)**: screenshots read "Windows 11 Setup", "Language to install English (United States)", "Microsoft" |
| Installation completed (Level 4) | **BLOCKED** - the run timed out at the Setup screen after 45 minutes; no unattended install is configured |
| Desktop reached (Level 5) | **NOT TESTED** |
| Idle RAM / committed / CPU / boot time | **NOT TESTED** - no installed guest |
| Stock vs Feather RAM comparison | **NOT TESTED** |
| Desktop screenshots | **NOT COLLECTED** - only Setup screens exist |
| Gaming compatibility | **NOT TESTED** - no GPU-backed host; static review only |
| Privacy/security audit | Static review + successful Privacy-Hardened build; no runtime verification |

QEMU evidence artifact: `Feather11-v0.3.0-QEMU-boot-4096MB-4` in run
`51284092482`.

## How the QEMU result was produced

`.github/workflows/qemu-test.yml` on `windows-2025`: the CLI downloaded
Microsoft's official ISO, QEMU was installed, and the harness booted the ISO,
sent Enter past the CD boot prompt, captured a screendump every 2 minutes and
converted PPM to PNG. A cloud-side Tesseract step OCR'd the last screenshots so
the content could be checked without downloading them to a laptop. The OCR text
is the evidence that Setup was reached; a human should still review the PNGs.

## Known issues and blockers

- No installed guest: an unattended Windows installation (disk layout, account,
  OOBE) is not configured, and the interactive Setup needs input the harness
  does not send beyond Enter.
- 2/3 GB installation requires test media with the upstream hardware bypass;
  Microsoft documents 4 GB as the minimum (VMs included).
- No GPU-backed host, so no FPS or anti-cheat testing.
- The `vm-test.yml` Hyper-V matrix needs a self-hosted runner; none exists.
- Some research documents contain pre-implementation proposals; the code and
  `feather-options.md` are authoritative.

## Next cloud-only method to complete the missing evidence

1. Build a **test-only** ISO with the upstream `hardware-bypass` option and a
   test unattend (disk layout, local test account, autologon).
2. Extend `qemu-test.yml` to install into the qcow2 disk, reboot into the
   installed system, then run `Measure-FeatherVM.ps1` through the QEMU guest
   agent or a first-logon task and OCR/capture the desktop.
3. Alternatively attach a self-hosted Hyper-V runner and run `vm-test.yml`.

## Release readiness

**Not ready for a v0.3.0 tag.** The build, profiles and Setup boot are real and
reproducible; installation, desktop, RAM/CPU measurements, stock comparison,
and gaming validation are missing.
