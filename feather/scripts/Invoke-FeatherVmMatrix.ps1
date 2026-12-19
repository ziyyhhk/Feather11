#Requires -Version 5.1
<#
.SYNOPSIS
    Boots a Feather11 ISO in a Hyper-V VM per memory configuration and
    collects screenshot and state evidence.

.DESCRIPTION
    Hyper-V host harness for the 2/3/4/8 GB matrix described in
    feather/docs/VM-TESTING.md and feather/docs/VM-MATRIX.md.

    For every configuration it creates a Generation 2 VM named
    Feather11-<N>GB-<id> with a 64 GB dynamic VHDX, static memory of exactly
    N GB, Secure Boot with the Microsoft Windows template, the ISO attached to
    a DVD drive as first boot device, starts it and periodically captures
    console screenshots plus basic VM state into <WorkRoot>\<N>GB.

    When guest credentials are supplied and the guest answers PowerShell
    Direct, Measure-FeatherVM.ps1 is run inside the guest and its JSON report
    is copied back to the host.

    The script only stops and removes VMs and VHDX files that it created and
    whose names start with 'Feather11-'. It never claims a boot success: stages
    it cannot observe are reported as NOT TESTED in vm-matrix.json.

.PARAMETER IsoPath
    Path to the Feather11 (or baseline) ISO to boot.

.PARAMETER Configurations
    Comma-separated memory sizes in GB. Default: '2,3,4,8'.

.PARAMETER WorkRoot
    Folder for the per-configuration evidence. Default:
    %USERPROFILE%\Feather11-VM-Matrix.

.PARAMETER ScreenshotIntervalSeconds
    Seconds between console screenshots and VM state samples. Default: 120.

.PARAMETER TestTimeoutMinutes
    Maximum wall-clock minutes per configuration. Default: 90.

.PARAMETER GuestUser
    Optional guest account for PowerShell Direct (for example Administrator).
    For a Microsoft account use the MicrosoftAccount\<address> user name.

.PARAMETER GuestPassword
    Password for -GuestUser. A password passed on a command line can end up in
    the PowerShell history file.

.PARAMETER KeepVms
    Keep the created VMs and VHDX files instead of removing them at the end.

.PARAMETER Force
    Delete and recreate an existing <WorkRoot>\<N>GB folder.

.EXAMPLE
    .\Invoke-FeatherVmMatrix.ps1 -IsoPath D:\ISOs\Feather11-LowRAM.iso -WorkRoot D:\VM-Matrix

