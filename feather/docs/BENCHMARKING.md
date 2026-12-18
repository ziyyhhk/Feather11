# Benchmarking Feather11

## What CI measures

`feather/scripts/Invoke-FeatherAudit.ps1` runs on a Windows runner after the ISO
is verified. It mounts the ISO read-only, applies the selected edition to a
scratch directory, and records:

| Field | Method |
| --- | --- |
| ISO bytes / SHA-256 | Direct file measurement and hash |
| Image edition, architecture, build | `dism /Get-WimInfo` |
| Installed footprint | NTFS volume `Used` delta around the DISM apply (hard links counted once) |
| Files / directories | Recursive enumeration after apply |
| Services by start type | Offline `SYSTEM` hive, current control set |
| Specific services | `WinDefend`, `wuauserv`, `DiagTrack`, `WSearch`, `SysMain`, `Audiosrv`, `Dhcp`, `WpnService`, `WinREAgent` |
| Policies | Actual offline registry values (`AllowTelemetry`, background apps, activity feed, clipboard, Delivery Optimization, web search, Edge, Copilot, Widgets, Defender, Update) |
| Packages / apps / capabilities / drivers / enabled features | DISM on the applied image; capability counts distinguish known vs installed |
| Startup entries | Machine and default-user Run keys plus Startup folders |
| Scheduled tasks | Total task files and how many contain `Enabled=false` |

The report is JSON and is uploaded as `benchmark.json` together with the build
summary. It never contains invented values.

### Why the installed footprint is a volume delta

`Get-PSDrive D` reports allocated bytes for the whole volume. Measuring used
space before and after applying the image counts each hard-linked WinSxS file
once, honors compression, and avoids the huge overcount you get by summing
every file's logical length. The number is still "applied image before first
boot": after the first boot Windows creates more files, so do not present it as
the final post-install size.

### Comparing against a baseline

The same script accepts any Windows ISO. To compare with stock Windows 11 or
Tiny11 under identical offline conditions:

```powershell
.\feather\scripts\Invoke-FeatherAudit.ps1 -IsoPath D:\media\baseline.iso -OutputPath D:\out\baseline.json -Index <index>
.\feather\scripts\Invoke-FeatherAudit.ps1 -IsoPath D:\media\Feather11.iso -OutputPath D:\out\feather.json -Index <index>
```

Compare `installed.appliedBytesByVolumeDelta`, `packages`, `services` and
`policies`. Check the report `status` first: a failed audit still writes a partial
report with the error message. Offline differences are real but do not prove runtime behavior.

## What CI cannot measure

GitHub-hosted runners cannot boot a nested Windows desktop reliably, so these
fields are **NOT TESTED** in CI:

- Idle RAM (available, committed, cached/standby)
- Idle CPU average/max over a sustained window
- Boot time
- First-boot OOBE, shell, audio, sleep/resume, application compatibility

To measure them, follow `VM-TESTING.md` and run `Measure-FeatherVM.ps1` inside
the guest. The report template in that document compares Tiny11 and Feather11
with identical VM settings (fixed 4 vCPU, fixed 4 GB RAM, 64 GB disk, no dynamic
memory).

### Interpreting the results

- Idle RAM must distinguish committed memory from standby/cache. Cached data
  is not memory pressure.
- CPU is an average over at least 10 minutes after maintenance settles, not a
  screenshot at 0%.
- Automatic-service count alone is not a score. Some automatic services are
  required (Defender, audio, DHCP, notifications).
- A lower process count is not automatically better: read the list.

## Rules

- No benchmarks are hard-coded or copied from another machine.
- A result is only reported for the environment that produced it.
- Failed measurements are reported as failures, not omitted.
