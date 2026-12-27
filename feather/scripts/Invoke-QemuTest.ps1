#Requires -Version 5.1
<#
.SYNOPSIS
    Orchestrates a QEMU/KVM Windows 11 VM test for Feather11.

.DESCRIPTION
    Boot-time and idle measurement runner for feather/docs/QEMU-TESTING.md.

    The script:
      1. Creates a 64 GB qcow2 disk and an unattend floppy image.
      2. Starts swtpm (emulated TPM 2.0) and QEMU (OVMF UEFI, Secure Boot attempted,
         4 vCPU, 4096 MB RAM, WinRM forwarded host:5985 -> guest:5985).
      3. Polls WinRM until the guest is responsive (automated boot-time proxy).
      4. Copies Measure-FeatherVM.ps1 into the guest, launches it detached, and polls
         for the JSON report.
      5. Reads the guest report plus the Windows boot-performance event, writes a
         combined JSON report, and appends a step summary to $env:GITHUB_STEP_SUMMARY.
      6. Stops QEMU/swtpm and cleans the working disk in a finally block.

    Intended to run on a self-hosted GitHub Actions runner with KVM access, QEMU,
    OVMF, swtpm, dosfstools/mtools and PowerShell Core. GitHub-hosted runners cannot
    run this: they do not expose nested virtualization/KVM.

.PARAMETER IsoPath
    Path to the built Feather11 ISO.
.PARAMETER FloppyPath
    Path to the autounattend floppy image.
.PARAMETER Workdir
    Working directory for the qcow2 disk and QEMU/swtpm state.
.PARAMETER OutputPath
    Directory for the combined JSON report (default: ./qemu-test-out).
.PARAMETER AdminPassword
    Local Administrator password configured by the unattend file.
.PARAMETER Vcpu / RamMB / DiskGB
    VM sizing; mirrors feather/docs/VM-TESTING.md (4 vCPU, 4096 MB, 64 GB).
.PARAMETER ImageIndex
    Windows image index to install from the ISO.
.PARAMETER WarmupSeconds / SampleSeconds
    Passed through to Measure-FeatherVM.ps1.
.PARAMETER BootPollTimeoutMinutes / MeasurePollTimeoutMinutes
    Polling timeouts for boot and measurement completion.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$IsoPath,
    [Parameter(Mandatory=$true)][string]$FloppyPath,
    [Parameter(Mandatory=$true)][string]$Workdir,
    [string]$OutputPath,
    [string]$AdminPassword = 'Feather11QemuTest!Pass',
    [int]$Vcpu = 4,
    [int]$RamMB = 4096,
    [int]$DiskGB = 64,
    [int]$ImageIndex = 1,
    [int]$WarmupSeconds = 600,
    [int]$SampleSeconds = 600,
    [int]$BootPollTimeoutMinutes = 25,
    [int]$MeasurePollTimeoutMinutes = 50,
    [string]$QemuBinary = 'qemu-system-x86_64',
    [string]$QemuImgBinary = 'qemu-img',
    [string]$SwtpmBinary = 'swtpm'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptVersion = '1.0.0'
$schemaVersion = 1

if (-not $PSScriptRoot) { $PSScriptRoot = (Get-Item -Path '.').FullName }
$repositoryRoot = Resolve-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath '..\..')
$measureScript = Resolve-Path -Path (Join-Path -Path $repositoryRoot -ChildPath 'feather\scripts\Measure-FeatherVM.ps1')
if (-not (Test-Path -LiteralPath $measureScript)) { throw "Measure-FeatherVM.ps1 not found at $measureScript" }

if ([string]::IsNullOrWhiteSpace($OutputPath)) {
    $OutputPath = Join-Path -Path (Get-Location).Path -ChildPath 'qemu-test-out'
}
$outputDirectory = Resolve-Path -Path $OutputPath -ErrorAction SilentlyContinue
if (-not $outputDirectory) {
    $outputDirectory = New-Item -ItemType Directory -Path $OutputPath -Force
}
$outputDirectory = $outputDirectory.Path
$reportName = 'feather11-qemu-report.json'
$reportPath = Join-Path -Path $outputDirectory -ChildPath $reportName

New-Item -ItemType Directory -Path $Workdir -Force | Out-Null
$workdir = (Resolve-Path -Path $Workdir).Path

