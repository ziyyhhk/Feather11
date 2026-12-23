#Requires -Version 5.1
<#
.SYNOPSIS
    Boots a Feather11 ISO in QEMU on Windows, captures the guest display and
    writes qemu-run.json evidence.

.DESCRIPTION
    Windows counterpart of run-qemu-test.sh for Windows runners, cloud VMs and
    local machines. It starts qemu-system-x86_64 with an IDE disk and IDE
    CD-ROM, an e1000 NIC and std VGA, exposes the QEMU monitor on a loopback
    TCP socket, issues `screendump` every ScreenshotIntervalSeconds, converts
    the PPM to PNG (.NET System.Drawing, or magick when available) and records
    everything in qemu-run.json.

    Hardware acceleration is WHPX when the Windows Hypervisor Platform is
    available, otherwise TCG software emulation. -Accel kvm is accepted for
    parity with the Linux script and means "hardware acceleration if
    available" (WHPX on Windows).

    A screendump only proves that the guest display rendered something. The
    script never labels it as a boot, an install or a desktop.

.PARAMETER IsoPath
    Path to the Windows 11 / Feather11 ISO to boot.

.PARAMETER RamMb
    Guest RAM in MB. Default: 4096.

.PARAMETER Cpus
    Guest vCPUs. Default: 4. TCG does not truly run 4 vCPUs in parallel.

.PARAMETER DiskGb
    Sparse qcow2 disk size in GB. Default: 64.

.PARAMETER TimeoutMinutes
    Wall-clock limit for the whole run. Default: 120.

.PARAMETER Mode
    Test intent: boot or install. Default: boot.

.PARAMETER OutputDir
    Evidence directory. Default: .\qemu-out\<run-id>.

.PARAMETER ScreenshotIntervalSeconds
    Seconds between screendumps. Default: 120.

.PARAMETER Accel
    auto, tcg or kvm. Default: auto.

.EXAMPLE
    .\run-qemu-test.ps1 -IsoPath D:\ISOs\Feather11.iso

