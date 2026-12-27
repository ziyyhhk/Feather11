# Feather11 QEMU testing

QEMU-based Windows 11 VM testing for Feather11 idle RAM / CPU / boot measurement.

## Why this exists

GitHub-hosted runners (`windows-2025`, `ubuntu-latest`) are ephemeral cloud VMs that **do not expose nested virtualization / KVM to jobs**, so they cannot boot a Windows 11 guest under QEMU/KVM and cannot produce the idle RAM, idle CPU and boot-time numbers described in [`feather/docs/VM-TESTING.md`][VM-TESTING].

This workflow therefore runs on a **self-hosted runner** that you control and that has nested virtualization enabled (for example an Azure VM, an AWS EC2 instance, or an on-prem host). CI never fills the VM-TESTING.md results table from GitHub-hosted runners; those numbers still require the manual procedure.

[VM-TESTING]: VM-TESTING.md

## Supported VM configuration

Fixed settings, identical to [`feather/docs/VM-TESTING.md`][VM-TESTING] section 3:

| Setting | QEMU value |
| --- | --- |
| Firmware | UEFI via OVMF (Secure Boot attempted; TPM 2.0 emulated via swtpm) |
| vCPU | 4 (`-smp 4`) |
| RAM | 4096 MB fixed (`-m 4096`, no ballooning/dynamic memory) |
| Disk | 64 GB qcow2 (`qemu-img create -f qcow2 64G`) |
| Network | QEMU user-mode NAT; WinRM forwarded `host:5985 -> guest:5985` |
| Display | headless (`-vga none -nographic`) |
| Guest tools | None (no QEMU guest agent, no VirtIO guest tools installed) |
| Firmware variables | Writable OVMF_VARS copy (Secure Boot state persists across reboots) |

Windows 11 hardware requirements (TPM 2.0 + Secure Boot + UEFI) are satisfied by emulating TPM 2.0 with swtpm and booting OVMF. If Secure Boot cannot be enabled on your runner, the Windows 11 installer may block with the hardware-requirements screen; see Limitations below.

## Workflow (`.github/workflows/qemu-test.yml`)

Triggers:
- `workflow_run` on `Feather11 Build` completing — consumes the ISO produced by the build.
- `workflow_dispatch` with optional `build_run_number`.

The build workflow only publishes its ISO when run with `keep_iso: true`, so the build that feeds this test must use that opt-in. The workflow:

1. Resolves the build run number (from the `workflow_run` event, the dispatch input, or the latest successful `build.yml` run).
2. Downloads the `Feather11-iso-<run>` artifact (built ISO).
3. Checks/installs QEMU, KVM access, OVMF, swtpm, dosfstools/mtools and PowerShell Core on the self-hosted runner.
4. Builds an unattend floppy image from `feather/config/qemu-test-autounattend.xml` and a 64 GB qcow2 disk.
5. Boots the Windows 11 VM unattended (UEFI/OVMF, swtpm TPM, 4 vCPU, 4 GB RAM, 64 GB disk, WinRM port forward).
6. Polls WinRM until the guest is responsive — that is the automated boot-time proxy.
7. Copies `feather/scripts/Measure-FeatherVM.ps1` into the guest, launches it detached (`-WarmupSeconds 600 -SampleSeconds 600`), and polls for the JSON report.
8. Reads the guest report, the Windows boot-performance event (event 100), and writes a combined JSON report plus step summary.
9. Uploads `Feather11-qemu-report-<run>` as an artifact (14-day retention).
10. Stops QEMU/swtpm and cleans the working disk (always).

## What is measured

| Metric | Source |
| --- | --- |
| Idle RAM (available / committed / standby) | `Measure-FeatherVM.ps1` sampled inside the guest (10 min warmup + 10 min sampling, 5 s interval) |
| Idle CPU average / max | Same guest sample window |
| Boot time proxy | QEMU start → first WinRM connection (host-side) |
| OS-reported boot | Windows event `Microsoft-Windows-Diagnostics-Performance/Operational` ID 100 (`BootTime` / `MainPathBootTime`), read via WinRM |
| Processes / services / startup / footprint / pagefile / hiberfile | Same guest report |

