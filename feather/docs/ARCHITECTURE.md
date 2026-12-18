# Feather11 architecture

Feather11 is a thin, opinionated layer over the upstream Tiny11 Builder. The
goal is to change as little of the working engine as possible while making the
result lighter, more private and reproducible in the cloud.

## Layers

```
 Microsoft Windows 11 ISO (official media)
            |
            v
 OfficialImageDownloader / LatestWindowsMedia   (upstream, Microsoft hosts only)
            |
            v
 Tiny11Builder.Core BuildEngine                 (upstream servicing engine)
   + FeatherCatalog                             (Feather policies, tasks, guard lists)
   + Feather recipes                            (normal BuildRecipe JSON)
            |
            v
 Feather11 CLI (src/Feather11.Cli)              (headless orchestration)
            |
            v
 GitHub Actions on ephemeral Windows runners
            |
            v
 Feather11.iso  ->  verify -> offline audit -> reports -> cleanup
```

## Why this shape

- **The upstream engine is the product.** Tiny11 Builder already has a tested
  DISM servicing loop, safe-boundary cancellation, mount recovery, checkpoint
  resume, verified offline-registry writes and a large unit-test suite. Rewriting
  it would add risk without a performance gain.
- **The CLI is a thin adapter.** `feather11` only parses arguments, resolves
  source media, fills recipe paths, calls `BuildEngine.BuildAsync`, and verifies
  the output. It adds no second servicing implementation.
- **The Feather layer is data plus a small catalog.** `FeatherCatalog` owns
  Feather-only policies and task changes. `FeatherOption` entries are ordinary
  `CleanupOption` objects marked `CustomOnly`, so upstream presets cannot pick
  them up and the WinUI app can still display them.
- **PowerShell is used where Windows is the API.** Validation and the offline
  audit use DISM, registry loading and WMI. They run on Windows runners only.
- **Rust is used only where it wins.** `feather-wiminfo` reads WIM/ESD XML
  metadata directly from the file header: no admin, no mount, no DISM, no
  multi-second process startup. It is a preflight tool, not a replacement for
  DISM servicing.

## Safety invariants

1. Shipped recipes use `Flavor: Regular`; Core pruning and `/ResetBase` are
   never selected. Update uninstallability and recovery stay intact.
2. Defender, Windows Update, WinRE, networking, audio, input, notifications and
   core boot services are on the protected list in `FeatherCatalog` and are
   asserted by tests.
3. Feather policies are applied after upstream policies, so values are
   deterministic.
4. Service tweaks skip missing service keys instead of creating phantom ones.
5. Task tweaks edit XML in place with the original encoding; no task file is
   deleted.
6. Every shipped recipe is parsed by `BuildRecipe.Read` in tests and by the
   PowerShell validator.

## Data flow of a build

1. `feather11 download` resolves Microsoft's current Windows 11 ISO (or accepts
   a direct Microsoft URL) and verifies its SHA-256 when Microsoft publishes one.
2. `feather11 inspect` lists editions; the workflow selects Professional.
3. `feather11 build` reads a Feather recipe, overrides paths/index from the
   command line, ensures `oscdimg.exe`, and calls the upstream engine.
4. The engine copies media, exports one edition, mounts it, removes selected
   apps/features, applies policies and tasks, cleans superseded components
   without ResetBase, commits, compresses and creates the ISO.
5. `feather11 verify` re-attaches the ISO, checks the boot files and WIM
   editions, and hashes the ISO.
6. `Invoke-FeatherAudit.ps1` applies the image to a scratch directory, measures
   the real volume delta, loads the offline hives and records the configuration.
7. Reports are uploaded; the multi-GB ISO is kept only when `keep_iso` is set;
   the runner directory is deleted.

## Explicit non-goals

- Booting and interactively testing the image inside GitHub Actions. Hosted
  runners do not provide a reliable nested Windows desktop VM, so those results
  are **NOT TESTED** in CI and are covered by `VM-TESTING.md`.
- Rewriting Windows components in Rust.
- Bypassing activation, licensing or hardware requirements in shipped recipes.
