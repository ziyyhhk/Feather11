# Feather11 QEMU boot tests

QEMU harness for booting a Feather11 (or any Windows 11) ISO on Linux and
Windows runners and capturing the guest display as evidence. It complements
[VM-TESTING.md](../docs/VM-TESTING.md) (the manual measurement procedure) and
[VM-MATRIX.md](../docs/VM-MATRIX.md) (the Hyper-V matrix): this harness works
where Hyper-V does not exist, mainly GitHub-hosted runners and cloud VMs.

The two scripts are
[`run-qemu-test.sh`](run-qemu-test.sh) (Linux) and
[`run-qemu-test.ps1`](run-qemu-test.ps1) (Windows).

> **These scripts were written but not executed in the development
> environment.** No VM was booted, no screenshots or `qemu-run.json` reports
> exist from this repository. The only verification performed was a shell
> syntax check of the bash script and a PowerShell parser check of the
> PowerShell script. Treat the first real run as a shakedown.

## What the harness does

1. Checks/installs prerequisites (Linux only), creates a run directory and hashes
   the ISO (SHA-256).
2. Creates a sparse 64 GB qcow2 disk and (when OVMF is available) a writable
   copy of the OVMF variable store inside the output directory.
3. Starts `qemu-system-x86_64` with:
   - IDE disk and IDE CD-ROM (Windows Setup has no virtio drivers),
   - `-boot order=d` so the CD is tried first,
   - an `e1000` NIC on user-mode networking, `std` VGA, 4 vCPU, 4 GB RAM,
   - the QEMU monitor on a Unix socket (Linux) or a loopback TCP socket
     (Windows; QEMU on Windows has no Unix sockets).
4. Every `ScreenshotIntervalSeconds` sends `screendump shot-NNNN-<timestamp>.ppm`
   through the monitor, converts it to PNG and records the timestamp.
5. Stops at `TimeoutMinutes`, shuts QEMU down and deletes the disk and OVMF
   variable copy it created.

It deliberately does **not** interact with setup, analyze screenshots, or claim
that Windows booted. A screendump only proves that the guest display rendered
something.

## Prerequisites

Linux (Ubuntu/Debian runners, cloud VMs):

| Requirement | Notes |
| --- | --- |
| `qemu-system-x86`, `qemu-img` | Installed with `apt-get` when missing. |
| `ovmf` | Optional but recommended. Without it the script falls back to SeaBIOS. |
| ImageMagick (`magick`/`convert`) or netpbm (`pnmtopng`) | Installed when missing. |
| `python3` (or `socat`) | Needed to talk to the monitor socket. `python3` is also used for PPM analysis. |
| `sudo` | Needed for `apt-get` when not root. |
| `swtpm` | Optional. Not used: no TPM is attached. |

Windows runners:

| Requirement | Notes |
| --- | --- |
| QEMU for Windows | Must be on `PATH` or in `C:\Program Files\qemu` (for example `choco install qemu`). The script does not install it. |
| PowerShell 5.1 or later | Windows PowerShell is enough. |
| `qemu-img` | Next to `qemu-system-x86_64` or on `PATH`. |
| .NET `System.Drawing` | Ships with Windows PowerShell. Used for PPM-to-PNG; no ImageMagick needed. |
| WHPX | Optional. Needs Windows Hypervisor Platform plus nested virtualization on a VM host. |

An ISO is never downloaded: pass one you built yourself.

## KVM vs TCG

| Accelerator | When | Expectation |
| --- | --- | --- |
| KVM (Linux) | `/dev/kvm` exists, is readable/writable, `qemu -accel help` lists `kvm` and a 6 s probe loads it. | Near-native speed. Windows Setup should reach its UI within minutes. |
| WHPX (Windows) | `qemu -accel help` lists `whpx` and a 4 s probe stays running. | Near-native speed when the Windows Hypervisor Platform feature is enabled and nested virtualization is available. |
| TCG | Otherwise (the normal case on hosted runners). | Pure software emulation. Very slow: the default 120 minute timeout may only get through firmware and the boot spinner. |

The script records `accelerator.requested`, `accelerator.chosen` and a
`reason` in `qemu-run.json`. `-Accel kvm` / `--accel kvm` means "hardware
acceleration if available"; on Windows that is WHPX. If it is unavailable the
run falls back to TCG instead of failing.

TCG does **not** truly run 4 vCPUs in parallel. Even with multi-threaded TCG,
4 vCPUs share the host core(s); the 4 vCPU setting exists to match the
VM-TESTING.md configuration, not to give 4 real cores.

## Windows runner limitations

- GitHub-hosted `windows-*` runners are VMs themselves. WHPX needs nested
  virtualization, which is normally not available, so expect TCG.
- QEMU is usually not preinstalled; install it in a workflow step or use a
  self-hosted runner.