$diskPath   = Join-Path -Path $workdir -ChildPath 'disk.qcow2'
$pidFile    = Join-Path -Path $workdir -ChildPath 'qemu.pid'
$qemuLog    = Join-Path -Path $workdir -ChildPath 'qemu.log'
$monSock    = Join-Path -Path $workdir -ChildPath 'qemu-monitor.sock'
$tpmSock    = Join-Path -Path $workdir -ChildPath 'swtpm.sock'
$tpmDir     = Join-Path -Path $workdir -ChildPath 'swtpm-tpm'
$varsPath   = Join-Path -Path $workdir -ChildPath 'OVMF_VARS.fd'
$bootT0File = Join-Path -Path $workdir -ChildPath 'boot-t0.txt'
$bootT1File = Join-Path -Path $workdir -ChildPath 'boot-t1.txt'

# Helper: stop a process and its children best-effort.
function Stop-ProcessTree {
    param([int]$Id)
    try {
        Get-Process -Id $Id -ErrorAction Stop | Stop-Process -Force -ErrorAction SilentlyContinue
    } catch { }
}

# Cleanup QEMU and swtpm; always runs.
$cleanupDone = $false
function Global:Cleanup-QemuTest {
    param([string]$Workdir, [string]$PidFile, [switch]$SuppressErrors)
    if ($script:cleanupDone) { return }
    $script:cleanupDone = $true
    $ea = $ExecutionContext.SessionState.LanguageMode
    try {
        if (Test-Path -LiteralPath $PidFile -ErrorAction SilentlyContinue) {
            $pidText = Get-Content -LiteralPath $PidFile -ErrorAction SilentlyContinue | Select-Object -First 1
            $pidOut = 0
            $parsed = [int]::TryParse($pidText, [ref]$pidOut)
            if ($parsed -and $pidOut -gt 0) {
                Stop-ProcessTree -Id $pidOut
            }
            Remove-Item -LiteralPath $PidFile -Force -ErrorAction SilentlyContinue
        }
    } catch {
        if (-not $SuppressErrors) { Write-Warning "Failed to stop QEMU: $_" }
    }
    try {
        Get-Process -Name 'swtpm' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    } catch {
        if (-not $SuppressErrors) { Write-Warning "Failed to stop swtpm: $_" }
    }
    try {
        if (Test-Path -LiteralPath $Workdir -ErrorAction SilentlyContinue) {
            Remove-Item -LiteralPath $Workdir -Recurse -Force -ErrorAction SilentlyContinue
        }
    } catch {
        if (-not $SuppressErrors) { Write-Warning "Failed to remove workdir $Workdir: $_" }
    }
}

# Locate OVMF firmware. Prefer the Secure Boot capable binary when present.
function Find-OvmfFile {
    param([string]$Name)
    $candidates = @(
        "/usr/share/OVMF/$Name",
        "/usr/share/ovmf/$Name",
        "/usr/share/OVMF/x64/$Name",
        "/usr/share/ovmf/x64/$Name"
    )
    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath $c -ErrorAction SilentlyContinue) { return $c }
    }
    return $null
}

$code = Find-OvmfFile -Name 'OVMF_CODE.secboot.fd'
if (-not $code) { $code = Find-OvmfFile -Name 'OVMF_CODE.fd' }
if (-not $code) { throw 'OVMF firmware not found. Install the ovmf package (OVMF_CODE.fd / OVMF_CODE.secboot.fd).' }
$secureBoot = $code -like '*secboot*'
$varsSource = Find-OvmfFile -Name 'OVMF_VARS.fd'
if (-not $varsSource) { $varsSource = Find-OvmfFile -Name 'OVMF_VARS.secboot.fd' }
if (-not $varsSource) { throw 'OVMF_VARS.fd not found. Install the ovmf package.' }
Copy-Item -LiteralPath $varsSource -Destination $varsPath -Force

# Dependency checks.
foreach ($cmd in @($QemuBinary, $QemuImgBinary, $SwtpmBinary, 'mkfs.fat', 'mcopy')) {
    if (-not (Get-Command -Name $cmd -ErrorAction SilentlyContinue)) {
        throw "Required command not found on PATH: $cmd. Install qemu, qemu-utils, swtpm, dosfstools, mtools."
    }
}
if (-not (Test-Path -LiteralPath '/dev/kvm' -ErrorAction SilentlyContinue) -or
    -not ((Get-Item -LiteralPath '/dev/kvm').IsReadOnly -eq $false)) {
    throw '/dev/kvm is not readable/writable by this user. Add the runner user to the "kvm" group and re-log, or run the runner with KVM privileges.'
}
if (-not (Test-Path -LiteralPath $IsoPath -ErrorAction SilentlyContinue)) { throw "ISO not found: $IsoPath" }
if (-not (Test-Path -LiteralPath $FloppyPath -ErrorAction SilentlyContinue)) { throw "Unattend floppy not found: $FloppyPath" }

