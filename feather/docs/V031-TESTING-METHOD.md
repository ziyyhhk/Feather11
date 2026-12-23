# Feather11 v0.3.1 cloud QEMU testing method

Branch: `feather11-v0.3.1-cloud-testing`. This document records the history
investigation, the working precedent from v0.3.0, the capabilities of the
GitHub-hosted QEMU environment, the eight test levels, the unattended install
method and the evidence rules for v0.3.1 cloud testing. It complements
[VM-TESTING.md](VM-TESTING.md) (manual measurement procedure),
[VM-MATRIX.md](VM-MATRIX.md) (Hyper-V matrix) and
[`feather/qemu/README.md`](../qemu/README.md) (QEMU harness reference).

## 1. History investigation: there is no older method to recover

Two history queries were run on this repository with all branches and tags
included:

```powershell
git log --all --oneline -- .github/workflows
git log --all --oneline --grep qemu -i
```

Result:

- The `--grep qemu` log contains only the v0.3.0 QEMU work by the lead:
  `7f475d4` (harness added), `94f182c`, `79a420e` (harness fixes) and
  `ffc2eca` (evidence recorded).
- The workflow history goes back through v0.2 and v0.1 commits. The earliest
  VM-related commit is `a1287c3` ("feat(v0.2): add VM matrix workflow and RAM
  benchmark record"), the Hyper-V matrix. `e3777d4` and `631b57b` are later
  v0.2 VM harness fixes.
- No commit, branch or tag contains an earlier QEMU/VM testing method that
  could be restored.

So the lineage is: v0.2 Hyper-V matrix (self-hosted) -> v0.3.0 QEMU harness
(cloud) -> this v0.3.1 method. **No recovered older method is claimed.**

## 2. Working precedent (v0.3.0)

The only cloud VM evidence that exists is run `51284092482`, artifact
`Feather11-v0.3.0-QEMU-boot-4096MB-4`:

- QEMU on a GitHub-hosted `windows-2025` runner detected **WHPX**.
- No OVMF firmware was found next to QEMU, so the guest booted under
  **SeaBIOS** with **4 GB** RAM.
- 60 genuine 1024x768 screendumps were captured.
- Cloud-side OCR of the screenshots read:
  `Windows 11 Setup / Language to install English (United States) / Microsoft`.
- Level 3 (Setup UI) is therefore supported by OCR plus the PNGs. Level 4
  (installation) was **BLOCKED**: the run timed out at the Setup screen after
  45 minutes, because no unattended install is configured and the harness only
  sends Enter past the CD boot prompt. Level 5 (desktop) was **NOT TESTED**.

That is the baseline to extend, not a completed test: Setup was reached, but
Windows was never installed and no desktop was observed.

## 3. Environment capabilities

| Capability | Status | Meaning for tests |
| --- | --- | --- |
| WHPX | **Observed available** on `windows-2025` (run `51284092482`) | Near-native speed when the Windows Hypervisor Platform feature is enabled and nested virtualization is exposed. Not guaranteed on every run or runner; the harness probe result is recorded in `accelerator.chosen`/`reason`. |
| KVM | **Not applicable** on Windows runners | KVM is a Linux accelerator (`/dev/kvm`). Hosted Linux runners normally have no nested virtualization either, so do not plan a test around KVM. |
| TCG | Fallback when no accelerator is usable | Pure software emulation. Very slow: a 120 minute run may only reach firmware or the boot spinner. 4 vCPUs are not truly parallel under TCG. |
| OVMF (UEFI firmware) | **Not found** next to QEMU on the Windows runner | The harness falls back to SeaBIOS (legacy BIOS, no UEFI). Linux runners can install `ovmf` and get UEFI. Record which firmware the run used (`firmware.type`). |
| VNC/SPICE vs monitor screendump | Screendump is the evidence path | The harness runs `-display none` and sends `screendump` through the QEMU monitor, converting PPM to PNG. No VNC or SPICE server is used. VNC could drive an interactive console, but it is not evidence by itself. |
| qcow2 | Available | `qemu-img` creates a sparse 64 GB qcow2 disk per run. It grows as the guest writes and is deleted at the end; the disk is not an artifact. |
| Disk image (ISO) | Attached read-only | The Windows/Feather11 ISO is an IDE CD-ROM; it is never copied, modified or re-signed. |
| TPM | **Not attached** | No swtpm on the runner, `guest.tpm` is `none`. Windows 11 Setup requires TPM 2.0, so the bypass is mandatory inside the test VM. |
| Secure Boot | **Not attached** | SeaBIOS has no Secure Boot; OVMF variables with Microsoft keys are not configured. Windows 11 Setup requires it, so the bypass is mandatory inside the test VM. |
| Hosted-runner limits | `windows-2025` is ephemeral | About 4 vCPU, 16 GB RAM and 14 GB free SSD; the maximum job duration is 6 hours; every run starts from scratch; nested virtualization is not guaranteed; artifacts are kept 30 days in the QEMU workflow. |

## 4. Test levels 1-8

Levels 1-5 already exist in `feather/qemu/run-qemu-test.ps1` and
`qemu-run.json`. Levels 6-8 are the v0.3.1 extension needed to complete the
install and measurement story. A level is never inferred from a lower level.

| Level | Name | What it proves | Method |
| --- | --- | --- | --- |
| 1 | QEMU starts and monitor responds | The harness could launch QEMU and talk to the monitor; at least one screendump was captured. Nothing about Windows. | Automated: process start plus monitor `screendump` command returning a PPM. Status in `levels.1`. |
| 2 | Guest display rendered content | The guest display pipeline produced non-black pixels. This proves rendering, not booting. | Automated: non-blank pixel fraction of at least one screendump. Status in `levels.2`. |
| 3 | Windows Setup UI reached | Windows Setup loaded and showed its first screen (language selection / "Install now"). | OCR of a screendump ("Windows 11 Setup", "Language to install") **plus** human review of the PNG. OCR alone is a classifier, not proof. |
| 4 | Installation completed | Setup applied Windows to the qcow2 disk and finished without an interactive answer. | Unattended install (section 5), then evidence: `setuperr`/`setupact` logs, a Windows tree on the disk, and a successful boot from the disk on the next QEMU start. Only `qemu-install.yml` can reach this. |
| 5 | Desktop reached | A signed-in desktop appeared on the installed system. | Boot from disk with autologon, screendump after the expected boot time, OCR of desktop elements (taskbar, desktop icon labels) or human review. Never from heartbeat or "VM is running". |
| 6 | Guest automation channel works | Commands can be executed in the installed guest and their output recovered to the host. | Install the QEMU guest agent via the answer file, or a first-logon scheduled task that writes results to a second FAT disk the host reads after shutdown. |
| 7 | Measurement executed in the guest | `Measure-FeatherVM.ps1` ran to completion and produced its JSON report (10 min warmup + 10 min sampling). | Trigger through level 6, copy the JSON out, parse it, check the sections are present and `ramMatchesConfiguration`. |
| 8 | Numbers reviewed and reportable | The JSON is valid evidence: two runs at the same configuration, spread noted, stock and Feather11 measured on the same runner configuration. | Human review of JSON plus screenshots; only then may cells be filled in the VM-TESTING.md tables. |

Reachability per mode:

- `qemu-test.yml` with `mode=boot` can reach level 3 at best. Levels 4-5 are
  reported `BLOCKED`/`NOT TESTED` by design.
- `qemu-test.yml` with `mode=install` and no unattended ISO stays at level 3;
  level 4 is `NOT TESTED`.
- `qemu-install.yml` (unattended) is the only path to levels 4-8.

## 5. How the unattended install works

The install is driven by a **test-only answer file** (`autounattend.xml`)
attached as a second CD-ROM. The ISO under test stays read-only and unmodified.

- **Answer file contents**: language and edition selection, full-disk partition
  layout, a local test account with autologon, and skipped OOBE privacy
  screens. Layout must match the firmware: MBR under SeaBIOS, GPT with ESP if
  OVMF is available.
- **Hardware bypass only inside the disposable VM**: the windowsPE phase
  writes the setup bypass registry values (TPM, Secure Boot, RAM, CPU checks)
  before the image is applied. This changes only the throwaway qcow2 guest on
  the ephemeral runner; it is never baked into a shipped image.
- **No activation change**: no product key beyond the generic install key if
  Setup needs one for edition selection, no KMS or MAK. An "Activate Windows"
  watermark in the test VM is acceptable.
- **No image security change**: Defender, updates and the shipped security
  configuration are left as they are. The answer file does not disable
  security features; the bypass only lets Setup run on a VM without a physical
  TPM or Secure Boot.
- **Result recovery**: guest agent or a second FAT disk, as in level 6.

If any piece of the answer file is wrong, Setup stops interactively and the run
is recorded as `BLOCKED`/`FAIL`, never as installed.

## 6. Evidence rules

- Status vocabulary is exactly **PASS / FAIL / BLOCKED / NOT TESTED**. No
  "probably", "looks like" or "partial". `BLOCKED` means the test could not be
  attempted; `NOT TESTED` means it was not attempted; `FAIL` means it was
  attempted and did not prove the level.
- **Screenshots must be genuine screendumps**: PNGs converted from QEMU
  monitor PPM output, with the timestamp in the file name matching
  `qemu-run.json`. No re-rendered, cropped, edited or generated images.
- **OCR is a classifier, not proof.** OCR text can be wrong or misread. Every
  OCR-based PASS must be attached with the PNG for human review, and OCR alone
  never proves installation or a desktop.
- **No desktop claim without OCR or human review** of a desktop screendump. A
  running VM, a heartbeat or a boot spinner proves nothing.
- **No numbers without JSON**: results tables are filled only from JSON
  reports of real runs, one per run, unedited.

## 7. Dispatching the workflows

Prerequisites: authenticated `gh`, `workflow_dispatch` workflows, and the
workflow file present in the repository. GitHub only triggers
`workflow_dispatch` through the API when the workflow exists on the default
branch (`origin/HEAD` is `winui-preview` here), so a 404 on dispatch means the
workflow must first reach the default branch.

### qemu-test.yml (exists today)

Inputs (all optional, defaults shown): `mode=boot`, `ram_mb=4096`,
`timeout_minutes=120`, `source=microsoft`, `artifact_name=''`, `run_id=''`.

```powershell
# Boot test with Microsoft's official ISO, 4 GB
gh workflow run qemu-test.yml --ref feather11-v0.3.1-cloud-testing `
  -f mode=boot -f ram_mb=4096 -f timeout_minutes=120 -f source=microsoft

# Install-intent test from a previously uploaded ISO artifact
gh workflow run qemu-test.yml --ref feather11-v0.3.1-cloud-testing `
  -f mode=install -f ram_mb=4096 -f timeout_minutes=180 `
  -f source=artifact -f artifact_name=<iso-artifact-name> -f run_id=<build-run-id>
```

In bash, replace the PowerShell backticks with `\`.

### qemu-install.yml (v0.3.1 unattended install)

```powershell
gh workflow run qemu-install.yml --ref feather11-v0.3.1-cloud-testing `
  -f ram_mb=4096 -f timeout_minutes=240 `
  -f source=artifact -f artifact_name=<iso-artifact-name> -f run_id=<build-run-id>
```

Note: as of this writing `qemu-install.yml` is not on this branch (verified
with `Get-ChildItem .github\workflows`), so this dispatch is unverified. When
the file exists, `gh workflow view qemu-install.yml` lists its real inputs;
unknown input names make `gh workflow run` fail instead of being guessed.

### Reading the run and the artifacts

```powershell
gh run list --workflow qemu-test.yml --limit 10
gh run view <run-id>                 # includes the step summary level table
gh run view <run-id> --log           # includes the cloud OCR text
gh run download <run-id> --name Feather11-v0.3.0-QEMU-boot-4096MB-4 --dir qemu-evidence
```

The artifact contains `qemu-run.json`, the PNG screendumps and the logs.
Inspect the report instead of trusting the summary:

```powershell
$report = Get-Content qemu-evidence\qemu-run.json -Raw | ConvertFrom-Json
$report.accelerator
$report.firmware
$report.guest
$report.levels
```

Artifacts are retained 30 days by the QEMU workflow. OCR a downloaded PNG
locally with `tesseract shot-....png stdout` if the cloud OCR output is not
enough.

## 8. Known limits

- **No GPU host**: QEMU uses `std` VGA. No gaming, FPS, anti-cheat or GPU
  driver testing is possible.
- **No long-lived runner**: every run is ephemeral, capped at 6 hours, and
  loses state; artifacts expire. Measurement comparisons must run stock and
  Feather11 in the same job, because VM-TESTING.md requires the same host.
- **QEMU TCG/WHPX performance**: TCG may never get past the boot spinner;
  WHPX is fast but still a VM, so CPU and boot-time numbers are only
  comparable within the same VM configuration, never against real hardware.
- **2/3 GB are below Microsoft's documented minimum** (4 GB, VMs included).
  Failures at 2/3 GB are expected data for the Low-RAM story, not bugs, and
  must not be presented as a supported configuration.