- TCG-emulated Windows 11 x64 is extremely slow. A run may show only the
  firmware splash or the boot spinner in 120 minutes. That is a recorded
  `NOT TESTED` result, not a hidden failure.
- No TPM and no Secure Boot are attached. A stock Windows 11 ISO stops at
  "This PC can't run Windows 11". Feather11/Tiny11 images carry the hardware
  check bypass; the script never modifies the ISO.
- `-display none` is always used: there is no visible window, only screenshots.

## Commands

Linux:

```bash
chmod +x feather/qemu/run-qemu-test.sh

# Default: 4 GB RAM, 4 vCPU, 64 GB disk, 120 min, auto accelerator
./feather/qemu/run-qemu-test.sh --iso /path/to/Feather11.iso

# Explicit TCG, shorter timeout, custom evidence directory, install intent
./feather/qemu/run-qemu-test.sh --iso /path/to/Feather11.iso \
    --accel tcg --timeout-minutes 45 \
    --output-dir /tmp/qemu-evidence --mode install
```

Windows:

```powershell
# Default: 4 GB RAM, 4 vCPU, 64 GB disk, 120 min, auto accelerator
.\feather\qemu\run-qemu-test.ps1 -IsoPath D:\ISOs\Feather11.iso

# Explicit TCG, shorter timeout, custom evidence directory, install intent
.\feather\qemu\run-qemu-test.ps1 -IsoPath D:\ISOs\Feather11.iso `
    -Accel tcg -TimeoutMinutes 45 `
    -OutputDir D:\qemu-evidence -Mode install
```

## Parameters

| Linux | Windows | Default | Meaning |
| --- | --- | --- | --- |
| `--iso` | `-IsoPath` | required | ISO to boot. |
| `--ram-mb` | `-RamMb` | 4096 | Guest RAM in MB. |
| `--cpus` | `-Cpus` | 4 | Guest vCPUs. |
| `--disk-gb` | `-DiskGb` | 64 | Sparse qcow2 disk size in GB. |
| `--timeout-minutes` | `-TimeoutMinutes` | 120 | Wall-clock limit for the run. |
| `--mode` | `-Mode` | `boot` | `boot` or `install` intent. |
| `--output-dir` | `-OutputDir` | `./qemu-out/<run-id>` | Evidence directory. |
| `--screenshot-interval-seconds` | `-ScreenshotIntervalSeconds` | 120 | Delay between screendumps. |
| `--accel` | `-Accel` | `auto` | `auto`, `tcg` or `kvm`. |

Both modes run the same VM. `boot` just boots the ISO; `install` expects setup to
progress (only meaningful with an unattended ISO, since nothing clicks the UI)
and changes how levels 4 and 5 are classified.

## Screenshots and qemu-run.json

Each run directory contains:

```text
qemu-out/<run-id>/
  qemu-run.json          machine-readable report (written even on failure)
  shot-0001-20261223T101512Z.png
  shot-0002-20261223T101712Z.png
  ...
  serial.log             guest serial output (usually empty for Windows)
  qemu-stdout.log        QEMU console output
  qemu-stderr.log        QEMU warnings and errors
  qemu-img.log           disk creation output
  OVMF_VARS.fd           temporary OVMF variable store (deleted at the end)
  disk.qcow2             temporary disk (deleted at the end)
```

Every screenshot file name carries its UTC capture time, and every entry in
`qemu-run.json` has its own `timestamp`. The PPM is converted to PNG and
removed; if conversion fails the PPM is kept and recorded instead.

`qemu-run.json` main sections:

| Section | Content |
| --- | --- |
| `tool`, `toolVersion`, `runId`, `mode` | Identity of the run. |
| `iso` | Name, path, size and SHA-256. |
| `qemu` | Binary, version and monitor endpoint. |
| `accelerator` | Requested and chosen accelerator, the reason, `/dev/kvm` presence, `-accel help` output. |
| `firmware` | `uefi` (OVMF) or `seabios`, the firmware paths and a note. |
| `guest` | RAM, vCPU, disk, machine type, CPU model, NIC, display, TPM state and the TCG/hardware-check notes. |
| `startedAt`, `finishedAt`, `durationSeconds`, `timedOut`, `qemuExitCode` | Timing and process outcome. |
| `screenshots` | One entry per capture: index, timestamp, PNG/PPM name, width, height, sampled non-blank fraction and PPM bytes. |
| `observations` | QEMU events: command line, process start/exit, monitor status, block stats, log warnings, each screendump. |
| `levels` | Statuses 1-5, see below. |
| `cleanup` | Whether QEMU stopped and the disk, OVMF vars and socket were deleted, plus any cleanup errors. |
| `exitCode`, `errors` | Final result and the full error list. |

### Levels