$isoSha = (Get-FileHash -LiteralPath $IsoPath -Algorithm SHA256).Hash
$isoSizeMB = [math]::Round(((Get-Item -LiteralPath $IsoPath).Length / 1MB), 1)

Write-Host "== Feather11 QEMU test v$scriptVersion ==" -ForegroundColor Cyan
Write-Host "ISO: $IsoPath ($isoSizeMB MB, SHA-256 $isoSha)"
Write-Host "VM: $Vcpu vCPU, $RamMB MB RAM, $DiskGB GB disk, UEFI/OVMF, secureBoot=$secureBoot, TPM=emulated(swtpm)"
Write-Host "Workdir: $workdir"
Write-Host "Output: $reportPath"

try {
    # 1. Disk image.
    Write-Host 'Creating 64 GB qcow2 disk...'
    & $QemuImgBinary 'create', '-f', 'qcow2', $diskPath, "${DiskGB}G" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'qemu-img create failed.' }

    # 2. swtpm (emulated TPM 2.0).
    Write-Host 'Starting swtpm TPM emulator...'
    New-Item -ItemType Directory -Path $tpmDir -Force | Out-Null
    $swtpmProc = Start-Process -FilePath $SwtpmBinary `
        -ArgumentList @('socket', '--tpm2', "--server type=unix,path=$tpmSock", "--tpmstate dir=$tpmDir", '--flags', 'notneedstartup') `
        -PassThru
    Start-Sleep -Seconds 2
    if (-not $swtpmProc.HasExited -or (Test-Path -LiteralPath $tpmSock -ErrorAction SilentlyContinue)) {
        Write-Host 'swtpm started.'
    } else {
        Write-Warning 'swtpm may not have started; TPM-dependent Windows 11 checks may fail.'
    }

    # 3. QEMU (daemonized, detached so it survives this step).
    $t0 = Get-Date
    $t0.ToString('o') | Set-Content -LiteralPath $bootT0File -Encoding UTF8

    $qemuArgs = @(
        '-machine', 'q35,accel=kvm',
        '-cpu', 'host',
        '-smp', [string]$Vcpu,
        '-m', [string]$RamMB,
        '-object', 'rng-random,filename=/dev/urandom,id=rng0',
        '-device', 'virtio-rng-pci,rng=rng0',
        '-bios', $code,
        '-drive', "if=pflash,format=raw,readonly=on,file=$varsPath",
        '-chardev', "socket,id=chrtpm,path=$tpmSock",
        '-tpmdev', 'emulator,id=tpm0,chardev=chrtpm',
        '-device', 'tpm-tis,tpmdev=tpm0',
        '-device', 'virtio-scsi-pci,id=scsi',
        "-drive", "file=$diskPath,format=qcow2,if=none,id=hd0",
        '-device', 'scsi-hd,drive=hd0',
        "-drive", "file=$FloppyPath,format=raw,if=none,id=floppy0",
        '-device', 'floppy,drive=floppy0',
        "-cdrom", $IsoPath,
        '-netdev', 'user,id=net0,hostfwd=tcp::5985-:5985',
        '-device', 'virtio-net-pci,netdev=net0',
        '-vga', 'none', '-nographic', '-display', 'none',
        '-monitor', "unix:$monSock,server,nowait",
        '-pidfile', $pidFile,
        '-D', $qemuLog,
        '-daemonize'
    )
    Write-Host "Starting QEMU: $QemuBinary $($qemuArgs -join ' ')"
    & $QemuBinary @qemuArgs
    if ($LASTEXITCODE -ne 0) { throw "QEMU failed to start (exit $LASTEXITCODE); see $qemuLog" }
    Start-Sleep -Seconds 5

    # 4. Wait for WinRM (boot-time proxy: QEMU start -> first WinRM connection).
    Write-Host "Polling WinRM on localhost:5985 (timeout $BootPollTimeoutMinutes min)..."
    Set-Item -Path WSMan:\localhost\Client\AllowUnencrypted -Value $true -Force | Out-Null
    Set-Item -Path WSMan:\localhost\Client\TrustedHosts -Value 'localhost' -Force | Out-Null
    $bootEnd = (Get-Date).AddMinutes($BootPollTimeoutMinutes)
    $t1 = $null
    do {
        Start-Sleep -Seconds 5
        if (Test-WSMan -ComputerName 'localhost' -Port 5985 -ErrorAction SilentlyContinue) {
            $t1 = Get-Date
            $t1.ToString('o') | Set-Content -LiteralPath $bootT1File -Encoding UTF8
            break
        }
    } while ((Get-Date) -lt $bootEnd)
    if (-not $t1) { throw 'WinRM did not become available within the boot timeout. The guest may not have booted.' }
    $bootSeconds = [math]::Round(($t1 - $t0).TotalSeconds, 1)
    Write-Host "Guest responsive after $bootSeconds s (WinRM)."

    # 5. WinRM session to the guest.
    $cred = [System.Management.Automation.PSCredential]::new('Administrator',
        (ConvertTo-SecureString -String $AdminPassword -AsPlainText -Force))
    $sessionOption = New-PSSessionOption -SkipCACheck -SkipCNCheck -OperationTimeoutSec 60 -IdleTimeoutSec 240000
    $session = New-PSSession -ComputerName 'localhost' -Port 5985 -Credential $cred `
        -Authentication Negotiate -SessionOption $sessionOption -ErrorAction Stop

    try {
        # Ensure C:\VM exists and stage Measure-FeatherVM.ps1.
        Invoke-Command -Session $session -ScriptBlock {
            New-Item -ItemType Directory -Force -Path 'C:\VM' | Out-Null
        } | Out-Null
        $b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $measureScript).Path))
        $writeCmd = "[IO.File]::WriteAllText('C:\VM\Measure-FeatherVM.ps1',[System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('$b64')))"
        Invoke-Command -Session $session -ScriptBlock $writeCmd | Out-Null
        Write-Host 'Measure-FeatherVM.ps1 staged in the guest.'

        # Launch the measurement detached (avoids WinRM command timeouts over a 20+ min run).
        $launch = @"
Start-Process -FilePath powershell.exe `
    -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File','C:\VM\Measure-FeatherVM.ps1',`
        '-WarmupSeconds',$using:WarmupSeconds,'-SampleSeconds',$using:SampleSeconds,`
        '-OutputPath','C:\VM\feather11-report.json' `
    -WindowStyle Hidden -WorkingDirectory 'C:\VM' `
    -RedirectStandardOutput 'C:\VM\measure.stdout.log' `
    -RedirectStandardError 'C:\VM\measure.stderr.log'