The guest report is the exact schema produced by `Measure-FeatherVM.ps1` (see that script and `VM-TESTING.md` section 8 for metric definitions).

## Expected results format

The uploaded artifact `Feather11-qemu-report-<run>/feather11-qemu-report.json` contains:

```json
{
  "schemaVersion": 1,
  "tool": { "name": "Feather11 QEMU Test", "version": "1.0.0" },
  "timestamp": "2026-...Z",
  "sourceIso": "/.../Feather11.iso",
  "sourceIsoSha256": "...",
  "vm": {
    "firmware": "UEFI (OVMF)", "secureBoot": true, "tpm": "emulated TPM 2.0 (swtpm)",
    "vcpu": 4, "ramMB": 4096, "diskGB": 64,
    "network": "QEMU user NAT + WinRM port forward 5985", "guestTools": false
  },
  "boot": {
    "timeToWinrmSeconds": 245.3,
    "mainPathBootTimeMs": 42000,
    "mainPathBootTimeSeconds": 42,
    "bootEventMessage": "..."
  },
  "guest": { ... full Measure-FeatherVM.ps1 JSON report ... },
  "parameters": { "warmupSeconds": 600, "sampleSeconds": 600, "imageIndex": 1 }
}
```

The step summary prints idle RAM/CPU and boot time.

## Limitations

- **GitHub-hosted runners cannot run this.** They lack nested virtualization/KVM access, so a Windows 11 QEMU/KVM guest cannot boot. The workflow explicitly targets `self-hosted` runners.
- **No Windows Update settling.** `VM-TESTING.md` requires settling (Windows Update + reboots + idle) before measuring. CI does a fresh-install measurement instead, so idle RAM/CPU from this workflow are **not directly comparable** to the VM-TESTING.md results table. Use a long-lived self-hosted runner and run the manual settling steps if you need comparable numbers.
- **Boot time is a proxy.** CI measures QEMU-start → WinRM-responsive plus the OS boot event, not a manual stopwatch to the desktop. Treat it as a relative signal, not an absolute replacement for `VM-TESTING.md` section 7.
- **English counter names required.** `Measure-FeatherVM.ps1` fails cleanly on non-English images. The unattend installs en-US.
- **TPM/Secure Boot.** Windows 11 setup may refuse to install without TPM 2.0 + Secure Boot. The workflow emulates TPM via swtpm and attempts Secure Boot via OVMF secboot; if your OVMF build lacks Secure Boot, the installer can stall at the requirements screen.
- **Test-only password.** The unattend uses a fixed local Administrator password (`Feather11QemuTest!Pass`) and autologon. This is a throwaway test VM; do not use these settings for production images.

## Alternatives to GitHub-hosted runners

| Option | How | Notes |
| --- | --- | --- |
| Self-hosted runner (on-prem) | Register a bare-metal or virtualized host with KVM + QEMU + OVMF + pwsh; label it `qemu` | Full control; nested virt depends on host CPU/hypervisor. |
| Azure VM | Create a VM (e.g. Dsv4/Esv4), enable nested virtualization, install KVM/QEMU/pwsh, register as self-hosted runner | Azure supports nested virt on many VM sizes; nested Hyper-V/QEMU guests work. |
| AWS EC2 | Use an instance type that supports nested virtualization (most C5/M5/R5 etc.), enable `NestedVirtualization`, install KVM/QEMU/pwsh, register as self-hosted runner | Requires a host that permits nested virt; IAM/launch-template setting. |
| Proxmox / libvirt lab | QEMU/KVM host registered as self-hosted runner or run the workflow manually there | Good for the 8192 MB / Low-RAM comparisons. |

## How to run locally (self-hosted runner)

```bash
# on the runner host
sudo apt-get install -y qemu-system-x86 qemu-utils dosfstools mtools swtpm ovmf powershell
sudo usermod -aG kvm $USER   # then re-log / restart runner
# run the workflow manually from GitHub (workflow_dispatch, pass build_run_number)
# or let workflow_run trigger it after a Feather11 Build with keep_iso=true
```

The runner must be able to read/write `/dev/kvm` and must have PowerShell Core (`pwsh`) on PATH for the orchestration script.