| Level | Name | How it is decided |
| --- | --- | --- |
| 1 | QEMU starts and monitor responds | `PASS` when QEMU started and at least one screendump was captured; otherwise `FAIL`. |
| 2 | Guest display rendered content | `PASS` when at least one screendump has visible (non-black) pixels; `NOT TESTED` when all are blank. This does not prove a boot. |
| 3 | Windows Setup UI reached (human review) | Always `NOT TESTED` automatically: it needs a human looking at the PNGs. |
| 4 | Installation completed | `BLOCKED` in boot mode; `NOT TESTED` in install mode without an unattended ISO. |
| 5 | Desktop reached | `BLOCKED` in boot mode; otherwise `NOT TESTED`. A screendump is never labeled "desktop reached". |

The script exits non-zero only on a harness failure (QEMU could not start, no
screenshot could be captured, QEMU crashed, prerequisites missing). Documented
`BLOCKED` / `NOT TESTED` levels do not fail the run.

## Attaching evidence as GitHub Actions artifacts

Linux runner example:

```yaml
jobs:
  qemu-boot-test:
    runs-on: ubuntu-24.04
    timeout-minutes: 180
    steps:
      - uses: actions/checkout@v4
      - name: Download ISO artifact
        uses: actions/download-artifact@v4
        with:
          name: feather11-iso
          path: isos
      - name: Run QEMU boot test
        continue-on-error: true
        run: |
          ./feather/qemu/run-qemu-test.sh --iso isos/Feather11.iso \
            --timeout-minutes 60 --output-dir qemu-evidence
      - name: Upload QEMU evidence
        if: always()
        uses: actions/upload-artifact@v4
        with:
          name: qemu-boot-evidence
          path: qemu-evidence
          if-no-files-found: warn
```

Windows runner example (same idea):

```yaml
jobs:
  qemu-boot-test-windows:
    runs-on: windows-2025
    timeout-minutes: 180
    steps:
      - uses: actions/checkout@v4
      - name: Install QEMU
        run: choco install qemu --no-progress -y
      - name: Download ISO artifact
        uses: actions/download-artifact@v4
        with:
          name: feather11-iso
          path: isos
      - name: Run QEMU boot test
        continue-on-error: true
        run: |
          .\feather\qemu\run-qemu-test.ps1 -IsoPath .\isos\Feather11.iso `
            -TimeoutMinutes 60 -OutputDir qemu-evidence
      - name: Upload QEMU evidence
        if: always()
        uses: actions/upload-artifact@v4
        with:
          name: qemu-boot-evidence-windows
          path: qemu-evidence
          if-no-files-found: warn
```

`continue-on-error` is deliberate: a slow TCG run that never reaches setup is
evidence, not a build break. The JSON artifact carries the honest statuses.

## Cleanup and safety

- Everything the run creates (disk, OVMF variable copy, monitor socket, logs,
  PNGs) lives inside the output directory.
- Cleanup runs in a `finally` block (bash `trap`/PowerShell `finally`): QEMU is
  asked to `quit`, then terminated if needed, and the disk and variable copy are
  deleted. Screenshots and `qemu-run.json` are kept as evidence.
- Deletion is guarded: a path outside the output directory is never removed.
- The ISO is attached read-only and never copied or modified.
- Use a fresh `--output-dir` per run; the script refuses to reuse a directory
  that already contains a monitor socket.

## Troubleshooting

| Symptom | Likely cause and fix |
| --- | --- |
| `qemu-system-x86_64 not found` | Linux: `apt-get install qemu-system-x86`. Windows: install QEMU or add `C:\Program Files\qemu` to `PATH`. |
| `monitor socket path ... over the limit` | Unix socket paths are limited to ~100 characters. Pass a shorter `--output-dir`. |
| Screenshots are all black | TCG is still in firmware, the guest has not initialized the display, or QEMU failed to boot the ISO. Check `qemu-stderr.log` and the JSON observations. |
| `WHPX probe exited` in the reason | Windows Hypervisor Platform is not enabled, or the runner has no nested virtualization. TCG is used instead. |
| `KVM probe failed` | `/dev/kvm` exists but is unusable (permissions, nested virtualization). TCG is used instead. |
| Setup shows "This PC can't run Windows 11" | No TPM/Secure Boot. Use a Feather11/Tiny11 ISO with the bypass, or an upstream bypass answer file. The script does not modify the ISO. |
| Disk full | The qcow2 grows as the guest writes. Lower `--disk-gb`, shorten the timeout or free space. |
| The PNG conversion is slow (Windows) | PPM-to-PNG uses .NET `System.Drawing`. It is fine at a 120 s interval; do not set a very short interval on large resolutions. |

## Not executed in this environment

These scripts and this document were created on a development machine that
must not run a multi-GB VM. **No QEMU instance was started, no ISO was booted
and no screenshot or JSON report exists.** Only a bash syntax check and a
PowerShell parser check were run. Review the first run's `qemu-run.json` and
screenshots by hand before trusting any of it.