"@
        Invoke-Command -Session $session -ScriptBlock ([scriptblock]::Create($launch)) | Out-Null
        Write-Host 'Measurement launched in the guest (detached).'

        # Poll for the report file.
        Write-Host "Waiting for measurement report (timeout $MeasurePollTimeoutMinutes min)..."
        $measureEnd = (Get-Date).AddMinutes($MeasurePollTimeoutMinutes)
        $reportReady = $false
        while ((Get-Date) -lt $measureEnd) {
            $exists = Invoke-Command -Session $session -ScriptBlock {
                Test-Path -LiteralPath 'C:\VM\feather11-report.json' -ErrorAction SilentlyContinue
            } -ErrorAction SilentlyContinue
            if ($exists -eq $true) { $reportReady = $true; break }
            Start-Sleep -Seconds 30
        }
        if (-not $reportReady) { throw 'Measurement report did not appear in the guest within the timeout.' }

        $guestJson   = Invoke-Command -Session $session -ScriptBlock {
            Get-Content -LiteralPath 'C:\VM\feather11-report.json' -Raw
        } -ErrorAction Stop
        $stdoutLog   = Invoke-Command -Session $session -ScriptBlock {
            Get-Content -LiteralPath 'C:\VM\measure.stdout.log' -Raw -ErrorAction SilentlyContinue
        } -ErrorAction SilentlyContinue
        $stderrLog   = Invoke-Command -Session $session -ScriptBlock {
            Get-Content -LiteralPath 'C:\VM\measure.stderr.log' -Raw -ErrorAction SilentlyContinue
        } -ErrorAction SilentlyContinue
        $bootEvent   = Invoke-Command -Session $session -ScriptBlock {
            Get-WinEvent -LogName 'Microsoft-Windows-Diagnostics-Performance/Operational' -ErrorAction SilentlyContinue |
                Where-Object { $_.Id -eq 100 } | Select-Object -First 1 -ExpandProperty Message
        } -ErrorAction SilentlyContinue
    } finally {
        if ($session) { Remove-PSSession -Session $session -ErrorAction SilentlyContinue }
    }

    # 6. Parse OS-reported boot time.
    $mainPathMs = $null
    $bootMs = $null
    if ($bootEvent) {
        if ($bootEvent -match 'MainPathBootTime[^\d]{0,40}?(\d+)') { $mainPathMs = [int]$matches[1] }
        if ($bootEvent -match 'BootTime[^\d]{0,40}?(\d+)') { $bootMs = [int]$matches[1] }
    }
    $mainPathSeconds = if ($null -ne $mainPathMs) { [math]::Round($mainPathMs / 1000, 1) } else { $null }

    # 7. Assemble combined report.
    $guestReport = $guestJson | ConvertFrom-Json
    $report = [ordered]@{
        schemaVersion = $schemaVersion
        tool = [ordered]@{ name = 'Feather11 QEMU Test'; version = $scriptVersion }
        reportKind    = 'Feather11 QEMU guest VM idle measurement'
        timestamp     = (Get-Date).ToString('o')
        sourceIso     = (Resolve-Path -LiteralPath $IsoPath).Path
        sourceIsoSha256 = $isoSha
        sourceIsoSizeMB = $isoSizeMB
        vm = [ordered]@{
            firmware           = 'UEFI (OVMF)'
            secureBoot         = $secureBoot
            tpm                = 'emulated TPM 2.0 (swtpm)'
            vcpu               = $Vcpu
            ramMB              = $RamMB
            diskGB             = $DiskGB
            network            = 'QEMU user NAT + WinRM port forward host:5985->guest:5985'
            guestTools         = $false
            imageIndex         = $ImageIndex
        }
        boot = [ordered]@{
            timeToWinrmSeconds      = $bootSeconds
            mainPathBootTimeMs      = $mainPathMs
            mainPathBootTimeSeconds = $mainPathSeconds
            bootEventMessage        = $bootEvent
        }
        guest = $guestReport
        parameters = [ordered]@{
            warmupSeconds        = $WarmupSeconds
            sampleSeconds        = $SampleSeconds
            intervalSeconds      = 5
            imageIndex           = $ImageIndex
            bootPollTimeoutMinutes = $BootPollTimeoutMinutes
            measurePollTimeoutMinutes = $MeasurePollTimeoutMinutes
        }
    }
    $json = $report | ConvertTo-Json -Depth 20
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($reportPath, $json + [Environment]::NewLine, $utf8NoBom)

    # 8. Step summary.
    $cpu = $guestReport.summary.cpuPercent
    $avail = $guestReport.summary.availableMB
    $comm  = $guestReport.summary.committedMB
    $summary = @"