.EXAMPLE
    .\Invoke-FeatherVmMatrix.ps1 -IsoPath D:\ISOs\Feather11.iso -Configurations '4,8' `
        -GuestUser Administrator -GuestPassword 'secret' -KeepVms

.NOTES
    Requires Windows with Hyper-V, an elevated session and enough free disk.
    It cannot run on GitHub-hosted runners (no interactive desktop VM with
    nested virtualization). It captures evidence; it does not install Windows
    unattended and does not analyze screenshots.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$IsoPath,
    [ValidateNotNullOrEmpty()][string]$Configurations = '2,3,4,8',
    [string]$WorkRoot,
    [ValidateRange(5, 86400)][int]$ScreenshotIntervalSeconds = 120,
    [ValidateRange(1, 1440)][int]$TestTimeoutMinutes = 90,
    [string]$GuestUser,
    [string]$GuestPassword,
    [switch]$KeepVms,
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptVersion = '1.0.0'
$schemaVersion = 1
$vmNamePrefix = 'Feather11-'
$processorCount = 4
$vhdxSizeGB = 64

# --- Helpers ---------------------------------------------------------------

function Write-JsonFile {
    param([string]$Path, $Object)
    $json = $Object | ConvertTo-Json -Depth 12
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $json + [Environment]::NewLine, $utf8NoBom)
}

function Get-PropertyValue {
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    $property = $Object.PSObject.Properties[$Name]
    if ($null -eq $property) { return $null }
    return $property.Value
}

function Test-FeatherVmName {
    param([string]$Name)
    return (-not [string]::IsNullOrEmpty($Name) -and $Name.StartsWith($vmNamePrefix, [StringComparison]::OrdinalIgnoreCase))
}

# --- Preconditions ---------------------------------------------------------

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Invoke-FeatherVmMatrix.ps1 must run in an elevated session (Run as Administrator).'
}

if (-not (Get-Module -ListAvailable -Name Hyper-V)) {
    throw 'The Hyper-V PowerShell module was not found. Install the Hyper-V role/feature first.'
}
Import-Module Hyper-V -ErrorAction Stop

$vmmsService = Get-Service -Name vmms -ErrorAction SilentlyContinue
if ($null -eq $vmmsService -or $vmmsService.Status -ne 'Running') {
    throw 'The Hyper-V Virtual Machine Management service (vmms) is not running.'
}

try {
    $vmHost = Get-VMHost -ErrorAction Stop
} catch {
    throw ("Hyper-V is installed but the hypervisor is not running: {0}" -f $_.Exception.Message)
}

if (-not (Test-Path -LiteralPath $IsoPath -PathType Leaf)) {
    throw "ISO not found: '$IsoPath'."
}
$resolvedIso = (Resolve-Path -LiteralPath $IsoPath).ProviderPath
if ([System.IO.Path]::GetExtension($resolvedIso) -ine '.iso') {
    throw "IsoPath must point to an .iso file, got '$resolvedIso'."
}
$isoItem = Get-Item -LiteralPath $resolvedIso

if ([string]::IsNullOrWhiteSpace($WorkRoot)) {
    $WorkRoot = Join-Path -Path $env:USERPROFILE -ChildPath 'Feather11-VM-Matrix'
}
$WorkRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($WorkRoot)
if (-not [System.IO.Directory]::Exists($WorkRoot)) {
    New-Item -ItemType Directory -Path $WorkRoot -Force | Out-Null
}
$WorkRoot = (Resolve-Path -LiteralPath $WorkRoot).ProviderPath
if ($WorkRoot.Length -gt 3) { $WorkRoot = $WorkRoot.TrimEnd('\') }

$freeGB = $null
try {
    $driveInfo = New-Object System.IO.DriveInfo([System.IO.Path]::GetPathRoot($WorkRoot))
    $freeGB = [math]::Round($driveInfo.AvailableFreeSpace / 1GB, 1)
    if ($freeGB -lt 70) {
        Write-Warning ("Only {0} GB free on {1}. A 64 GB dynamic VHDX plus ISO and screenshots needs room; 70 GB minimum, 120 GB is comfortable." -f $freeGB, $driveInfo.Name)
    }
} catch {
    Write-Warning ("Could not read free disk space for '{0}': {1}" -f $WorkRoot, $_.Exception.Message)
}

$memoryList = New-Object 'System.Collections.Generic.List[int]'
foreach ($part in $Configurations.Split(',')) {
    $trimmed = $part.Trim()
    if ($trimmed.Length -eq 0) { continue }
    $value = 0
    if (-not [int]::TryParse($trimmed, [ref]$value)) {
        throw "Invalid memory configuration '$trimmed' in -Configurations. Use comma-separated integers in GB, for example '2,3,4,8'."
    }
    if ($value -lt 1 -or $value -gt 128) {
        throw "Memory configuration '$value' GB is outside the supported range 1-128 GB."
    }
    if (-not $memoryList.Contains($value)) { $memoryList.Add($value) }
}
if ($memoryList.Count -eq 0) {
    throw '-Configurations did not contain any memory size.'
}

$guestCredential = $null
if (-not [string]::IsNullOrWhiteSpace($GuestUser)) {
    if ([string]::IsNullOrEmpty($GuestPassword)) {
        throw '-GuestPassword is required when -GuestUser is supplied.'
    }
    $securePassword = ConvertTo-SecureString -String $GuestPassword -AsPlainText -Force
    $guestCredential = New-Object System.Management.Automation.PSCredential($GuestUser, $securePassword)
} elseif (-not [string]::IsNullOrEmpty($GuestPassword)) {
    throw '-GuestUser is required when -GuestPassword is supplied.'
}

$screenshotScriptPath = Join-Path -Path $PSScriptRoot -ChildPath 'Get-FeatherVmScreenshot.ps1'
if (-not (Test-Path -LiteralPath $screenshotScriptPath -PathType Leaf)) {
    Write-Warning 'Get-FeatherVmScreenshot.ps1 was not found next to this script. Screenshot capture will be reported as NOT TESTED.'
    $screenshotScriptPath = $null
}
$measureScriptPath = Join-Path -Path $PSScriptRoot -ChildPath 'Measure-FeatherVM.ps1'
if (-not (Test-Path -LiteralPath $measureScriptPath -PathType Leaf)) {
    Write-Warning 'Measure-FeatherVM.ps1 was not found next to this script. Guest measurement will be reported as NOT TESTED.'
    $measureScriptPath = $null
}

$isoHash = $null
Write-Host 'Computing ISO SHA-256 (can take a minute for a multi-GB ISO)...'
try {
    $isoHash = (Get-FileHash -LiteralPath $resolvedIso -Algorithm SHA256 -ErrorAction Stop).Hash
} catch {
    Write-Warning ("Could not hash the ISO: {0}" -f $_.Exception.Message)
}
$isoRecord = [ordered]@{
    path             = $resolvedIso
    sizeBytes        = $isoItem.Length
    lastWriteTimeUtc = $isoItem.LastWriteTimeUtc.ToString('o')
    sha256           = $isoHash
}

$osCaption = $null
try { $osCaption = (Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).Caption } catch { }
$hostRecord = [ordered]@{
    computerName          = $env:COMPUTERNAME
    hypervisor            = 'Hyper-V'
    hyperVVersion         = [string]$vmHost.Version
    logicalProcessorCount = $vmHost.LogicalProcessorCount
    memoryCapacityBytes   = $vmHost.MemoryCapacity
    workRootFreeGB        = $freeGB
    powerShellVersion     = $PSVersionTable.PSVersion.ToString()
    osCaption             = $osCaption
}

# --- One configuration -----------------------------------------------------

function Invoke-FeatherVmConfiguration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][int]$MemoryGB,
        [Parameter(Mandatory)][string]$WorkRoot,
        [Parameter(Mandatory)][string]$IsoPath,
        [Parameter(Mandatory)]$IsoRecord,
        [Parameter(Mandatory)]$HostRecord,
        [Parameter(Mandatory)][int]$ScreenshotIntervalSeconds,
        [Parameter(Mandatory)][int]$TestTimeoutMinutes,
        $GuestCredential,
        [switch]$KeepVms,
        [switch]$Force,
        [string]$ScreenshotScriptPath,
        [string]$MeasureScriptPath
    )

    $startedAt = Get-Date
    $shortId = [guid]::NewGuid().ToString('N').Substring(0, 8)
    $vmName = '{0}{1}GB-{2}' -f $vmNamePrefix, $MemoryGB, $shortId
    $memoryBytes = [int64]$MemoryGB * 1GB
    $configDir = Join-Path -Path $WorkRoot -ChildPath ('{0}GB' -f $MemoryGB)
    $screenshotDir = Join-Path -Path $configDir -ChildPath 'screenshots'
    $vmConfigDir = Join-Path -Path $configDir -ChildPath 'vm'
    $vhdxPath = Join-Path -Path $configDir -ChildPath ('disk-{0}.vhdx' -f $shortId)
    $jsonPath = Join-Path -Path $configDir -ChildPath 'vm-matrix.json'
    $measurementLocalReport = Join-Path -Path $configDir -ChildPath ('measure-{0}.json' -f $shortId)

    if ($KeepVms -and $Force -and (Test-Path -LiteralPath $configDir)) {
        Write-Warning ("'{0}' will be deleted; a VM kept by an earlier run could be orphaned. Remove kept VMs first." -f $configDir)
    }
    if (Test-Path -LiteralPath $configDir) {
        if (-not $Force) {
            throw "Work folder '$configDir' already exists. Use -Force to delete and recreate it, or pick another -WorkRoot."
        }
        Remove-Item -LiteralPath $configDir -Recurse -Force
    }
    New-Item -ItemType Directory -Path $screenshotDir -Force | Out-Null
    New-Item -ItemType Directory -Path $vmConfigDir -Force | Out-Null

    $report = [ordered]@{
        schemaVersion   = $schemaVersion
        tool            = [ordered]@{ name = 'Invoke-FeatherVmMatrix'; version = $scriptVersion }
        reportKind      = 'Feather11 Hyper-V VM matrix run'
        runId           = $shortId
        status          = 'Preparing'
        configurationGB = $MemoryGB
        vmName          = $vmName
        startedAt       = $startedAt.ToString('o')
        finishedAt      = $null
        deadline        = $null
        exitReason      = $null
        runParameters   = [ordered]@{
            screenshotIntervalSeconds = $ScreenshotIntervalSeconds
            testTimeoutMinutes        = $TestTimeoutMinutes
            keepVms                   = [bool]$KeepVms
            force                     = [bool]$Force
            guestCredentialsSupplied  = ($null -ne $GuestCredential)
        }
        host            = $HostRecord
        iso             = $IsoRecord
        vmSettings      = [ordered]@{
            generation         = 2
            processorCount     = $processorCount
            memoryGB           = $MemoryGB
            memoryStartupBytes = $memoryBytes
            dynamicMemory      = $false
            vhdxPath           = $vhdxPath
            vhdxSizeGB         = $vhdxSizeGB
            vhdxType           = 'Dynamic'
            vmConfigDir        = $vmConfigDir
            secureBoot         = 'On'
            secureBootTemplate = 'MicrosoftWindows'
            checkpointType     = 'Disabled'
            dvdPath            = $IsoPath
            networkAdapter     = 'pending'
        }
        screenshots     = New-Object 'System.Collections.Generic.List[object]'
        samples         = New-Object 'System.Collections.Generic.List[object]'
        powerShellDirect = [ordered]@{
            attempted               = ($null -ne $GuestCredential)
            responsive              = $false
            guestComputerName       = $null
            lastProbeError          = $null
            measurementStatus       = if ($null -ne $GuestCredential) { 'Not started' } else { 'NOT TESTED (no guest credentials supplied)' }
            measurementStartedAt    = $null
            measurementFinishedAt   = $null
            reportFile              = $null
            guestReportedRamMB      = $null
            ramMatchesConfiguration = $null
            errors                  = New-Object 'System.Collections.Generic.List[string]'
        }
        observations    = [ordered]@{}
        notTested       = New-Object 'System.Collections.Generic.List[string]'
        errors          = New-Object 'System.Collections.Generic.List[string]'
        cleanup         = [ordered]@{
            attempted       = $false
            kept            = $false
            removedVm       = $false
            removedVhdx     = $false
            removedVmConfig = $false
            messages        = New-Object 'System.Collections.Generic.List[string]'
        }
    }

    $report.notTested.Add('Boot success: NOT TESTED. VM state and heartbeat are recorded, but this script never claims that Windows booted.')
    $report.notTested.Add('OOBE completion: NOT TESTED. Not observable from the host.')
    $report.notTested.Add('Desktop reached: NOT TESTED. Screenshots are raw evidence and are not analyzed.')
    $report.notTested.Add('Boot time: NOT TESTED. Measure it with a stopwatch as described in VM-TESTING.md.')
    if ($null -eq $GuestCredential) {
        $report.notTested.Add('Guest idle measurement: NOT TESTED. No guest credentials were supplied.')
    } elseif (-not $MeasureScriptPath) {
        $report.notTested.Add('Guest idle measurement: NOT TESTED. Measure-FeatherVM.ps1 was not found.')
    }

    Write-JsonFile -Path $jsonPath -Object $report
    Write-Host ("[{0}GB] Evidence folder: {1}" -f $MemoryGB, $configDir)

    $measurementJob = $null
    $vmStarted = $false
    $heartbeatObserved = $false
    $lastState = $null
    $deadline = $null

    try {
        Write-Host ("[{0}GB] Creating {1} GB dynamic VHDX..." -f $MemoryGB, $vhdxSizeGB)
        New-VHD -Path $vhdxPath -SizeBytes ([int64]$vhdxSizeGB * 1GB) -Dynamic -ErrorAction Stop | Out-Null

        Write-Host ("[{0}GB] Creating Generation 2 VM '{1}' with {0} GB static memory..." -f $MemoryGB, $vmName)
        New-VM -Name $vmName -Generation 2 -MemoryStartupBytes $memoryBytes -VHDPath $vhdxPath -Path $vmConfigDir -ErrorAction Stop | Out-Null
        Set-VMProcessor -VMName $vmName -Count $processorCount -ErrorAction Stop | Out-Null
        Set-VMMemory -VMName $vmName -StartupBytes $memoryBytes -DynamicMemoryEnabled $false -MinimumBytes $memoryBytes -MaximumBytes $memoryBytes -ErrorAction Stop | Out-Null
        Set-VM -Name $vmName -CheckpointType Disabled -AutomaticStartAction Nothing -AutomaticStopAction TurnOff -ErrorAction Stop | Out-Null
        Add-VMDvdDrive -VMName $vmName -Path $IsoPath -ErrorAction Stop | Out-Null
        $dvdDrive = Get-VMDvdDrive -VMName $vmName -ErrorAction Stop
        Set-VMFirmware -VMName $vmName -EnableSecureBoot On -SecureBootTemplate 'MicrosoftWindows' -FirstBootDevice $dvdDrive -ErrorAction Stop | Out-Null

        $defaultSwitch = Get-VMSwitch -Name 'Default Switch' -ErrorAction SilentlyContinue
        if ($defaultSwitch) {
            Add-VMNetworkAdapter -VMName $vmName -SwitchName $defaultSwitch.Name -ErrorAction Stop | Out-Null
            $report.vmSettings.networkAdapter = $defaultSwitch.Name
        } else {
            $report.vmSettings.networkAdapter = 'none (no Default Switch found; PowerShell Direct does not need one)'
        }

        $deadline = (Get-Date).AddMinutes($TestTimeoutMinutes)
        $report.deadline = $deadline.ToString('o')
        $report.status = 'Capturing'
        Write-JsonFile -Path $jsonPath -Object $report

        Write-Host ("[{0}GB] Starting VM. Capturing every {1} s for up to {2} min." -f $MemoryGB, $ScreenshotIntervalSeconds, $TestTimeoutMinutes)
        Start-VM -Name $vmName -ErrorAction Stop | Out-Null
        $vmStarted = $true

        $shotIndex = 0
        $offStreak = 0

        while ($true) {
            $sampleStartedAt = Get-Date
            if ($sampleStartedAt -ge $deadline) {
                $report.exitReason = 'TestTimeoutMinutes reached'
                break
            }

            $vm = Get-VM -Name $vmName -ErrorAction SilentlyContinue
            if ($null -eq $vm) {
                $report.exitReason = 'VM disappeared during the run'
                break
            }
            $state = [string]$vm.State
            $lastState = $state
            if ($state -eq 'Off') {
                $offStreak++
                if ($offStreak -ge 2) {
                    $report.exitReason = 'VM powered off'
                    break
                }
            } else {
                $offStreak = 0
            }

            $heartbeat = $null
            try {
                $heartbeatService = Get-VMIntegrationService -VMName $vmName -Name 'Heartbeat' -ErrorAction Stop
                if ($heartbeatService) { $heartbeat = [string]$heartbeatService.PrimaryStatusDescription }
            } catch { }
            if ($heartbeat -eq 'OK') { $heartbeatObserved = $true }

            $sample = [ordered]@{
                timestamp        = (Get-Date).ToString('o')
                vmState          = $state
                vmStatus         = [string]$vm.Status
                heartbeat        = $heartbeat
                uptimeSeconds    = if ($state -eq 'Running') { [math]::Round($vm.Uptime.TotalSeconds) } else { $null }
                cpuUsagePercent  = $vm.CPUUsage
                memoryAssignedMB = [math]::Round($vm.MemoryAssigned / 1MB)
                memoryDemandMB   = [math]::Round($vm.MemoryDemand / 1MB)
                screenshot       = $null
                screenshotError  = $null
            }

            if ($state -eq 'Running') {
                $shotIndex++
                $shotPath = Join-Path -Path $screenshotDir -ChildPath ('shot-{0:D4}-{1}.png' -f $shotIndex, (Get-Date -Format 'yyyyMMdd-HHmmss'))
                try {
                    if (-not $ScreenshotScriptPath) { throw 'Get-FeatherVmScreenshot.ps1 is not available.' }
                    & $ScreenshotScriptPath -VMName $vmName -OutputPath $shotPath | Out-Null
                    if (-not (Test-Path -LiteralPath $shotPath)) { throw 'The screenshot script finished but no PNG was written.' }
                    $sample.screenshot = $shotPath
                    $report.screenshots.Add([ordered]@{
                        timestamp = (Get-Date).ToString('o')
                        path      = $shotPath
                        bytes     = (Get-Item -LiteralPath $shotPath).Length
                        width     = 320
                        height    = 240
                    })
                } catch {
                    $sample.screenshotError = $_.Exception.Message
                }
            }

            # Probe PowerShell Direct only while the guest heartbeat looks alive,
            # and at most until the measurement job has been started.
            if ($GuestCredential -and -not $report.powerShellDirect.responsive -and $state -eq 'Running' -and $heartbeat -eq 'OK') {
                try {
                    $guestName = Invoke-Command -VMName $vmName -Credential $GuestCredential -ScriptBlock { $env:COMPUTERNAME } -ErrorAction Stop
                    $report.powerShellDirect.responsive = $true
                    $report.powerShellDirect.guestComputerName = [string]$guestName
                    $report.powerShellDirect.lastProbeError = $null
                    Write-Host ("[{0}GB] Guest answered PowerShell Direct." -f $MemoryGB)

                    if ($MeasureScriptPath) {
                        $measurementJob = Start-Job -ScriptBlock {
                            param($vmName, $userName, $plainPassword, $localScript, $remoteScript, $remoteReport, $localReport)
                            $session = $null
                            try {
                                # Rebuild the credential: PSCredential does not survive
                                # job argument serialization reliably.
                                $securePassword = ConvertTo-SecureString -String $plainPassword -AsPlainText -Force
                                $credential = New-Object System.Management.Automation.PSCredential($userName, $securePassword)
                                $session = New-PSSession -VMName $vmName -Credential $credential -ErrorAction Stop
                                Invoke-Command -Session $session -ScriptBlock {
                                    param($directory)
                                    if (-not (Test-Path -LiteralPath $directory)) { New-Item -ItemType Directory -Path $directory -Force | Out-Null }
                                } -ArgumentList 'C:\VM' -ErrorAction Stop
                                Copy-Item -Path $localScript -Destination $remoteScript -ToSession $session -Force -ErrorAction Stop
                                Invoke-Command -Session $session -ScriptBlock {
                                    param($scriptPath, $reportPath)
                                    $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -OutputPath $reportPath 2>&1
                                    if ($LASTEXITCODE -ne 0) {
                                        throw ("Measure-FeatherVM.ps1 failed with exit code {0}: {1}" -f $LASTEXITCODE, ($output -join ' '))
                                    }
                                } -ArgumentList $remoteScript, $remoteReport -ErrorAction Stop
                                Copy-Item -Path $remoteReport -Destination $localReport -FromSession $session -Force -ErrorAction Stop
                                return $localReport
                            } finally {
                                if ($session) { Remove-PSSession -Session $session -ErrorAction SilentlyContinue }
                            }
                        } -ArgumentList $vmName, $GuestCredential.UserName, $GuestCredential.GetNetworkCredential().Password, $MeasureScriptPath, 'C:\VM\Measure-FeatherVM.ps1', 'C:\VM\feather-measure.json', $measurementLocalReport
                        $report.powerShellDirect.measurementStatus = 'running'
                        $report.powerShellDirect.measurementStartedAt = (Get-Date).ToString('o')
                        Write-Host ("[{0}GB] Measure-FeatherVM.ps1 started in the guest as background job {1}." -f $MemoryGB, $measurementJob.Id)
                    } else {
                        $report.powerShellDirect.measurementStatus = 'NOT TESTED (Measure-FeatherVM.ps1 not found)'
                    }
                } catch {
                    $report.powerShellDirect.lastProbeError = $_.Exception.Message
                }
            }

            $report.samples.Add($sample)
            Write-JsonFile -Path $jsonPath -Object $report

            $nextSampleAt = $sampleStartedAt.AddSeconds($ScreenshotIntervalSeconds)
            $sleepSeconds = [math]::Ceiling(($nextSampleAt - (Get-Date)).TotalSeconds)
            if ($sleepSeconds -gt 0) {
                $remainingSeconds = [math]::Ceiling(($deadline - (Get-Date)).TotalSeconds)
                $sleepSeconds = [math]::Min($sleepSeconds, [math]::Max(1, $remainingSeconds))
                Start-Sleep -Seconds ([int]$sleepSeconds)
            }
        }

        if ($measurementJob) {
            $waitSeconds = 0
            if ($null -ne $deadline) {
                $waitSeconds = [math]::Max(0, [math]::Floor(($deadline - (Get-Date)).TotalSeconds))
            }
            $completedJob = $null
            if ($waitSeconds -gt 0) {
                $completedJob = Wait-Job -Job $measurementJob -Timeout ([int]$waitSeconds)
            }
            if ($null -eq $completedJob -and $measurementJob.State -eq 'Running') {
                Stop-Job -Job $measurementJob -ErrorAction SilentlyContinue
                $report.powerShellDirect.measurementStatus = 'timed out (TestTimeoutMinutes reached)'
            }
            Receive-Job -Job $measurementJob -ErrorAction SilentlyContinue | Out-Null
            foreach ($jobError in @($measurementJob.ChildJobs[0].Error)) {
                $report.powerShellDirect.errors.Add([string]$jobError)
            }
            $report.powerShellDirect.measurementFinishedAt = (Get-Date).ToString('o')

            if (Test-Path -LiteralPath $measurementLocalReport) {
                $report.powerShellDirect.reportFile = $measurementLocalReport
                if ($report.powerShellDirect.measurementStatus -eq 'running') {
                    $report.powerShellDirect.measurementStatus = 'completed'
                }
                try {
                    $guestReport = Get-Content -LiteralPath $measurementLocalReport -Raw | ConvertFrom-Json
                    $guestRam = Get-PropertyValue -Object (Get-PropertyValue -Object (Get-PropertyValue -Object $guestReport 'vmHardwareAssumptions') 'observed') 'totalVisibleRamMB'
                    if ($null -ne $guestRam) {
                        $report.powerShellDirect.guestReportedRamMB = $guestRam
                        $report.powerShellDirect.ramMatchesConfiguration = ([math]::Abs([double]$guestRam - ($MemoryGB * 1024)) -le 128)
                    }
                } catch {
                    $report.powerShellDirect.errors.Add('Could not parse the guest report: ' + $_.Exception.Message)
                }
            } elseif ($report.powerShellDirect.measurementStatus -eq 'running') {
                $report.powerShellDirect.measurementStatus = 'failed (no report copied out)'
            }

            Remove-Job -Job $measurementJob -Force -ErrorAction SilentlyContinue
            $measurementJob = $null
        }
    } catch {
        $report.status = 'Failed'
        $report.exitReason = 'Error: ' + $_.Exception.Message
        $report.errors.Add($_.Exception.Message)
        Write-Warning ("[{0}GB] {1}" -f $MemoryGB, $_.Exception.Message)
    } finally {
        if ($measurementJob) {
            Stop-Job -Job $measurementJob -ErrorAction SilentlyContinue
            Remove-Job -Job $measurementJob -Force -ErrorAction SilentlyContinue
            $measurementJob = $null
        }

        $report.finishedAt = (Get-Date).ToString('o')
        $report.cleanup.attempted = $true

        if ($KeepVms) {
            $report.cleanup.kept = $true
            $report.cleanup.messages.Add(("VM '{0}' and VHDX '{1}' were kept (-KeepVms)." -f $vmName, $vhdxPath))
        } else {
            try {
                $existingVm = Get-VM -Name $vmName -ErrorAction SilentlyContinue
                if ($existingVm) {
                    if (-not (Test-FeatherVmName -Name $existingVm.Name)) {
                        throw ("Refusing to touch VM '{0}': the name does not start with '{1}'." -f $existingVm.Name, $vmNamePrefix)
                    }
                    if ($existingVm.State -ne 'Off') {
                        Stop-VM -Name $existingVm.Name -TurnOff -Force -ErrorAction Stop | Out-Null
                    }
                    Remove-VM -Name $existingVm.Name -Force -ErrorAction Stop
                    $report.cleanup.removedVm = $true
                }
            } catch {
                $report.cleanup.messages.Add('VM cleanup failed: ' + $_.Exception.Message)
            }

            if (Test-Path -LiteralPath $vhdxPath) {
                try {
                    $resolvedVhdx = (Resolve-Path -LiteralPath $vhdxPath).ProviderPath
                    $resolvedConfigDir = (Resolve-Path -LiteralPath $configDir).ProviderPath
                    if (-not $resolvedVhdx.StartsWith($resolvedConfigDir + [System.IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
                        throw "Refusing to delete '$resolvedVhdx': it is outside '$resolvedConfigDir'."
                    }
                    if ((Split-Path -Path $resolvedVhdx -Leaf) -notlike 'disk-*.vhdx') {
                        throw "Refusing to delete '$resolvedVhdx': unexpected file name."
                    }
                    Remove-Item -LiteralPath $resolvedVhdx -Force -ErrorAction Stop
                    $report.cleanup.removedVhdx = $true
                } catch {
                    $report.cleanup.messages.Add('VHDX cleanup failed: ' + $_.Exception.Message)
                }
            }

            if (Test-Path -LiteralPath $vmConfigDir) {
                try {
                    Remove-Item -LiteralPath $vmConfigDir -Recurse -Force -ErrorAction Stop
                    $report.cleanup.removedVmConfig = $true
                } catch {
                    $report.cleanup.messages.Add('VM configuration folder cleanup failed: ' + $_.Exception.Message)
                }
            }
        }
    }

    if ($null -ne $GuestCredential) {
        if (-not $report.powerShellDirect.responsive) {
            $report.notTested.Add('Guest idle measurement: NOT TESTED. The guest never answered PowerShell Direct.')
        } elseif ($MeasureScriptPath -and -not (Test-Path -LiteralPath $measurementLocalReport)) {
            $report.notTested.Add('Guest idle measurement: NOT TESTED. No measurement report was copied out.')
        }
    }

    if ($report.status -ne 'Failed') { $report.status = 'Completed' }
    $report.observations = [ordered]@{
        vmStarted                         = $vmStarted
        lastVmState                       = $lastState
        heartbeatObserved                 = $heartbeatObserved
        screenshotsCaptured               = $report.screenshots.Count
        guestResponsiveToPowerShellDirect = $report.powerShellDirect.responsive
        guestMeasurementReportCopied      = (Test-Path -LiteralPath $measurementLocalReport)
        bootSuccess                       = 'NOT CLAIMED'
        oobeCompleted                     = 'NOT TESTED'
        desktopReached                    = 'NOT TESTED'
        bootTime                          = 'NOT TESTED'
    }
    Write-JsonFile -Path $jsonPath -Object $report

    Write-Host ("[{0}GB] Done: {1}. Samples: {2}, screenshots: {3}. Evidence: {4}" -f $MemoryGB, $report.status, $report.samples.Count, $report.screenshots.Count, $jsonPath)

    return [pscustomobject]@{
        ConfigurationGB   = $MemoryGB
        VmName            = $vmName
        Status            = $report.status
        ExitReason        = $report.exitReason
        Samples           = $report.samples.Count
        Screenshots       = $report.screenshots.Count
        HeartbeatObserved = $heartbeatObserved
        Measurement       = $report.powerShellDirect.measurementStatus
        ReportFile        = $jsonPath
    }
}

# --- Main ------------------------------------------------------------------

Write-Host ''
Write-Host 'Feather11 Hyper-V VM matrix'
Write-Host ("  ISO:       {0}" -f $resolvedIso)
Write-Host ("  Work root: {0}" -f $WorkRoot)
Write-Host ("  Configs:   {0} GB" -f ($memoryList -join ', '))
Write-Host ("  Timeout:   {0} min per configuration" -f $TestTimeoutMinutes)
Write-Host '  This harness captures evidence only. It does not claim a boot success.'

$results = New-Object 'System.Collections.Generic.List[object]'
$failures = New-Object 'System.Collections.Generic.List[string]'

foreach ($memoryGB in $memoryList) {
    Write-Host ''
    Write-Host ('=== {0} GB configuration ===' -f $memoryGB)
    try {
        $summary = Invoke-FeatherVmConfiguration -MemoryGB $memoryGB -WorkRoot $WorkRoot -IsoPath $resolvedIso `
            -IsoRecord $isoRecord -HostRecord $hostRecord -ScreenshotIntervalSeconds $ScreenshotIntervalSeconds `
            -TestTimeoutMinutes $TestTimeoutMinutes -GuestCredential $guestCredential -KeepVms:$KeepVms -Force:$Force `
            -ScreenshotScriptPath $screenshotScriptPath -MeasureScriptPath $measureScriptPath
        $results.Add($summary)
        if ($summary.Status -eq 'Failed') {
            $failures.Add(('{0} GB: {1}' -f $memoryGB, $summary.ExitReason))
        }
    } catch {
        $failures.Add(('{0} GB: {1}' -f $memoryGB, $_.Exception.Message))
        Write-Warning ('[{0}GB] {1}' -f $memoryGB, $_.Exception.Message)
    }
}

Write-Host ''
Write-Host 'Matrix summary:'
if ($results.Count -eq 0) {
    Write-Host '  No configuration finished.'
}
foreach ($result in $results) {
    Write-Host ('  {0,3} GB  VM {1}  status {2}  samples {3}  screenshots {4}  heartbeat {5}  measurement: {6}' -f $result.ConfigurationGB, $result.VmName, $result.Status, $result.Samples, $result.Screenshots, $result.HeartbeatObserved, $result.Measurement)
}
Write-Host ''
Write-Host 'NOT TESTED: this harness does not claim a boot success, OOBE completion, a reached desktop or a boot time.'
Write-Host 'Review the PNG screenshots and vm-matrix.json by hand before filling any results table (feather/docs/VM-TESTING.md).'

if ($failures.Count -gt 0) {
    throw ('{0} configuration(s) failed: {1}' -f $failures.Count, ($failures -join '; '))
}
