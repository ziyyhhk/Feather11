# Feather11 VM testing and measurement

> For automated Hyper-V runs, console screenshots and the 2/3/4/8 GB matrix,
> see `VM-MATRIX.md`. This document is the manual procedure and the
> measurement definitions.

This is the external, manual procedure for measuring Feather11 against a
Tiny11 baseline in a Windows 11 virtual machine. GitHub Actions cannot provide a
reliable interactive Windows desktop VM with nested virtualization, so CI never
produces these numbers (see [NOT TESTED in GitHub Actions](#not-tested-in-github-actions)).

Rules:

- A number appears in a results table only when it was copied from a JSON report
  produced by a real run of this procedure on the recorded VM.
- Never estimate, interpolate, carry over a value from another machine, or fill
  a cell from memory.
- Change one thing at a time. The Tiny11 baseline and Feather11 must use the
  same source ISO, edition, hypervisor, VM settings, settling steps and script.

The measurement script is
[`feather/scripts/Measure-FeatherVM.ps1`](../scripts/Measure-FeatherVM.ps1).

## What is measured

| Measurement | How |
| --- | --- |
| Idle memory: available, committed, standby/cache | `Get-Counter` memory counters plus `Win32_PerfRawData_PerfOS_Memory`, sampled every 5 s for 10 min |
| Average and maximum CPU | `\Processor(_Total)\% Processor Time` over the same 10 min window |
| Boot time | Stopwatch on a full restart, median of 3, cross-checked with the Windows boot performance event |
| Running processes | `Get-Process` count per sample |
| Running services | `Get-Service` entries with status Running |
| Startup entries | Run/RunOnce keys, StartupApproved state and Startup folders |
| Installed footprint | Used bytes on C: from `Win32_LogicalDisk` |
| Pagefile and hiberfile | `Win32_PageFileUsage`, size of `C:\hiberfil.sys` |

## 1. Record the host

Fill this in before the first run. Both images must be measured on the same host.

| Field | Value |
| --- | --- |
| Host CPU | |
| Host RAM | |
| Host storage (VM disk location, SSD or HDD) | |
| Hypervisor and exact version | |
| Host power plan and whether on battery | |
| Other load on the host | |

Run the two images on the same day when possible and interleave the runs
(Tiny11, Feather11, Tiny11, Feather11) to reduce drift from host updates or load.

## 2. Build identical media

1. Use one official Windows 11 ISO for everything. Record the edition,
   language, architecture, build and SHA-256. Windows 11 Pro x64 English is the
   default test target.
2. Build the Tiny11 baseline ISO with the Tiny11 preset of the same builder
   version.
3. Build the Feather11 ISO with the same builder version and the Feather11
   profile you want to test: Balanced or Low-RAM
   ([option specification](../config/feather-options.md)).
4. Record the SHA-256 of every produced ISO. Different source builds or app
   versions invalidate the comparison.

## 3. Create the VM

Fixed settings, identical for both images:

| Setting | Required value |
| --- | --- |
| Firmware | UEFI (Hyper-V Generation 2, VMware UEFI, VirtualBox EFI) |
| vCPU | 4, fixed |
| RAM | 4096 MB fixed, no dynamic memory. Repeat the whole comparison at 8192 MB |
| Disk | 64 GB virtual disk (VHDX/VDI/VMDK), fixed size preferred |
| Network | One adapter, NAT or Default Switch, connected but idle during measurement |
| Display | Default 1024x768, single monitor |
| Guest tools | None beyond inbox drivers. Do not install VMware Tools or VirtualBox Guest Additions |
| Checkpoints | None taken during the measurement window |
| Secure Boot | Same state for both images |

Hyper-V example (run on the host, paths are examples):

```powershell
New-VHD -Path D:\VMs\feather11-balanced\disk.vhdx -SizeBytes 64GB -Fixed
New-VM -Name feather11-balanced -Generation 2 -MemoryStartupBytes 4GB `
  -VHDPath D:\VMs\feather11-balanced\disk.vhdx -SwitchName 'Default Switch'
Set-VMProcessor -VMName feather11-balanced -Count 4
Set-VMMemory -VMName feather11-balanced -DynamicMemoryEnabled $false
Set-VM -Name feather11-balanced -CheckpointType Disabled
Add-VMDvdDrive -VMName feather11-balanced -Path D:\ISOs\Feather11-Balanced.iso
$dvd = Get-VMDvdDrive -VMName feather11-balanced
Set-VMFirmware -VMName feather11-balanced -FirstBootDevice $dvd
```

For the 8192 MB comparison, create a second set of VMs with
`Set-VMMemory -StartupBytes 8GB` (or set memory to 8192 MB in the GUI) and keep
every other setting identical.

VMware Workstation equivalent: UEFI firmware, 4 processors, 4096 MB (memory
not hot-addable during the run), 64 GB NVMe or SCSI disk, NAT, no snapshots
during measurement, no VMware Tools installation.

VirtualBox equivalent: EFI enabled, 4 CPUs, 4096 MB, 64 GB VDI, NAT, VMSVGA,
no Guest Additions installation.

Do not compare numbers across hypervisors. The Tiny11 and Feather11 runs must
use the same hypervisor.

## 4. Install both images

1. Attach the ISO and boot the VM.
2. Install Windows 11 Pro (or the edition you recorded), using the whole disk.
3. Complete OOBE with a local account only (no Microsoft account), same
   account name for both images, no extra apps, no OneDrive sign-in.
4. Keep the default power plan and display settings. Do not remove apps, do not
   run "debloat" tools, do not change services manually.
5. Do not install any software that is not part of the image, with the single
   exception of the measurement script itself.

## 5. Settle after install

Run these steps identically for the Tiny11 baseline and Feather11:

1. Connect the network and let Windows Update install everything it offers,
   restarting as often as it asks, until a check reports no updates.
2. Reboot twice more (`shutdown /r /t 0` each time) and sign in again.
3. Leave the VM untouched for at least 10 minutes so maintenance, Defender and
   indexing can finish.
4. Confirm idle: CPU under about 2 % for 2 minutes in Task Manager, no disk
   activity, no pending updates. Do not open task manager right before the run;
   close it again.
5. Keep the console session connected and signed in. Do not lock the screen,
   do not use RDP, and leave the vmconnect window open without interacting with
   it during the run.

## 6. Measure for 10 minutes

Copy the script into the guest, for example through a small transfer VHDX, an
SMB share or an attached ISO. Do not install guest tools just to copy a file.

Run it elevated in the guest:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File C:\VM\Measure-FeatherVM.ps1 `
  -WarmupSeconds 600 -SampleSeconds 600 -IntervalSeconds 5 `
  -OutputPath C:\VM\feather11-balanced-4096-run1.json
```

The defaults are exactly this: 10 minutes of forced warmup, then 10 minutes of
sampling every 5 seconds. The warmup is in addition to the settling in step 5,
so plan about 25 minutes per run.

Do not touch the VM while it runs. When it finishes:

- Copy the JSON out of the guest.
- Repeat the run after a reboot (run 2) and keep both reports.
- Use the same file naming for every run:
  `tiny11-4096-run1.json`, `feather11-balanced-4096-run1.json`,
  `feather11-lowram-4096-run1.json`, and `-8192-` for the comparison.

The script fails cleanly instead of writing a partial report if the performance
counters are unavailable. It requires English counter names; a localized image
is not supported.

## 7. Boot time method

Boot time is measured separately because it cannot be sampled from a running
script:

1. From the idle desktop, run `shutdown /r /t 0` (a restart is a full boot even
   when fast startup is enabled; a power-on boot is not).
2. Start the stopwatch when you press Enter to trigger the restart.
3. Stop at two points: the sign-in screen, and the first usable desktop after
   signing in. Record both, in seconds.
4. Repeat 3 times per image and report the median of each.

Cross-check with the Windows boot event (read-only):

```powershell
Get-WinEvent -LogName 'Microsoft-Windows-Diagnostics-Performance/Operational' |
  Where-Object Id -eq 100 | Select-Object -First 1 -ExpandProperty Message
```

The event reports BootTime and MainPathBootTime in milliseconds. If the log is
empty, record that and keep the stopwatch numbers only. Do not compare a
"power on" cold boot with a restart, and do not compare boots that went through
a checkpoint restore or a saved state.

## 8. Metric definitions

- **Available memory (MB)** is physical RAM the system can hand out right now.
  It includes free pages plus standby/cache pages that can be repurposed.
- **Committed memory (MB)** is the commit charge: memory promised to processes
  and the kernel, backed by RAM or the pagefile. It can exceed installed RAM and
  is not the same thing as "RAM in use".
- **Standby/cache memory (MB)** is cached file data kept in the standby lists.
  It counts as available. A low available number with a large standby number is
  mostly cache, not memory pressure.
- Read all three together. A real improvement shows up as lower committed
  memory, lower active working set or lower CPU, not just as more cache.

Process count comes from `Get-Process` and includes system processes. Service
count includes running Win32 services only, not drivers. Startup count includes
Run/RunOnce values and Startup folder items, with enabled state from
StartupApproved when present.

Installed footprint is used bytes on C: after settling. It includes the
pagefile and hiberfile, so compare only images with the same RAM setting and
the same hibernation state.

## 9. Results table template

Fill empty cells only with values copied from the JSON reports. Use the average
(or the median for boot time) of the two runs, and note any run-to-run spread
in Notes. Never invent a measurement.

### Run record

| Field | Value |
| --- | --- |
| Date and host | |
| Hypervisor and version | |
| VM RAM setting | 4096 MB or 8192 MB |
| Feather11 profile | Balanced or Low-RAM |
| Source ISO build and SHA-256 | |
| Tiny11 ISO SHA-256 | |
| Feather11 ISO SHA-256 | |
| Builder app version | |
| Measure-FeatherVM.ps1 version and report files | |

### 4096 MB: Tiny11 baseline vs Feather11

| Metric | Tiny11 baseline | Feather11 | Notes |
| --- | --- | --- | --- |
| Available memory at idle (MB) | | | |
| Committed memory at idle (MB) | | | |
| Standby/cache memory (MB) | | | |
| CPU average, 10 min (%) | | | |
| CPU maximum, 10 min (%) | | | |
| Boot time, median of 3 (s) | | | |
| Running processes | | | |
| Running services | | | |
| Startup entries, total | | | |
| Startup entries, enabled | | | |
| C: used after settling (GB) | | | |
| Pagefile allocated (MB) | | | |
| Pagefile peak usage (MB) | | | |
| Hiberfile (GB) | | | |

Duplicate the table for the Low-RAM profile and for the 8192 MB comparison. A
blank cell means "not measured", not "zero".

## NOT TESTED in GitHub Actions

GitHub Actions runs on ephemeral cloud VMs (`windows-2025` runners) and cannot
provide a reliable interactive Windows desktop VM with nested virtualization.
Specifically, CI cannot test or measure:

- Installing and booting a modified Windows 11 image through OOBE.
- Idle memory (available, committed, standby/cache) on a settled desktop.
- CPU average and maximum over a 10-minute idle window.
- Boot time from restart to desktop.
- Running processes, running services and startup entries of a real installed image.
- Installed footprint, pagefile usage and hiberfile size.
- Hyper-V Generation 2 or VMware/VirtualBox VM settings, dynamic memory and checkpoint control.
- The 8192 MB comparison or the Low-RAM profile under memory pressure.

CI runs the unit tests and the build/package checks only. It must never fill the
results table, and a green CI run does not mean Feather11 is faster or lighter.
Those claims require a filled table from real VM runs done with this procedure.

## 10. Reporting checklist

Attach or link:

- Every JSON report, one per run, unedited.
- ISO SHA-256 values and the builder version.
- The VM configuration record (Hyper-V settings, `.vmx` or `.vbox` file).
- Hypervisor version, host details and run order.
- Any deviation from this procedure (pending update, scan running, different RAM).

Sanitize hostnames and user names in copies before publishing, never in the
originals you keep.

Common mistakes that invalidate a run: measuring right after OOBE or during
Windows Update, different RAM or vCPU between the two images, dynamic memory
left enabled, guest tools installed in only one VM, different Windows builds,
restoring a checkpoint and calling it a boot, or reading "available" as "used".
