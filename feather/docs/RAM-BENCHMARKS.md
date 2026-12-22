# Feather11 RAM benchmarks

**Status: no RAM measurement has been produced yet.** This file defines the
measurement and records only real data. Every RAM cell is `NOT TESTED` until a
booted VM produces a report. No estimate is substituted.

## What is measured

| Metric | Meaning |
| --- | --- |
| Physical memory in use | Working sets and drivers currently backed by RAM |
| Available memory | Free + standby memory the system can hand out immediately |
| Committed memory | Private committed bytes backed by RAM or the pagefile |
| Commit limit | RAM + pagefile capacity; nearing it means paging |
| Memory compression | Compressed pages kept by the Memory Compression process |
| Standby / cache | Clean cached pages; reclaimable, not pressure |
| Paging activity | Pages read/written per second and hard faults |
| Top processes | Working set and private bytes per process |
| CPU average / peak | Sampled over a sustained window, not one instant |
| Boot time | VM start to first desktop, same method for every image |
| Launch latency | Time to open Explorer, Settings and a basic app |

Task Manager's single "in use" number is not a verdict. A system can show low
"in use" while thrashing on a full commit limit, and a system with a large
standby cache can look busy while being fast. The report keeps all of the
fields above separate.

## Method

1. Build the ISO in GitHub Actions (`build.yml`).
2. Install it in a Gen2 Hyper-V VM with fixed 4 vCPU, fixed RAM (2, 3, 4 or
   8 GB), 64 GB VHDX, UEFI and the same virtual display. No dynamic memory, no
   checkpoints during a run.
3. Install stock Windows 11 from the same Microsoft source and Feather11
   separately, with identical settings.
4. Let Windows Update and maintenance settle, reboot twice, then idle.
5. Run `feather/scripts/Measure-FeatherVM.ps1` (10-minute warmup, 10-minute
   sample) at the desktop, then during Explorer, Settings and a basic app.
6. Compare with `feather/tools/feather-memreport`.

The detailed procedure is in `VM-TESTING.md`; the Hyper-V automation is in
`VM-MATRIX.md`.

> **2 GB and 3 GB runs need test media with the upstream hardware-check
> bypass.** Microsoft documents 4 GB as the Windows 11 minimum (including VMs),
> so setup refuses 2/3 GB otherwise. `hardware-bypass` is not part of the shipped
> Feather recipes; use a clearly labelled test build for those runs.

## Results matrix

| Metric | Stock Windows 11 | Feather11 Balanced | Feather11 Ultra Low-RAM |
| --- | --- | --- | --- |
| Idle RAM after 5 min | NOT TESTED | NOT TESTED | NOT TESTED |
| Idle RAM after 10 min | NOT TESTED | NOT TESTED | NOT TESTED |
| Idle RAM after 15 min | NOT TESTED | NOT TESTED | NOT TESTED |
| Available RAM | NOT TESTED | NOT TESTED | NOT TESTED |
| Committed memory | NOT TESTED | NOT TESTED | NOT TESTED |
| Commit limit | NOT TESTED | NOT TESTED | NOT TESTED |
| Memory compression | NOT TESTED | NOT TESTED | NOT TESTED |
| Standby / cache | NOT TESTED | NOT TESTED | NOT TESTED |
| Paging activity | NOT TESTED | NOT TESTED | NOT TESTED |
| Idle CPU average / peak | NOT TESTED | NOT TESTED | NOT TESTED |
| Boot time | NOT TESTED | NOT TESTED | NOT TESTED |
| Startup processes | NOT TESTED | NOT TESTED | NOT TESTED |
| Background processes | NOT TESTED | NOT TESTED | NOT TESTED |
| Installed footprint | 14.84 GiB (offline apply) | 14.19 GiB (offline apply) | 14.04 GiB (offline apply) |
| Screenshots | NOT COLLECTED | NOT COLLECTED | NOT COLLECTED |

The matrix is repeated per RAM size (2, 3, 4 and 8 GB). A pass at 8 GB says
nothing about 2 GB.

## Offline measurements that do exist

These come from the v0.1.0 acceptance build (`feather/docs/ACCEPTANCE.md`) and
the source audit. They are real, but they are **not** RAM measurements:

| Metric | Microsoft source | Feather11 v0.1.0 |
| --- | --- | --- |
| Applied installed footprint | 14.84 GiB | 14.19 GiB |
| Provisioned apps | 47 | 32 |
| Automatic services | 81 | 79 |
| Services disabled | 15 | 17 |
| `DiagTrack` start type | 2 (automatic) | 4 (disabled) |
| Verified privacy policies | defaults | `AllowTelemetry=0`, activity feed 0, clipboard sync 0, Delivery Optimization peering 0, web search off, Edge background off |

## Reproducing

```powershell
# Inside the guest
.\feather\scripts\Measure-FeatherVM.ps1 -WarmupSeconds 600 -SampleSeconds 600 -OutputPath C:\vm\feather-4gb.json

# On any machine with both reports
feather-memreport compare stock-4gb.json feather-4gb.json
```

## Rules

- No number is copied from another machine, another RAM size or another image.
- A failed measurement is reported as failed, not omitted.
- 2 GB is experimental until a real run proves otherwise; Microsoft's
  documented minimum is 4 GB.