.EXAMPLE
    .\run-qemu-test.ps1 -IsoPath D:\ISOs\Feather11.iso -Accel tcg `
        -TimeoutMinutes 60 -OutputDir D:\qemu-evidence -Mode install

.NOTES
    Requires QEMU on PATH or in C:\Program Files\qemu. It does not install QEMU.
    Writes <OutputDir>\qemu-run.json, shot-*.png screenshots and QEMU logs.
    Exits non-zero on a harness failure; documented BLOCKED / NOT TESTED levels
    do not fail the run.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$IsoPath,
    [ValidateRange(512, 65536)][int]$RamMb = 4096,
    [ValidateRange(1, 32)][int]$Cpus = 4,
    [ValidateRange(8, 2048)][int]$DiskGb = 64,
    [ValidateRange(1, 1440)][int]$TimeoutMinutes = 120,
    [ValidateSet('boot', 'install')][string]$Mode = 'boot',
    [string]$OutputDir,
    [ValidateRange(5, 3600)][int]$ScreenshotIntervalSeconds = 120,
    [ValidateSet('auto', 'tcg', 'kvm')][string]$Accel = 'auto'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:ScriptVersion = '0.1.0'
$script:SchemaVersion = 1
$script:InitialScreenshotDelaySeconds = 15
$script:NonBlankThreshold = 0.001

# --- State ------------------------------------------------------------------
$script:RunId = ''
$script:OutputDirFull = ''
$script:StartedAt = ''
$script:FinishedAt = ''
$script:DurationSeconds = 0
$script:RunStopwatch = $null

$script:IsoFull = ''
$script:IsoName = ''
$script:IsoSize = 0
$script:IsoSha256 = $null

$script:QemuBinary = $null
$script:QemuImg = $null
$script:QemuVersion = $null

$script:AccelRequested = $Accel
$script:AccelHelp = ''
$script:ChosenAccel = $null
$script:AccelReason = $null
$script:CpuModel = $null

$script:FirmwareType = 'seabios'
$script:FirmwareCode = $null
$script:FirmwareVarsSource = $null
$script:VarsCopy = $null
$script:FirmwareNote = ''

$script:DiskPath = $null
$script:MonitorPort = 0
$script:QemuProcess = $null
$script:QemuStopped = $false
$script:QemuExitCode = $null

$script:TimedOut = $false
$script:ShotIndex = 0
$script:ShotCount = 0
$script:NonBlankShots = 0

$script:Screenshots = @()
$script:Observations = @()
$script:Errors = @()
$script:CleanupErrors = @()
$script:CleanupDiskDeleted = $false
$script:CleanupVarsDeleted = $false
$script:CleanupMonitorRemoved = $false

$script:Levels = [ordered]@{}
$script:Failed = $false

$script:CpuNote = ''
$script:HardwareCheckNote = "No TPM and no Secure Boot are attached. A stock Windows 11 ISO will stop at 'This PC can't run Windows 11'; Feather11 shipped recipes do NOT include the hardware-check bypass, so they stop there too unless you build test media with the upstream hardware-bypass option. This script does not modify the ISO."

# --- Helpers ----------------------------------------------------------------

function Get-UtcNow {
    return [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
}

function Write-Log {
    param([string]$Message)
    Write-Host ("[{0}] {1}" -f (Get-UtcNow), $Message)
}

function Add-Observation {
    param([string]$Event, [string]$Detail = '')
    $entry = [ordered]@{ timestamp = Get-UtcNow; event = $Event; detail = $Detail }
    $script:Observations += $entry
    Write-Log ("{0}: {1}" -f $Event, $Detail)
}

function Add-Error {
    param([string]$Message)
    $script:Errors += $Message
    $script:Failed = $true
    Write-Host ("[{0}] ERROR: {1}" -f (Get-UtcNow), $Message) -ForegroundColor Red
}

function Add-CleanupError {
    param([string]$Message)
    $script:CleanupErrors += $Message
    Add-Error "cleanup: $Message"
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# --- QEMU discovery ---------------------------------------------------------

function Find-QemuBinary {
    $command = Get-Command qemu-system-x86_64 -ErrorAction SilentlyContinue
    if ($null -ne $command) { return $command.Source }
    $candidates = @()
    $candidates += (Join-Path $env:ProgramFiles 'qemu\qemu-system-x86_64.exe')
    if (${env:ProgramFiles(x86)}) {
        $candidates += (Join-Path ${env:ProgramFiles(x86)} 'qemu\qemu-system-x86_64.exe')
    }
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    return $null
}

function Find-QemuImg {
    param([string]$QemuBinary)
    $command = Get-Command qemu-img -ErrorAction SilentlyContinue
    if ($null -ne $command) { return $command.Source }
    $candidate = Join-Path (Split-Path -Parent $QemuBinary) 'qemu-img.exe'
    if (Test-Path -LiteralPath $candidate) { return $candidate }
    return $null
}

# --- Accelerator ------------------------------------------------------------

function Test-HardwareAcceleration {
    param([string]$Qemu)

    $helpOut = (& $Qemu -accel help 2>&1 | Out-String).Trim()
    $script:AccelHelp = $helpOut

    if ($script:AccelRequested -eq 'tcg') {
        return @{ Chosen = 'tcg'; Reason = 'TCG forced with -Accel tcg.' }
    }

    $requestedNote = ''
    if ($script:AccelRequested -eq 'kvm') {
        $requestedNote = ' (-Accel kvm means hardware acceleration; on Windows that is WHPX.)'
    }

    if ($helpOut -notmatch '(?m)^\s*whpx\s*$') {
        return @{ Chosen = 'tcg'; Reason = "TCG software emulation: qemu -accel help does not list whpx.$requestedNote" }
    }

    $probeOut = Join-Path $script:OutputDirFull 'probe-whpx.out'
    $probeErr = Join-Path $script:OutputDirFull 'probe-whpx.err'
    $probeArgs = '-accel whpx -cpu host -machine pc -display none -nodefaults -S -monitor none -serial none'
    $probe = Start-Process -FilePath $Qemu -ArgumentList $probeArgs -PassThru `
        -RedirectStandardOutput $probeOut -RedirectStandardError $probeErr -WindowStyle Hidden
    Start-Sleep -Seconds 4
    if (-not $probe.HasExited) {
        Stop-Process -Id $probe.Id -Force -ErrorAction SilentlyContinue
        [void]$probe.WaitForExit(5000)
        return @{ Chosen = 'whpx'; Reason = "WHPX available: -accel help lists whpx and the 4 s probe stayed running.$requestedNote" }
    }

    $probeError = ''
    if (Test-Path -LiteralPath $probeErr) {
        $probeError = (Get-Content -LiteralPath $probeErr -Raw).Trim()
    }
    return @{ Chosen = 'tcg'; Reason = "TCG software emulation: the WHPX probe exited: $probeError$requestedNote" }
}

# --- Firmware ---------------------------------------------------------------

function Find-OvmfFirmware {
    param([string]$QemuBinary)
    $directories = @(
        (Join-Path (Split-Path -Parent $QemuBinary) 'share'),
        (Join-Path $env:ProgramFiles 'qemu\share')
    )
    foreach ($directory in $directories) {
        $code = Join-Path $directory 'edk2-x86_64-code.fd'
        $vars = Join-Path $directory 'edk2-i386-vars.fd'
        if ((Test-Path -LiteralPath $code) -and (Test-Path -LiteralPath $vars)) {
            return @{ Code = $code; Vars = $vars }
        }
    }
    return $null
}

# --- Process argument quoting ----------------------------------------------

