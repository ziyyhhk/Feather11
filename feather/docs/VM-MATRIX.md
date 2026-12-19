# Feather11 Hyper-V VM matrix

Host-side harness for booting a Feather11 ISO in Hyper-V at several memory
sizes and collecting screenshot and state evidence. It complements the manual
measurement procedure in [VM-TESTING.md](VM-TESTING.md): VM-TESTING.md defines
what a valid measurement is, VM-MATRIX.md describes how to automate the VM
churn around it and what evidence ends up on disk.

The two scripts are
[`feather/scripts/Invoke-FeatherVmMatrix.ps1`](../scripts/Invoke-FeatherVmMatrix.ps1)
and
[`feather/scripts/Get-FeatherVmScreenshot.ps1`](../scripts/Get-FeatherVmScreenshot.ps1).

> These scripts were written but **not executed** in the development
> environment. No VM was created or booted, and there are no matrix results.
> See [Not executed in this environment](#not-executed-in-this-environment).

## What the harness does and does not do

For each memory configuration it:

1. creates a Generation 2 Hyper-V VM named `Feather11-<N>GB-<id>` with a 64 GB
   dynamic VHDX, exactly `N` GB of static memory (dynamic memory disabled),
   4 vCPU, Secure Boot with the Microsoft Windows template and the ISO on a DVD
   drive as first boot device,
2. starts the VM,
3. every `ScreenshotIntervalSeconds` (default 120 s) captures a console PNG and
   records VM state, heartbeat, uptime, CPU and assigned/demand memory,
4. optionally runs `Measure-FeatherVM.ps1` inside the guest over PowerShell
   Direct and copies the JSON report back,
5. stops and removes the VM and VHDX it created (unless `-KeepVms`).

It deliberately does **not**:

- install Windows unattended or drive the setup UI,
- analyze screenshots or claim that a desktop was reached,
- claim a boot success just because the VM process is running,
- fill any results table.

Everything it cannot observe is written as `NOT TESTED` in `vm-matrix.json`.

## Prerequisites

| Requirement | Details |
| --- | --- |
| Windows with Hyper-V | Windows 10/11 Pro/Enterprise or Windows Server with the Hyper-V role enabled. The `vmms` service must run. If the host is itself a VM, nested virtualization must be enabled. |
| Elevated PowerShell | Windows PowerShell 5.1 or later, "Run as Administrator". Both scripts need the Hyper-V WMI namespace. |
| Free disk | At least 70 GB on the `-WorkRoot` drive (a 64 GB dynamic VHDX plus ISO and screenshots); 120 GB is comfortable. The script warns below 70 GB. |
| Host RAM | Enough free RAM for the largest configuration: 8 GB config on a 16 GB host, 4 GB config on an 8 GB host. |
| ISO | A Feather11 (or Tiny11 baseline) ISO built elsewhere. The scripts never download ISOs. |
| Guest credentials (optional) | A local administrator account in the guest for PowerShell Direct. For a Microsoft account use `MicrosoftAccount\<address>`. |
| Display | None needed; screenshots are captured through the Hyper-V WMI thumbnail API, not a console window. `vmconnect.exe` is only useful for watching or interacting manually. |

`Measure-FeatherVM.ps1` expects 4 vCPU, 64 GB disk and English performance
counter names; the matrix creates 4 vCPU and a 64 GB disk for that reason.

## How to run

From an elevated PowerShell at the repository root:

```powershell
# Default matrix: 2, 3, 4 and 8 GB
.\feather\scripts\Invoke-FeatherVmMatrix.ps1 `
  -IsoPath D:\ISOs\Feather11-LowRAM.iso `
  -WorkRoot D:\VM-Matrix
```

```powershell
# One configuration with guest credentials for the Measure-FeatherVM run
.\feather\scripts\Invoke-FeatherVmMatrix.ps1 `
  -IsoPath D:\ISOs\Feather11-LowRAM.iso `
  -Configurations '4' `
  -GuestUser Administrator -GuestPassword 'secret' `
  -WorkRoot D:\VM-Matrix
```

```powershell
# Keep the VMs for manual inspection, replace an existing work root
.\feather\scripts\Invoke-FeatherVmMatrix.ps1 `
  -IsoPath D:\ISOs\Feather11-LowRAM.iso `
  -WorkRoot D:\VM-Matrix -KeepVms -Force
```

Single screenshot of a running VM, without the matrix:

```powershell
.\feather\scripts\Get-FeatherVmScreenshot.ps1 `
  -VMName Feather11-4GB-1a2b3c4d -OutputPath .\console.png
# Larger, more readable capture (slower conversion):
.\feather\scripts\Get-FeatherVmScreenshot.ps1 `
  -VMName Feather11-4GB-1a2b3c4d -OutputPath .\console-1024.png -Width 1024 -Height 768
```

### Parameters of Invoke-FeatherVmMatrix.ps1

| Parameter | Default | Meaning |
| --- | --- | --- |
| `-IsoPath` | required | ISO to boot. |
| `-Configurations` | `'2,3,4,8'` | Comma-separated memory sizes in GB, deduplicated, 1-128 allowed. |
| `-WorkRoot` | `%USERPROFILE%\Feather11-VM-Matrix` | Evidence root; one subfolder per configuration. |
| `-ScreenshotIntervalSeconds` | `120` | Delay between screenshot/state samples. |
| `-TestTimeoutMinutes` | `90` | Wall-clock limit per configuration; also bounds the guest measurement. |
| `-GuestUser` / `-GuestPassword` | none | Optional PowerShell Direct credentials. |
| `-KeepVms` | off | Keep the created VM and VHDX instead of removing them. |
| `-Force` | off | Delete and recreate an existing `<WorkRoot>\<N>GB` folder. |

Configurations run one after another; each one can run up to
`TestTimeoutMinutes`, so the default matrix can take several hours.

## What is captured

```text
<WorkRoot>\
  2GB\
    screenshots\shot-0001-<timestamp>.png
    vm-matrix.json
    measure-<runid>.json          (only when the guest measurement completed)
  3GB\ ...
  4GB\ ...
  8GB\ ...
```

`vm-matrix.json` is written after every sample, so evidence survives an
interruption. Main sections:

| Section | Content |
| --- | --- |
| `tool`, `runId`, `startedAt`, `finishedAt` | Identity and timing. |
| `host` | Computer name, Hyper-V version, CPU count, RAM, free space, PowerShell version. |
| `iso` | Path, size, last write time, SHA-256. |
| `vmSettings` | Generation, vCPU, memory GB and bytes, dynamic memory flag, VHDX path/type/size, Secure Boot template, checkpoint setting, ISO path, network switch. |
| `samples` | One entry per interval: timestamp, VM state and status, heartbeat, uptime, CPU %, assigned and demanded memory MB, screenshot path or capture error. |
| `screenshots` | Timestamp, path, size in bytes, 320x240. |
| `powerShellDirect` | Probe result, guest computer name, measurement status, report path, guest-reported RAM and whether it matches the configuration. |
| `observations` | `vmStarted`, last VM state, heartbeat seen, screenshot count, and explicit `NOT CLAIMED` / `NOT TESTED` markers for boot success, OOBE, desktop and boot time. |
| `notTested` | Reasons a stage was not verified. |
| `errors`, `cleanup` | Setup errors and the cleanup result. |

A heartbeat of `OK` only means the guest's integration services answered. It
does not prove that Windows reached a desktop. The screenshots are raw
evidence for a human to review.

## The 2/3/4/8 GB matrix

| Config | Intent | Expectation |
| --- | --- | --- |
| 2 GB | Low-RAM stress below the Windows 11 minimum | May never finish setup or may fail to boot. A failure here is a recorded result, not a script bug. |
| 3 GB | Low-RAM profile at the edge | May boot but crawl, page heavily or fail during setup. |
| 4 GB | Official Windows 11 minimum; VM-TESTING.md default comparison | The reference configuration for the Balanced and Low-RAM profiles. |
| 8 GB | VM-TESTING.md second comparison point | Shows whether the advantage survives with headroom. |

Each configuration is a separate VM and a separate JSON file. Do not compare
numbers across configurations; compare Tiny11 and Feather11 at the same
configuration, on the same host, as described in VM-TESTING.md.

## Expected screenshots

The harness captures whatever the console shows, in order. A healthy full run
that a human drives through setup and OOBE would eventually contain:

| Stage | What the PNG should show | What it proves |
| --- | --- | --- |
| Boot | Hyper-V logo, Windows boot spinner, setup loading | The ISO booted, nothing more. |
| Setup UI | Language, "Install now", edition and disk selection | Setup is interactive. |
| OOBE | Region, account, privacy screens | OOBE was reached. |
| Desktop | First desktop after sign-in | A desktop was reached (human-verified from the image). |
| Task Manager, Memory | Performance tab, memory in use/available/committed | Matches the `Measure-FeatherVM.ps1` numbers. |
| Task Manager, Processes | Process list | Matches the process count. |
| Explorer | This PC / C: properties | Disk and footprint sanity check. |
| Settings | System > About, Apps > Installed apps | Edition, build and installed footprint. |

Caveats:

- The script does not interact with the VM. Without an operator or an
  unattended install, it will stop at the first interactive setup screen and
  all later stages remain `NOT TESTED`.
- At 320x240 the console text is small. For readable Task Manager and Settings
  captures, call `Get-FeatherVmScreenshot.ps1` manually with
  `-Width 1024 -Height 768` (slower, pure PowerShell conversion).
- Do not interact with the VM during the `Measure-FeatherVM.ps1` window; that
  invalidates the measurement, exactly as VM-TESTING.md warns.

## PowerShell Direct measurement

When `-GuestUser`/`-GuestPassword` are supplied and the guest heartbeat is
`OK`, the matrix probes PowerShell Direct. On success it copies
`Measure-FeatherVM.ps1` into `C:\VM` in the guest, runs it as a background job
on the host (so screenshots continue), and copies the JSON report back to
`<WorkRoot>\<N>GB\measure-<runid>.json`.

- The measurement uses the script defaults: 10 minutes warmup plus 10 minutes
  sampling. `TestTimeoutMinutes` must cover boot plus that window, or the
  measurement is stopped as `timed out`.
- `ramMatchesConfiguration` cross-checks the guest-reported RAM against the
  configured `N` GB (128 MB tolerance).
- If the guest never answers (not booted, no WinRM, wrong credentials), the
  status stays `NOT TESTED`/failed with the last probe error in the JSON. No
  report is invented.

## Cleanup and safety

- The script only stops and removes VMs whose generated name starts with
  `Feather11-`, and only VHDX files it created inside the configuration folder
  (checked again at deletion time).
- Cleanup runs in a `finally` block, so it also happens when the run fails.
- `-KeepVms` keeps both the VM and the VHDX and records their paths. The VM is
  left in whatever state it was (usually running), so stop it yourself when
  you are done inspecting it.
- `-Force` deletes the whole `<WorkRoot>\<N>GB` folder. Do not combine it with
  VMs kept from an earlier run, or those VMs are orphaned.
- If a run is killed hard, leftovers may remain. Inspect before removing:

```powershell
Get-VM -Name 'Feather11-*' | Select-Object Name, State, Path
# Only after confirming the list is from your run:
Get-VM -Name 'Feather11-*' | Stop-VM -TurnOff -Force
Get-VM -Name 'Feather11-*' | Remove-VM -Force
```

## Attaching a self-hosted GitHub runner

GitHub-hosted runners cannot boot an interactive Windows desktop VM with
nested virtualization, so the matrix only makes sense on a self-hosted
Windows machine with Hyper-V.

1. On the host, open the repository on GitHub: **Settings > Actions >
   Runners > New self-hosted runner**, choose Windows x64 and follow the
   download/`config.cmd` instructions.
2. Give the runner labels such as `hyperv` and `vm-matrix`
   (`config.cmd --labels hyperv,vm-matrix`); the default `self-hosted`,
   `Windows` and `X64` labels are added automatically.
3. Run it as a service under an account that is a local administrator (or
   install interactively for a first test). The account needs Hyper-V
   permissions, the ISO and the work root.
4. Keep the ISO on the runner machine and pass its path to the workflow.

Minimal workflow (`.github/workflows/vm-matrix.yml`):

```yaml
name: Feather11 VM matrix
on:
  workflow_dispatch:
    inputs:
      iso_path:
        description: Path to the Feather11 ISO on the runner
        required: true
jobs:
  vm-matrix:
    runs-on: [self-hosted, windows, hyperv]
    timeout-minutes: 480
    steps:
      - uses: actions/checkout@v4
      - name: Run the VM matrix
        shell: powershell
        run: |
          .\feather\scripts\Invoke-FeatherVmMatrix.ps1 -IsoPath '${{ inputs.iso_path }}' -WorkRoot D:\VM-Matrix -Force
      - name: Upload evidence
        if: always()
        uses: actions/upload-artifact@v4
        with:
          name: vm-matrix-evidence
          path: D:\VM-Matrix
          if-no-files-found: warn
```

Artifacts contain host names and user names. Sanitize copies before publishing;
keep the originals, as VM-TESTING.md notes.

## Reading the evidence honestly

- `NOT TESTED` is a real answer. A blank cell means "not measured", never
  zero, and a running VM is not a booted Windows.
- Only copy numbers into a results table when they come from a JSON report of
  a real run, per VM-TESTING.md.
- Review screenshots by hand: a desktop image is evidence a desktop appeared,
  a spinner is not.
- A failed 2 GB or 3 GB configuration is expected data for the Low-RAM story,
  not something to hide or retry until it looks good.

## Troubleshooting

| Symptom | Likely cause and fix |
| --- | --- |
| `Hyper-V PowerShell module was not found` | Hyper-V feature not installed. Enable it and reboot. |
| `hypervisor is not running` | Virtualization disabled in firmware, or nested virtualization missing inside a VM. |
| `Msvm_VirtualSystemManagementService was not found` | `vmms` not running or not elevated. |
| `Set-VMFirmware ... SecureBootTemplate` error | Older Hyper-V builds use a different template name; set Secure Boot in Hyper-V Manager once and re-run. |
| Windows 11 setup shows "This PC can't run Windows 11" | TPM/CPU check not bypassed by the image. Stop the VM, then enable a vTPM: `Set-VMKeyProtector -VMName <vm> -NewLocalKeyProtector; Enable-VMTPM -VMName <vm>`. |
| PowerShell Direct probe fails | Guest not booted, not a supported Windows, wrong credentials, or WinRM unavailable. The last error is stored in `vm-matrix.json`. |
| Blank or black screenshots | VM off, or the guest has not initialized its display yet. Check the sample's `vmState` and `screenshotError`. |
| 2 GB / 3 GB never reach the desktop | Expected possibility; the timeout and JSON record it. |
| Disk full | Dynamic VHDX grows as the guest writes. Free space or reduce `-Configurations`. |

## Not executed in this environment

These scripts and this document were created on a development machine that
must not run a multi-GB VM. **No VM was created, booted or measured, and no
screenshots or reports exist.** The only verification performed here was a
PowerShell parser check of both scripts, an ASCII check and an isolated unit
test of the RGB565-to-PNG conversion on a synthetic 2x2 image. Treat the first
run on a real Hyper-V host as a shakedown: start with `-Configurations '4'`
and no guest credentials, inspect `vm-matrix.json`, then run the full matrix.
