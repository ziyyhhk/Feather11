# Feather11 0.1.0

An extremely lightweight, performance-focused Windows 11 image builder, forked
from [Tiny11 Builder](https://github.com/ntdevlabs/tiny11builder).

## Supported Windows version

Windows 11 client, 22H2 (build 22621) or newer, x64 or ARM64, serviced with
matching Microsoft deployment tools. The automated build uses the current x64
English media Microsoft publishes. Windows Server images are not supported by
the upstream engine.

## What is included

- **Feather optimization layer** on the upstream serviceable engine:
  deterministic offline policies applied after upstream policies, reversible
  scheduled-task disabling, and a guard that never touches Defender, Windows
  Update, recovery, networking, audio, input or core boot services.
- **Two profiles**: `feather11-balanced` (recommended) and
  `feather11-low-ram` (adds Search-index and SysMain removal, background-app
  denial, Xbox/service trimming and OneDrive sync disable).
- **`feather11` CLI**: Microsoft-official ISO resolution, edition inspection,
  ISO build, boot/WIM verification and pinned `oscdimg` acquisition.
- **`feather-wiminfo`**: a dependency-free Rust WIM/ESD metadata reader that
  needs no admin rights or mount.
- **PowerShell tooling**: repository validation, an offline image audit and a
  baseline-vs-Feather report comparison.
- **GitHub Actions**: build, test, benchmark, source audit, cleanup and
  release workflows on ephemeral runners.

## Verification

Every push runs the upstream .NET suite, the Feather test suite, the Rust
tests, PowerShell validation, a DISM capture/mount/commit smoke test and
workflow YAML parsing.

The build workflow acquires Microsoft media, builds the ISO, verifies its boot
files and contained editions, computes its SHA-256, and measures the applied
image offline (installed footprint, service start types, policies, apps,
packages, capabilities, drivers, startup entries). Exact sizes and hashes are
in that run's build summary artifact; they are deliberately not copied into
this document.

## NOT TESTED in CI

GitHub-hosted runners cannot boot an interactive Windows desktop with nested
virtualization. Idle RAM, idle CPU, boot time, first-boot OOBE, shell/audio
behavior, sleep/resume and application compatibility are **NOT TESTED** in CI.
Use `feather/docs/VM-TESTING.md` and `feather/scripts/Measure-FeatherVM.ps1`.

## Known limitations

- The ISO artifact is opt-in (`keep_iso`) because multi-GB artifacts consume
  Actions storage allowance.
- Microsoft's download catalog changes and can block regions; a direct
  Microsoft link can be supplied through the `SOURCE_ISO_URL` secret.
- Local-account OOBE setup is best effort and can be overridden by Windows.
- Feature updates can restore apps removed from an older image (upstream
  behavior).
- No ISO is attached to public releases by default; Microsoft's Windows license
  governs redistribution of modified Windows images.
- Upstream Tiny11 Builder has no standalone license file; see `NOTICE.md`.

## Upgrading

Windows Update remains functional in this profile. To change Feather settings,
rebuild from Microsoft media with a different recipe; the recipes are portable
JSON and can be loaded in the upstream WinUI app under **Custom → Load recipe**.