function Quote-Argument {
    param([string]$Argument)
    if ($Argument -notmatch '[\s"]') { return $Argument }
    $builder = New-Object System.Text.StringBuilder
    [void]$builder.Append('"')
    $backslashes = 0
    foreach ($character in $Argument.ToCharArray()) {
        if ($character -eq '\') { $backslashes++; continue }
        if ($character -eq '"') {
            [void]$builder.Append('\' * ($backslashes * 2 + 1))
            [void]$builder.Append('"')
        } else {
            [void]$builder.Append('\' * $backslashes)
            [void]$builder.Append($character)
        }
        $backslashes = 0
    }
    [void]$builder.Append('\' * ($backslashes * 2))
    [void]$builder.Append('"')
    return $builder.ToString()
}

function Join-ProcessArguments {
    param([string[]]$Arguments)
    return (($Arguments | ForEach-Object { Quote-Argument $_ }) -join ' ')
}

# --- Monitor (loopback TCP -> QEMU HMP) --------------------------------------

function Get-FreeTcpPort {
    $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $listener.Start()
    try {
        return ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port
    } finally {
        $listener.Stop()
    }
}

function Read-MonitorText {
    param($Stream, [int]$TimeoutSeconds = 5)
    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    $builder = New-Object System.Text.StringBuilder
    $buffer = New-Object byte[] 8192
    while ([DateTime]::UtcNow -lt $deadline) {
        if ($builder.ToString().Contains('(qemu)')) { break }
        if ($Stream.DataAvailable) {
            try { $read = $Stream.Read($buffer, 0, $buffer.Length) } catch { break }
            if ($read -le 0) { break }
            [void]$builder.Append([System.Text.Encoding]::ASCII.GetString($buffer, 0, $read))
        } else {
            Start-Sleep -Milliseconds 100
        }
    }
    return $builder.ToString()
}

function Invoke-MonitorCommand {
    param([string]$Command, [int]$TimeoutSeconds = 8, [switch]$Quiet)
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $connected = $false
        for ($attempt = 1; $attempt -le 3 -and -not $connected; $attempt++) {
            try {
                $client.Connect('127.0.0.1', $script:MonitorPort)
                $connected = $true
            } catch {
                Start-Sleep -Milliseconds 300
            }
        }
        if (-not $connected) {
            throw "Cannot connect to the QEMU monitor on 127.0.0.1:$($script:MonitorPort)."
        }
        $stream = $client.GetStream()
        [void](Read-MonitorText -Stream $stream -TimeoutSeconds 5)   # drain banner
        $writer = New-Object System.IO.StreamWriter($stream)
        $writer.NewLine = "`n"
        $writer.AutoFlush = $true
        $writer.WriteLine($Command)
        $response = Read-MonitorText -Stream $stream -TimeoutSeconds $TimeoutSeconds
        if ($Quiet) { return '' }
        return $response.Trim()
    } finally {
        $client.Close()
    }
}

function Wait-ForMonitor {
    param([int]$TimeoutSeconds = 60)
    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    while ([DateTime]::UtcNow -lt $deadline) {
        if ($null -ne $script:QemuProcess -and $script:QemuProcess.HasExited) { return $null }
        try {
            return (Invoke-MonitorCommand -Command 'info status' -TimeoutSeconds 5)
        } catch {
            Start-Sleep -Milliseconds 500
        }
    }
    return $null
}

# --- Screenshot -------------------------------------------------------------

function Convert-PpmToPng {
    param([string]$PpmPath, [string]$PngPath)

    $stream = [System.IO.File]::OpenRead($PpmPath)
    try {
        $tokens = New-Object System.Collections.Generic.List[string]
        $current = New-Object System.Text.StringBuilder
        $inComment = $false
        while ($tokens.Count -lt 4) {
            $byte = $stream.ReadByte()
            if ($byte -lt 0) { break }
            $character = [char]$byte
            if ($inComment) {
                if ($character -eq "`n") { $inComment = $false }
                continue
            }
            if ($character -eq '#') { $inComment = $true; continue }
            if ([char]::IsWhiteSpace($character)) {
                if ($current.Length -gt 0) { $tokens.Add($current.ToString()); [void]$current.Clear() }
                continue
            }
            [void]$current.Append($character)
        }
        if ($tokens.Count -lt 4 -and $current.Length -gt 0) { $tokens.Add($current.ToString()) }
        if ($tokens.Count -lt 4 -or $tokens[0] -ne 'P6') {
            throw "Not a binary P6 PPM file: $PpmPath"
        }
        $width = [int]$tokens[1]
        $height = [int]$tokens[2]
        $maxval = [int]$tokens[3]
        if ($maxval -ne 255) { throw "Unsupported PPM maxval $maxval (expected 255)." }

        $pixelCount = $width * $height * 3
        $pixels = New-Object byte[] $pixelCount
        $offset = 0
        while ($offset -lt $pixelCount) {
            $read = $stream.Read($pixels, $offset, $pixelCount - $offset)
            if ($read -le 0) { throw "Truncated PPM pixel data: $PpmPath" }
            $offset += $read
        }
    } finally {
        $stream.Dispose()
    }

    Add-Type -AssemblyName System.Drawing -ErrorAction Stop
    $nonBlank = 0L
    $sampled = 0L
    $bitmap = New-Object System.Drawing.Bitmap($width, $height, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    try {
        $rectangle = New-Object System.Drawing.Rectangle(0, 0, $width, $height)
        $bitmapData = $null
        $bitmapData = $bitmap.LockBits($rectangle, [System.Drawing.Imaging.ImageLockMode]::WriteOnly, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
        try {
            $stride = $bitmapData.Stride
            $row = New-Object byte[] $stride
            for ($y = 0; $y -lt $height; $y++) {
                $source = $y * $width * 3
                for ($x = 0; $x -lt $width; $x++) {
                    $r = $pixels[$source + $x * 3]
                    $g = $pixels[$source + $x * 3 + 1]
                    $b = $pixels[$source + $x * 3 + 2]
                    $row[$x * 3] = $b
                    $row[$x * 3 + 1] = $g
                    $row[$x * 3 + 2] = $r
                    if (($r -gt 16) -or ($g -gt 16) -or ($b -gt 16)) { $nonBlank++ }
                    $sampled++
                }
                if ($stride -gt $width * 3) { [Array]::Clear($row, $width * 3, $stride - $width * 3) }
                [System.Runtime.InteropServices.Marshal]::Copy($row, 0, [IntPtr]($bitmapData.Scan0.ToInt64() + $y * $stride), $stride)
            }
        } finally {
            if ($null -ne $bitmapData) { $bitmap.UnlockBits($bitmapData) }
        }
        $bitmap.Save($PngPath, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $bitmap.Dispose()
    }

    $fraction = 0.0
    if ($sampled -gt 0) { $fraction = [Math]::Round($nonBlank / $sampled, 4) }
    return [pscustomobject]@{ Width = $width; Height = $height; NonBlankFraction = $fraction }
}

function Invoke-ScreenDump {
    $index = $script:ShotIndex + 1
    $tsCompact = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ')
    $tsIso = Get-UtcNow
    $base = 'shot-{0:D4}-{1}' -f $index, $tsCompact
    $ppm = "$base.ppm"
    $png = "$base.png"
    $ppmPath = Join-Path $script:OutputDirFull $ppm
    $pngPath = Join-Path $script:OutputDirFull $png

    try {
        [void](Invoke-MonitorCommand -Command "screendump $ppm" -TimeoutSeconds 5)
    } catch {
        Add-Observation -Event 'screendump-failed' -Detail $_.Exception.Message
        return
    }

    $deadline = [DateTime]::UtcNow.AddSeconds(20)
    while ([DateTime]::UtcNow -lt $deadline) {
        if ((Test-Path -LiteralPath $ppmPath) -and ((Get-Item -LiteralPath $ppmPath).Length -gt 0)) { break }
        Start-Sleep -Milliseconds 500
    }
    if (-not (Test-Path -LiteralPath $ppmPath)) {
        Add-Observation -Event 'screendump-missing' -Detail "The monitor accepted 'screendump $ppm' but no PPM file appeared."
        return
    }

    $bytes = (Get-Item -LiteralPath $ppmPath).Length
    $info = $null
    $ppmKept = $null
    try {
        $info = Convert-PpmToPng -PpmPath $ppmPath -PngPath $pngPath
    } catch {
        $ppmKept = $ppm
        Add-Observation -Event 'png-convert-failed' -Detail "$ppm : $($_.Exception.Message); the PPM is kept."
    }

    $width = 0
    $height = 0
    $fraction = $null
    if ($null -ne $info) {
        $width = $info.Width
        $height = $info.Height
        $fraction = $info.NonBlankFraction
        if ($fraction -gt $script:NonBlankThreshold) { $script:NonBlankShots++ }
    }

    $pngName = $png
    if ($null -ne $ppmKept) { $pngName = $null } else { Remove-Item -LiteralPath $ppmPath -Force -ErrorAction SilentlyContinue }

    $script:ShotIndex = $index
    $script:ShotCount++
    $script:Screenshots += [ordered]@{
        index = $index
        timestamp = $tsIso
        png = $pngName
        ppm = $ppmKept
        width = $width
        height = $height
        nonBlankFraction = $fraction
        ppmBytes = $bytes
    }

    $fractionText = 'unknown'
    if ($null -ne $fraction) { $fractionText = '{0:F4}' -f $fraction }
    Add-Observation -Event 'screendump' -Detail ("{0} ({1}x{2}, non-blank fraction {3})" -f $png, $width, $height, $fractionText)
}

# --- QEMU lifecycle ---------------------------------------------------------

function Start-FeatherQemu {
    $qemuArgs = @(
        '-name', "Feather11-QEMU-$($script:RunId)",
        '-machine', 'pc',
        '-accel', $script:ChosenAccel,
        '-cpu', $script:CpuModel,
        '-smp', "$Cpus",
        '-m', "$RamMb",
        '-drive', ("file={0},format=qcow2,if=ide,index=0" -f ($script:DiskPath -replace ',', ',,')),
        '-drive', ("file={0},media=cdrom,readonly=on,if=ide,index=2" -f ($script:IsoFull -replace ',', ',,')),
        '-boot', 'order=d',
        '-device', 'e1000,netdev=net0',
        '-netdev', 'user,id=net0',
        '-vga', 'std',
        '-display', 'none',
        '-monitor', "tcp:127.0.0.1:$($script:MonitorPort),server,nowait",
        '-serial', ("file:{0}" -f (Join-Path $script:OutputDirFull 'serial.log').Replace('\', '/')),
        '-rtc', 'base=localtime'
    )
    if ($script:FirmwareType -eq 'uefi') {
        $qemuArgs += @('-drive', "if=pflash,format=raw,readonly=on,file=$($script:FirmwareCode)")
        $qemuArgs += @('-drive', "if=pflash,format=raw,file=$($script:VarsCopy)")
    }

    Add-Observation -Event 'qemu-command' -Detail ("{0} {1}" -f $script:QemuBinary, ($qemuArgs -join ' '))
    $arguments = Join-ProcessArguments -Arguments $qemuArgs
    $stdoutLog = Join-Path $script:OutputDirFull 'qemu-stdout.log'
    $stderrLog = Join-Path $script:OutputDirFull 'qemu-stderr.log'
    $script:QemuProcess = Start-Process -FilePath $script:QemuBinary -ArgumentList $arguments -PassThru `
        -WorkingDirectory $script:OutputDirFull -RedirectStandardOutput $stdoutLog `
        -RedirectStandardError $stderrLog -WindowStyle Hidden
    Add-Observation -Event 'qemu-started' -Detail ("pid {0}, accelerator {1}, firmware {2}." -f $script:QemuProcess.Id, $script:ChosenAccel, $script:FirmwareType)
}

function Stop-FeatherQemu {
    if ($null -eq $script:QemuProcess) { return }
    if (-not $script:QemuProcess.HasExited) {
        if ($script:MonitorPort -gt 0) {
            try { [void](Invoke-MonitorCommand -Command 'quit' -TimeoutSeconds 5 -Quiet) } catch { }
        }
        if (-not $script:QemuProcess.WaitForExit(20000)) {
            Stop-Process -Id $script:QemuProcess.Id -Force -ErrorAction SilentlyContinue
            [void]$script:QemuProcess.WaitForExit(5000)
        }
    }
    if ($null -eq $script:QemuExitCode) {
        try {
            $script:QemuProcess.WaitForExit()
            $script:QemuExitCode = $script:QemuProcess.ExitCode
        } catch { }
    }
    $script:QemuStopped = $true
}

function Remove-RunFile {
    param([string]$Path)
    if ([string]::IsNullOrEmpty($Path)) { return $true }
    $full = [System.IO.Path]::GetFullPath($Path)
    $root = $script:OutputDirFull.TrimEnd('\') + '\'
    if (-not $full.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) {
        Add-CleanupError "refusing to delete '$full' outside $($script:OutputDirFull)"
        return $false
    }
    if (Test-Path -LiteralPath $full) {
        Remove-Item -LiteralPath $full -Force -ErrorAction Stop
    }
    return $true
}

# --- Levels, JSON and report ------------------------------------------------

function Compute-Levels {
    if ($null -ne $script:QemuProcess -and $script:ShotCount -gt 0) {
        $l1 = 'PASS'
        $l1e = "QEMU started and $($script:ShotCount) screendump(s) were captured through the monitor."
    } elseif ($null -ne $script:QemuProcess) {
        $l1 = 'FAIL'
        $l1e = 'QEMU started but no screendump could be captured.'
    } else {
        $l1 = 'FAIL'
        $first = 'see errors'
        if ($script:Errors.Count -gt 0) { $first = $script:Errors[0] }
        $l1e = "QEMU never started: $first."
    }

    if ($l1 -ne 'PASS') {
        $l2 = 'BLOCKED'; $l2e = 'No VM evidence, level 1 did not pass.'
        $l3 = 'BLOCKED'; $l3e = 'No VM evidence, level 1 did not pass.'
        $l4 = 'BLOCKED'; $l4e = 'No VM evidence, level 1 did not pass.'
        $l5 = 'BLOCKED'; $l5e = 'No VM evidence, level 1 did not pass.'
    } else {
        if ($script:NonBlankShots -gt 0) {
            $l2 = 'PASS'
            $l2e = "$($script:NonBlankShots) screendump(s) had visible (non-black) content. This proves the display rendered something, not that the ISO booted or Windows started."
        } else {
            $l2 = 'NOT TESTED'
            $l2e = 'All screendumps were blank/black or unreadable. With TCG this may simply mean the boot was too slow for the timeout.'
        }
        $l3 = 'NOT TESTED'
        $l3e = 'Windows Setup/OOBE must be confirmed by a human looking at the PNGs; no OCR or image classification is applied and a screendump is not a boot proof.'
        if ($Mode -eq 'boot') {
            $l4 = 'BLOCKED'; $l4e = 'Boot mode does not install Windows.'
            $l5 = 'BLOCKED'; $l5e = 'Boot mode never claims a desktop.'
        } else {
            $l4 = 'NOT TESTED'
            $l4e = 'Interactive setup is not driven. Use an unattended ISO (autounattend.xml) to make installation progress observable.'
            $l5 = 'NOT TESTED'
            $l5e = 'Reaching a desktop requires an operator or an unattended install; it is never claimed from a screendump.'
        }
    }

    $script:Levels = [ordered]@{
        '1' = [ordered]@{ name = 'QEMU starts and monitor responds'; status = $l1; evidence = $l1e }
        '2' = [ordered]@{ name = 'Guest display rendered content'; status = $l2; evidence = $l2e }
        '3' = [ordered]@{ name = 'Windows Setup UI reached (human review)'; status = $l3; evidence = $l3e }
        '4' = [ordered]@{ name = 'Installation completed'; status = $l4; evidence = $l4e }
        '5' = [ordered]@{ name = 'Desktop reached'; status = $l5; evidence = $l5e }
    }
}

function Write-RunJson {
    if ([string]::IsNullOrEmpty($script:OutputDirFull)) { return }
    $levels = [ordered]@{}
    foreach ($key in @('1', '2', '3', '4', '5')) {
        $entry = $script:Levels[$key]
        $levels[$key] = [ordered]@{ name = $entry.name; status = $entry.status; evidence = $entry.evidence }
    }
    $exitCode = 0
    if ($script:Failed) { $exitCode = 1 }
    $report = [ordered]@{
        schemaVersion = $script:SchemaVersion
        tool = 'feather/qemu/run-qemu-test.ps1'
        toolVersion = $script:ScriptVersion
        runId = $script:RunId
        mode = $Mode
        host = [ordered]@{ os = 'Windows'; platform = "$env:PROCESSOR_ARCHITECTURE" }
        iso = [ordered]@{ name = $script:IsoName; path = $script:IsoFull; sizeBytes = $script:IsoSize; sha256 = $script:IsoSha256 }
        qemu = [ordered]@{ binary = $script:QemuBinary; version = $script:QemuVersion; monitor = 'tcp-loopback'; monitorPort = $script:MonitorPort }
        accelerator = [ordered]@{ requested = $script:AccelRequested; chosen = $script:ChosenAccel; reason = $script:AccelReason; accelHelp = $script:AccelHelp }
        firmware = [ordered]@{ type = $script:FirmwareType; code = $script:FirmwareCode; vars = $script:VarsCopy; note = $script:FirmwareNote }
        guest = [ordered]@{
            ramMb = $RamMb; cpus = $Cpus; diskGb = $DiskGb; diskFormat = 'qcow2'; machine = 'pc'
            cpuModel = $script:CpuModel; nic = 'e1000'; display = 'std'; tpm = 'none'
            cpuNote = $script:CpuNote; hardwareCheckNote = $script:HardwareCheckNote
        }
        boot = [ordered]@{ order = 'd'; isoAsCdrom = $true }
        startedAt = $script:StartedAt
        finishedAt = $script:FinishedAt
        durationSeconds = $script:DurationSeconds
        timeoutMinutes = $TimeoutMinutes
        timedOut = $script:TimedOut
        qemuExitCode = $script:QemuExitCode
        screenshots = $script:Screenshots
        screenshotCount = $script:ShotCount
        observations = $script:Observations
        levels = $levels
        cleanup = [ordered]@{
            qemuStopped = $script:QemuStopped
            diskDeleted = $script:CleanupDiskDeleted
            varsDeleted = $script:CleanupVarsDeleted
            monitorSocketRemoved = $script:CleanupMonitorRemoved
            errors = $script:CleanupErrors
        }
        exitCode = $exitCode
        errors = $script:Errors
    }
    $jsonPath = Join-Path $script:OutputDirFull 'qemu-run.json'
    $json = $report | ConvertTo-Json -Depth 12
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($jsonPath, $json + [Environment]::NewLine, $utf8NoBom)
}

function Show-Report {
    $result = 'OK - harness ran; guest stages need human review'
    if ($script:Failed) { $result = 'FAIL (exit 1)' }
    $isoSha = '<not computed>'
    if ($null -ne $script:IsoSha256) { $isoSha = $script:IsoSha256 }
    $accelerator = '<not chosen>'
    if ($null -ne $script:ChosenAccel) { $accelerator = $script:ChosenAccel }
    $reason = 'no reason recorded'
    if ($null -ne $script:AccelReason) { $reason = $script:AccelReason }
    $exitText = '<not started>'
    if ($null -ne $script:QemuExitCode) { $exitText = "$($script:QemuExitCode)" }
    $lines = @(
        '',
        '================= Feather11 QEMU test report =================',
        "Run:            $($script:RunId)",
        "Mode:           $Mode",
        "ISO:            $($script:IsoName) ($($script:IsoSize) bytes, sha256 $isoSha)",
        "Accelerator:    $accelerator - $reason",
        "Firmware:       $($script:FirmwareType) ($($script:FirmwareNote))",
        "Guest:          $RamMb MB RAM, $Cpus vCPU, $DiskGb GB qcow2, e1000, std VGA, no TPM",
        "Output:         $($script:OutputDirFull)",
        "Duration:       $($script:DurationSeconds) s (timeout $TimeoutMinutes min, timedOut: $($script:TimedOut))",
        "Screenshots:    $($script:ShotCount) (PNG files in the output directory)",
        "QEMU exit code: $exitText",
        'Levels:'
    )
    foreach ($key in @('1', '2', '3', '4', '5')) {
        $entry = $script:Levels[$key]
        $lines += ('  {0} {1} .... {2}' -f $key, $entry.name, $entry.status)
    }
    $lines += @(
        'Note: a screendump only proves the guest display rendered something.',
        '      It is never counted as a boot, an install or a desktop.',
        "Result: $result",
        '==============================================================',
        ''
    )
    $lines | ForEach-Object { Write-Host $_ }
}

# --- Top-level validation (nothing has been created yet) --------------------

if (-not (Test-Path -LiteralPath $IsoPath -PathType Leaf)) {
    throw "ISO not found: '$IsoPath'."
}
$script:IsoFull = (Resolve-Path -LiteralPath $IsoPath).ProviderPath
if ([System.IO.Path]::GetExtension($script:IsoFull) -ine '.iso') {
    throw "IsoPath must point to an .iso file, got '$($script:IsoFull)'."
}
$script:IsoName = [System.IO.Path]::GetFileName($script:IsoFull)
$script:IsoSize = (Get-Item -LiteralPath $script:IsoFull).Length

$script:RunId = 'qemu-{0}-{1:x4}' -f [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss'), (Get-Random -Maximum 65536)
if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path (Join-Path (Get-Location).Path 'qemu-out') $script:RunId
}
if ($OutputDir -match '[\r\n,]') {
    throw 'OutputDir must not contain commas or newlines.'
}

# --- Main -------------------------------------------------------------------

try {
    if (-not (Test-Path -LiteralPath $OutputDir)) {
        New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
    }
    $script:OutputDirFull = (Resolve-Path -LiteralPath $OutputDir).ProviderPath
    $script:RunStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $script:StartedAt = Get-UtcNow

    Add-Observation -Event 'run-start' -Detail "Feather11 QEMU test $($script:ScriptVersion), mode $Mode."
    Add-Observation -Event 'iso' -Detail "$($script:IsoName), $($script:IsoSize) bytes."
    Add-Observation -Event 'iso-hash' -Detail 'Computing SHA-256 (this can take a while for a full ISO).'
    try {
        $script:IsoSha256 = (Get-FileHash -LiteralPath $script:IsoFull -Algorithm SHA256).Hash.ToLowerInvariant()
    } catch {
        $script:IsoSha256 = $null
        Add-Observation -Event 'iso-hash-failed' -Detail 'Could not compute the ISO SHA-256.'
    }

    if (-not (Test-IsAdministrator)) {
        Add-Observation -Event 'not-elevated' -Detail 'Not running as Administrator; WHPX may be unavailable and the QEMU install directory may not be writable.'
    }

    $script:QemuBinary = Find-QemuBinary
    if ($null -eq $script:QemuBinary) {
        throw 'qemu-system-x86_64 was not found on PATH or in C:\Program Files\qemu. Install QEMU first (for example: choco install qemu).'
    }
    $script:QemuImg = Find-QemuImg -QemuBinary $script:QemuBinary
    if ($null -eq $script:QemuImg) {
        throw 'qemu-img was not found next to qemu-system-x86_64 or on PATH.'
    }
    $script:QemuVersion = (& $script:QemuBinary --version 2>&1 | Select-Object -First 1)
    Add-Observation -Event 'qemu' -Detail "$($script:QemuVersion)"

    $acceleration = Test-HardwareAcceleration -Qemu $script:QemuBinary
    $script:ChosenAccel = $acceleration.Chosen
    $script:AccelReason = $acceleration.Reason
    Add-Observation -Event 'accelerator' -Detail "$($script:ChosenAccel): $($script:AccelReason)"
    if ($script:ChosenAccel -eq 'whpx' -or $script:ChosenAccel -eq 'kvm') {
        $script:CpuModel = 'host'
        $script:CpuNote = "Hardware acceleration with -cpu host: the guest sees the host CPU features."
    } else {
        $script:CpuModel = 'max'
        $script:CpuNote = "TCG software emulation with -cpu max. TCG does not truly run $Cpus vCPUs in parallel: even with multi-threaded TCG the guest shares the host core(s), so boot and setup are very slow."
    }

    $ovmf = Find-OvmfFirmware -QemuBinary $script:QemuBinary
    if ($null -ne $ovmf) {
        $script:FirmwareType = 'uefi'
        $script:FirmwareCode = $ovmf.Code
        $script:FirmwareVarsSource = $ovmf.Vars
        $script:VarsCopy = Join-Path $script:OutputDirFull 'edk2-vars.fd'
        Copy-Item -LiteralPath $ovmf.Vars -Destination $script:VarsCopy -Force
        Set-ItemProperty -LiteralPath $script:VarsCopy -Name IsReadOnly -Value $false
        $script:FirmwareNote = "UEFI via $($ovmf.Code) (vars template copied into OutputDir)."
    } else {
        $script:FirmwareType = 'seabios'
        $script:FirmwareNote = 'edk2/OVMF firmware was not found next to QEMU; falling back to SeaBIOS (legacy BIOS, no UEFI).'
    }
    Add-Observation -Event 'firmware' -Detail $script:FirmwareNote
    Add-Observation -Event 'hardware-check' -Detail $script:HardwareCheckNote

    $script:DiskPath = Join-Path $script:OutputDirFull 'disk.qcow2'
    Add-Observation -Event 'disk-create' -Detail "Creating a sparse $DiskGb GB qcow2 disk at $($script:DiskPath)."
    $imgOutput = (& $script:QemuImg create -f qcow2 $script:DiskPath "${DiskGb}G" 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0) {
        throw "qemu-img failed to create the disk: $($imgOutput.Trim())"
    }

    $script:MonitorPort = Get-FreeTcpPort
    Start-FeatherQemu

    $status = Wait-ForMonitor -TimeoutSeconds 60
    if ($null -eq $status) {
        $stderrTail = ''
        $stderrLog = Join-Path $script:OutputDirFull 'qemu-stderr.log'
        if (Test-Path -LiteralPath $stderrLog) { $stderrTail = (Get-Content -LiteralPath $stderrLog -Raw).Trim() }
        if ($null -ne $script:QemuProcess -and $script:QemuProcess.HasExited) {
            $script:QemuExitCode = $script:QemuProcess.ExitCode
            throw "QEMU exited with code $($script:QemuExitCode) before the monitor responded: $stderrTail"
        }
        throw "The QEMU monitor did not respond within 60 seconds: $stderrTail"
    }
    Add-Observation -Event 'monitor-ready' -Detail "Loopback monitor on 127.0.0.1:$($script:MonitorPort)."
    Add-Observation -Event 'monitor-status' -Detail $status
    # Windows setup media shows "Press any key to boot from CD or DVD" and needs input.
    Start-Sleep -Seconds 12
    [void](Invoke-MonitorCommand -Command 'sendkey ret' -TimeoutSeconds 5)
    Add-Observation -Event 'boot-key' -Detail 'Sent Enter to the guest to pass the CD boot prompt.'
    Start-Sleep -Seconds 20
    [void](Invoke-MonitorCommand -Command 'sendkey ret' -TimeoutSeconds 5)
    Add-Observation -Event 'boot-key' -Detail 'Sent a second Enter in case the first arrived before the prompt.'

    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $deadline = [TimeSpan]::FromMinutes($TimeoutMinutes)
    $nextShot = [TimeSpan]::FromSeconds($script:InitialScreenshotDelaySeconds)
    while ($true) {
        if ($script:QemuProcess.HasExited) {
            $script:QemuExitCode = $script:QemuProcess.ExitCode
            if ($script:QemuExitCode -ne 0) {
                Add-Error "QEMU exited with code $($script:QemuExitCode) before the timeout; see qemu-stderr.log."
            } else {
                Add-Observation -Event 'qemu-exited' -Detail 'QEMU exited normally (guest shutdown).'
            }
            break
        }
        if ($stopwatch.Elapsed -ge $deadline) {
            $script:TimedOut = $true
            Add-Observation -Event 'timeout' -Detail "Reached the $TimeoutMinutes minute timeout; stopping the capture loop."
            break
        }
        if ($stopwatch.Elapsed -ge $nextShot) {
            Invoke-ScreenDump
            $nextShot = $stopwatch.Elapsed + [TimeSpan]::FromSeconds($ScreenshotIntervalSeconds)
        }
        Start-Sleep -Seconds 2
    }

    if (-not $script:QemuProcess.HasExited) {
        try {
            $finalStatus = Invoke-MonitorCommand -Command 'info status' -TimeoutSeconds 5
            Add-Observation -Event 'final-status' -Detail $finalStatus
            $blockStats = Invoke-MonitorCommand -Command 'info blockstats' -TimeoutSeconds 5
            Add-Observation -Event 'final-blockstats' -Detail $blockStats.Replace("`r", ' ').Replace("`n", ' | ')
        } catch {
            Add-Observation -Event 'final-monitor-failed' -Detail $_.Exception.Message
        }
    }
} catch {
    Add-Error $_.Exception.Message
} finally {
    $script:FinishedAt = Get-UtcNow
    if ($null -ne $script:RunStopwatch) {
        $script:DurationSeconds = [int]$script:RunStopwatch.Elapsed.TotalSeconds
    }

    Stop-FeatherQemu
    if ($null -ne $script:DiskPath) {
        try { if (Remove-RunFile -Path $script:DiskPath) { $script:CleanupDiskDeleted = $true } } catch { Add-CleanupError $_.Exception.Message }
    }
    if ($null -ne $script:VarsCopy) {
        try { if (Remove-RunFile -Path $script:VarsCopy) { $script:CleanupVarsDeleted = $true } } catch { Add-CleanupError $_.Exception.Message }
    }

    if (-not [string]::IsNullOrEmpty($script:OutputDirFull)) {
        $stderrLog = Join-Path $script:OutputDirFull 'qemu-stderr.log'
        if ((Test-Path -LiteralPath $stderrLog) -and (Get-Item -LiteralPath $stderrLog).Length -gt 0) {
            $highlight = Select-String -LiteralPath $stderrLog -Pattern 'error|warning|kvm|whpx|tpm|failed|unsupported' -CaseSensitive:$false |
                Select-Object -First 20
            foreach ($match in $highlight) { Add-Observation -Event 'qemu-log' -Detail $match.Line.Trim() }
        }
    }

    Compute-Levels
    Write-RunJson
    Show-Report

    if ($script:Failed) { exit 1 } else { exit 0 }
}