# Feather11 QEMU VM test

- Source ISO: $(Split-Path -Leaf $IsoPath) (`$isoSizeMB MB, SHA-256 `$isoSha)
- VM: `$Vcpu vCPU, `$RamMB MB RAM, `$DiskGB GB disk, UEFI/OVMF, secureBoot=`$secureBoot, TPM=swtpm
- Guest tools: none

## Boot
- QEMU start to WinRM-responsive: `$bootSeconds s
- OS MainPathBootTime: $([string]$mainPathSeconds) s (`$([string]$mainPathMs) ms)

## Idle (10 min sample, 5 s interval, after 10 min warmup)
- CPU average: $([string]$cpu.average) %, max: $([string]$cpu.max) %
- Available memory average: $([string]$avail.average) MB
- Committed memory average: $([string]$comm.average) MB
- Processes average: $([string]$guestReport.summary.processCount.average), max: $([string]$guestReport.summary.processCount.max)
- Running services average: $([string]$guestReport.summary.runningServiceCount.average)
- Startup entries: $([string]$guestReport.summary.startupEntries.total) total, $([string]$guestReport.summary.startupEntries.enabled) enabled
- C: used: $([math]::Round($guestReport.summary.systemDriveC.usedBytes / 1GB, 2)) GB

## Notes
- Boot time is a CI proxy (QEMU start -> WinRM-responsive + OS boot event), not a manual stopwatch measurement.
- No Windows Update settling is performed in CI; idle numbers are not directly comparable to feather/docs/VM-TESTING.md.
- Report: $reportPath
"@
    Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value $summary -Encoding UTF8
    Write-Host "Report written: $reportPath"
}
catch {
    Write-Host "::error::$_" -ForegroundColor Red
    Cleanup-QemuTest -Workdir $workdir -PidFile $pidFile -SuppressErrors
    exit 1
}
finally {
    if (-not $cleanupDone) {
        Cleanup-QemuTest -Workdir $workdir -PidFile $pidFile -SuppressErrors
    }
}
