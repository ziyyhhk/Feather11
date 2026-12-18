#Requires -Version 5.1
<#
.SYNOPSIS
    Measures idle memory, CPU and system footprint of Feather11 inside a guest VM.

.DESCRIPTION
    Read-only companion to feather/docs/VM-TESTING.md. The script waits for a
    warmup period, samples performance counters at a fixed interval and writes a
    single JSON report with summary statistics and the raw sample arrays.

    It does not change system settings, stop services or delete user data. The
    only file it creates is the JSON report (and its folder when needed).

.PARAMETER WarmupSeconds
    Seconds to wait before sampling starts. Default: 600.

.PARAMETER SampleSeconds
    Length of the sampling window in seconds. Default: 600.

.PARAMETER IntervalSeconds
    Target delay between samples in seconds. Default: 5.

.PARAMETER OutputPath
    JSON report path. Default: FeatherVM-<host>-<timestamp>.json in the current
    directory.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\Measure-FeatherVM.ps1 -OutputPath C:\VM\feather11-balanced.json

.NOTES
    Run elevated in the guest, leave the VM untouched while it runs, and use
    English performance counter names (the script fails cleanly otherwise).
#>
[CmdletBinding()]
param(
    [ValidateRange(0, 86400)]
    [int]$WarmupSeconds = 600,

    [ValidateRange(1, 86400)]
    [int]$SampleSeconds = 600,

    [ValidateRange(1, 3600)]
    [int]$IntervalSeconds = 5,

    [string]$OutputPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptVersion = '1.0.0'
$schemaVersion = 1
$requiredCounterPaths = @(
    '\Memory\Committed Bytes',
    '\Memory\Available MBytes',
    '\Processor(_Total)\% Processor Time'
)
$requiredCounterSuffixes = @(
    '\memory\committed bytes',
    '\memory\available mbytes',
    '\processor(_total)\% processor time'
)
$oneMegabyte = 1048576
$expectedVCpu = 4
$expectedRamMB = 4096
$comparisonRamMB = 8192
$expectedDiskGB = 64
$ramToleranceMB = 128

function Get-PropertyValue {
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    $property = $Object.PSObject.Properties[$Name]
    if ($null -eq $property) { return $null }
    return $property.Value
}

function Measure-ValueSet {
    param($Values)
    $numbers = @($Values | Where-Object { $null -ne $_ } | ForEach-Object { [double]$_ })
    if ($numbers.Count -eq 0) {
        return [ordered]@{ samples = 0; average = $null; min = $null; max = $null; last = $null }
    }
    $measure = $numbers | Measure-Object -Average -Minimum -Maximum
    return [ordered]@{
        samples = $numbers.Count
        average = [math]::Round([double]$measure.Average, 2)
        min     = [math]::Round([double]$measure.Minimum, 2)
        max     = [math]::Round([double]$measure.Maximum, 2)
        last    = [math]::Round([double]$numbers[$numbers.Count - 1], 2)
    }
}

function Get-CounterSampleValue {
    param($CounterSample, [string]$PathSuffix)
    if ($null -eq $CounterSample) { throw "Get-Counter returned no sample for '$PathSuffix'." }
    $samples = Get-PropertyValue -Object $CounterSample -Name 'CounterSamples'
    foreach ($sample in @($samples)) {
        $path = [string](Get-PropertyValue -Object $sample -Name 'Path')
        if ($path -and $path.ToLowerInvariant().EndsWith($PathSuffix.ToLowerInvariant())) {
            return [double](Get-PropertyValue -Object $sample -Name 'CookedValue')
        }
    }
    throw "The counter '$PathSuffix' was not returned by Get-Counter."
}

function Get-StartupApprovedState {
    param([string]$ApprovedKey, [string]$ValueName)
    if (-not $ApprovedKey -or -not (Test-Path -LiteralPath $ApprovedKey)) { return $null }
    $item = Get-ItemProperty -LiteralPath $ApprovedKey -Name $ValueName -ErrorAction SilentlyContinue
    $bytes = Get-PropertyValue -Object $item -Name $ValueName
    if ($bytes -is [byte[]] -and $bytes.Length -gt 0) {
        # StartupApproved stores a binary blob. An even first byte means enabled,
        # an odd one means disabled (for example 02/06 enabled, 03/07 disabled).
        return (($bytes[0] -band 1) -eq 0)
    }
    return $null
}

function Get-StartupEntryList {
    $entries = New-Object 'System.Collections.Generic.List[object]'
    $runLocations = @(
        [ordered]@{ source = 'HKLM Run';          key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run';            approved = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' },
        [ordered]@{ source = 'HKLM Run (32-bit)'; key = 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Run'; approved = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32' },
        [ordered]@{ source = 'HKLM RunOnce';          key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce';            approved = $null },
        [ordered]@{ source = 'HKLM RunOnce (32-bit)'; key = 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\RunOnce'; approved = $null },
        [ordered]@{ source = 'HKCU Run';          key = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run';            approved = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' },
        [ordered]@{ source = 'HKCU RunOnce';          key = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce';            approved = $null }
    )
    foreach ($location in $runLocations) {
        if (-not (Test-Path -LiteralPath $location.key)) { continue }
        $item = Get-ItemProperty -LiteralPath $location.key -ErrorAction SilentlyContinue
        if ($null -eq $item) { continue }
        foreach ($property in $item.PSObject.Properties) {
            if ($property.Name -like 'PS*') { continue }
            $approvedState = Get-StartupApprovedState -ApprovedKey $location.approved -ValueName $property.Name
            $enabled = if ($null -eq $approvedState) { $true } else { [bool]$approvedState }
            $entries.Add([ordered]@{
                source  = $location.source
                name    = $property.Name
                command = [string]$property.Value
                enabled = $enabled
            })
        }
    }
    $startupFolders = @(
        [ordered]@{ source = 'Common Startup folder'; path = [Environment]::GetFolderPath('CommonStartup'); approved = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder' },
        [ordered]@{ source = 'User Startup folder';   path = [Environment]::GetFolderPath('Startup');       approved = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder' }
    )
    foreach ($folder in $startupFolders) {
        if (-not $folder.path -or -not (Test-Path -LiteralPath $folder.path)) { continue }
        foreach ($file in @(Get-ChildItem -LiteralPath $folder.path -File -ErrorAction SilentlyContinue)) {
            $approvedState = Get-StartupApprovedState -ApprovedKey $folder.approved -ValueName $file.Name
            $enabled = if ($null -eq $approvedState) { $true } else { [bool]$approvedState }
            $entries.Add([ordered]@{
                source  = $folder.source
                name    = $file.Name
                command = $file.FullName
                enabled = $enabled
            })
        }
    }
    return $entries.ToArray()
}

if ($env:OS -ne 'Windows_NT') {
    throw 'Measure-FeatherVM.ps1 must run inside the Windows 11 guest.'
}

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
$isElevated = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

$warnings = New-Object 'System.Collections.Generic.List[string]'
if (-not $isElevated) {
    $warnings.Add('Not running elevated. Counters usually still work, but run elevated for comparable results.')
}

# Resolve the report path first so an invalid path fails before a long run.
if ([string]::IsNullOrWhiteSpace($OutputPath)) {
    $OutputPath = Join-Path -Path (Get-Location).Path -ChildPath ('FeatherVM-{0}-{1}.json' -f $env:COMPUTERNAME, (Get-Date -Format 'yyyyMMdd-HHmmss'))
}
$outputFullPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
$outputDirectory = Split-Path -Path $outputFullPath -Parent
if (-not [System.IO.Directory]::Exists($outputDirectory)) {
    New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
}

$startTimestamp = Get-Date
$osInfo = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
if ($null -eq $osInfo) {
    throw 'Win32_OperatingSystem is unavailable. Is this a Windows 11 guest?'
}

Write-Host ("Measure-FeatherVM {0} on {1}" -f $scriptVersion, $env:COMPUTERNAME)
Write-Host ("OS:      {0} (build {1})" -f (Get-PropertyValue -Object $osInfo -Name 'Caption'), (Get-PropertyValue -Object $osInfo -Name 'BuildNumber'))
Write-Host ("Output:  {0}" -f $outputFullPath)
Write-Host ("Timing:  {0} s warmup + {1} s sampling, {2} s interval" -f $WarmupSeconds, $SampleSeconds, $IntervalSeconds)

# Fail fast, before the warmup, when the required counters are not readable.
Write-Host 'Checking required performance counters...'
try {
    $counterProbe = Get-Counter -Counter $requiredCounterPaths -MaxSamples 1 -ErrorAction Stop
} catch {
    throw ("Required performance counters are unavailable: {0}`nNo report was written. Make sure the counter registry is healthy (an elevated 'lodctr /r' can rebuild it) and that the counter names are English, then retry." -f $_.Exception.Message)
}
foreach ($suffix in $requiredCounterSuffixes) {
    Get-CounterSampleValue -CounterSample $counterProbe -PathSuffix $suffix | Out-Null
}

$plannedSamples = [math]::Max(1, [int][math]::Floor($SampleSeconds / $IntervalSeconds))

if ($WarmupSeconds -gt 0) {
    Write-Host ("Warmup: waiting {0} s before sampling. Do not interact with the VM." -f $WarmupSeconds)
    Start-Sleep -Seconds $WarmupSeconds
}

$sampleTimestamps = New-Object 'System.Collections.Generic.List[datetime]'
$cpuPercent = New-Object 'System.Collections.Generic.List[double]'
$availableMBytes = New-Object 'System.Collections.Generic.List[double]'
$committedBytes = New-Object 'System.Collections.Generic.List[double]'
$standbyCacheBytes = New-Object 'System.Collections.Generic.List[object]'
$cacheBytes = New-Object 'System.Collections.Generic.List[object]'
$processCounts = New-Object 'System.Collections.Generic.List[int]'
$runningServiceCounts = New-Object 'System.Collections.Generic.List[int]'

$samplingStart = Get-Date
$samplingDeadline = $samplingStart.AddSeconds($SampleSeconds)
$sampleIndex = 0
$standbyWarningAdded = $false

while ((Get-Date) -lt $samplingDeadline) {
    $sampleIndex++
    $iterationStart = Get-Date
    try {
        $counterSample = Get-Counter -Counter $requiredCounterPaths -MaxSamples 1 -ErrorAction Stop
    } catch {
        throw ("Performance counters stopped responding during sampling: {0}`nNo report was written." -f $_.Exception.Message)
    }
    $cpuPercent.Add((Get-CounterSampleValue -CounterSample $counterSample -PathSuffix '\processor(_total)\% processor time'))
    $availableMBytes.Add((Get-CounterSampleValue -CounterSample $counterSample -PathSuffix '\memory\available mbytes'))
    $committedBytes.Add((Get-CounterSampleValue -CounterSample $counterSample -PathSuffix '\memory\committed bytes'))

    # Standby/cache detail comes from CIM to avoid a second (slow) counter query.
    $perfMemory = $null
    try {
        $perfMemory = Get-CimInstance Win32_PerfRawData_PerfOS_Memory -ErrorAction Stop
    } catch {
        if (-not $standbyWarningAdded) {
            $warnings.Add('Win32_PerfRawData_PerfOS_Memory is unavailable; standby and cache values are null.')
            $standbyWarningAdded = $true
        }
    }
    if ($null -ne $perfMemory) {
        $standbyParts = @()
        foreach ($name in @('StandbyCacheCoreBytes', 'StandbyCacheNormalPriorityBytes', 'StandbyCacheReserveBytes')) {
            $part = Get-PropertyValue -Object $perfMemory -Name $name
            if ($null -ne $part) { $standbyParts += [double]$part }
        }
        if ($standbyParts.Count -gt 0) {
            $standbyCacheBytes.Add([double](($standbyParts | Measure-Object -Sum).Sum))
        } else {
            $standbyCacheBytes.Add($null)
        }
        $cacheBytes.Add((Get-PropertyValue -Object $perfMemory -Name 'CacheBytes'))
    } else {
        $standbyCacheBytes.Add($null)
        $cacheBytes.Add($null)
    }

    $processCounts.Add(@(Get-Process -ErrorAction SilentlyContinue).Count)
    $runningServiceCounts.Add(@(Get-Service -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Running' }).Count)
    $sampleTimestamps.Add($iterationStart)

    $percentComplete = [math]::Min(100, [int](100 * $sampleIndex / $plannedSamples))
    Write-Progress -Activity 'Measuring Feather11 idle behaviour' -Status ("Sample {0} of about {1} (CPU {2:N1} %)" -f $sampleIndex, $plannedSamples, $cpuPercent[$cpuPercent.Count - 1]) -PercentComplete $percentComplete

    $iterationSeconds = ((Get-Date) - $iterationStart).TotalSeconds
    $remainingSeconds = $IntervalSeconds - $iterationSeconds
    if ($remainingSeconds -gt 0) {
        Start-Sleep -Milliseconds ([int]($remainingSeconds * 1000))
    }
}
Write-Progress -Activity 'Measuring Feather11 idle behaviour' -Completed
$samplingEnd = Get-Date

if ($sampleIndex -eq 0) {
    throw 'No samples were collected. The report was not written.'
}

$startupEntries = @(Get-StartupEntryList)
$pageFiles = @(Get-CimInstance Win32_PageFileUsage -ErrorAction SilentlyContinue | ForEach-Object {
    [ordered]@{
        name           = Get-PropertyValue -Object $_ -Name 'Name'
        allocatedMB    = Get-PropertyValue -Object $_ -Name 'AllocatedBaseSize'
        currentUsageMB = Get-PropertyValue -Object $_ -Name 'CurrentUsage'
        peakUsageMB    = Get-PropertyValue -Object $_ -Name 'PeakUsage'
    }
})

$hiberfileBytes = $null
$hiberfileItem = Get-Item -LiteralPath (Join-Path $env:SystemDrive 'hiberfil.sys') -Force -ErrorAction SilentlyContinue
if ($null -ne $hiberfileItem) { $hiberfileBytes = $hiberfileItem.Length }

$systemDrive = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction SilentlyContinue
if ($null -eq $systemDrive) {
    throw 'Win32_LogicalDisk did not return C:. The report was not written.'
}
$systemDriveSizeRaw = Get-PropertyValue -Object $systemDrive -Name 'Size'
$systemDriveFreeRaw = Get-PropertyValue -Object $systemDrive -Name 'FreeSpace'
if ($null -eq $systemDriveSizeRaw -or $null -eq $systemDriveFreeRaw) {
    throw 'C: size or free space is unavailable. The report was not written.'
}
$systemDriveSizeBytes = [int64]$systemDriveSizeRaw
$systemDriveFreeBytes = [int64]$systemDriveFreeRaw
$systemDriveUsedBytes = $systemDriveSizeBytes - $systemDriveFreeBytes
$systemDriveSizeGB = [math]::Round($systemDriveSizeBytes / 1GB, 1)

$processorItems = @(Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue)
$logicalProcessors = $null
$processorName = $null
if ($processorItems.Count -gt 0) {
    $logicalProcessors = ($processorItems | Measure-Object -Property NumberOfLogicalProcessors -Sum).Sum
    $processorName = Get-PropertyValue -Object $processorItems[0] -Name 'Name'
}

$computerSystem = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
$hypervisorVendor = Get-PropertyValue -Object $computerSystem -Name 'Manufacturer'
$hypervisorModel = Get-PropertyValue -Object $computerSystem -Name 'Model'

$totalRamMB = $null
$visibleMemoryKB = Get-PropertyValue -Object $osInfo -Name 'TotalVisibleMemorySize'
if ($null -ne $visibleMemoryKB) { $totalRamMB = [math]::Round([double]$visibleMemoryKB / 1024) }

$firmwareType = [Environment]::GetEnvironmentVariable('firmware_type')

$activePowerPlan = $null
try {
    $powerCfgOutput = @(powercfg /getactivescheme 2>$null)
    $powerMatch = [regex]::Match(($powerCfgOutput -join ' '), '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})')
    if ($powerMatch.Success) { $activePowerPlan = $powerMatch.Groups[1].Value }
} catch {
    $warnings.Add('Could not read the active power plan.')
}

$displayVersion = $null
$ubr = $null
$currentVersionKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
if (Test-Path -LiteralPath $currentVersionKey) {
    $versionInfo = Get-ItemProperty -LiteralPath $currentVersionKey -ErrorAction SilentlyContinue
    $displayVersion = Get-PropertyValue -Object $versionInfo -Name 'DisplayVersion'
    $ubr = Get-PropertyValue -Object $versionInfo -Name 'UBR'
}
$buildNumber = Get-PropertyValue -Object $osInfo -Name 'BuildNumber'
$buildFull = if ($buildNumber -and $null -ne $ubr) { "$buildNumber.$ubr" } else { $buildNumber }

$lastBootUpTime = Get-PropertyValue -Object $osInfo -Name 'LastBootUpTime'
$uptimeSecondsAtStart = $null
if ($lastBootUpTime -is [datetime]) {
    $uptimeSecondsAtStart = [math]::Round(((Get-Date) - $lastBootUpTime).TotalSeconds)
}

$committedMBValues = @($committedBytes | ForEach-Object { $_ / $oneMegabyte })
$standbyMBValues = @($standbyCacheBytes | ForEach-Object { if ($null -eq $_) { $null } else { $_ / $oneMegabyte } })
$cacheMBValues = @($cacheBytes | ForEach-Object { if ($null -eq $_) { $null } else { $_ / $oneMegabyte } })

$cpuStats = Measure-ValueSet -Values $cpuPercent.ToArray()
$availableStats = Measure-ValueSet -Values $availableMBytes.ToArray()
$committedStats = Measure-ValueSet -Values $committedMBValues
$standbyStats = Measure-ValueSet -Values $standbyMBValues
$cacheStats = Measure-ValueSet -Values $cacheMBValues
$processStats = Measure-ValueSet -Values $processCounts.ToArray()
$serviceStats = Measure-ValueSet -Values $runningServiceCounts.ToArray()

$vcpuMatches = $null
if ($null -ne $logicalProcessors) { $vcpuMatches = ([int]$logicalProcessors -eq $expectedVCpu) }
$ramWithinTolerance = $null
if ($null -ne $totalRamMB) {
    $ramWithinTolerance = (([math]::Abs($totalRamMB - $expectedRamMB) -le $ramToleranceMB) -or ([math]::Abs($totalRamMB - $comparisonRamMB) -le $ramToleranceMB))
}
$diskNearExpected = $null
if ($systemDriveSizeBytes -gt 0) {
    $diskNearExpected = (($systemDriveSizeGB -ge ($expectedDiskGB - 6)) -and ($systemDriveSizeGB -le ($expectedDiskGB + 2)))
}

$vmHardwareAssumptions = [ordered]@{
    purpose = 'The same VM settings must be used for the Tiny11 baseline and Feather11. The guest can observe only some of them; confirm the rest on the host before reporting numbers.'
    expected = [ordered]@{
        hypervisor                     = 'Hyper-V Generation 2, or a VMware/VirtualBox equivalent'
        vcpu                           = $expectedVCpu
        ramMB                          = $expectedRamMB
        comparisonRamMB                = $comparisonRamMB
        diskGB                         = $expectedDiskGB
        firmware                       = 'UEFI'
        dynamicMemory                  = $false
        checkpointsDuringMeasurement   = $false
        identicalSettingsForBothImages = $true
    }
    observed = [ordered]@{
        hypervisorManufacturer = $hypervisorVendor
        hypervisorModel        = $hypervisorModel
        processorName          = $processorName
        logicalProcessors      = $logicalProcessors
        totalVisibleRamMB      = $totalRamMB
        systemDriveSizeGB      = $systemDriveSizeGB
        firmwareType           = $firmwareType
    }
    checks = [ordered]@{
        vcpuMatchesExpected        = $vcpuMatches
        ramWithinToleranceOf4Or8GB = $ramWithinTolerance
        systemDriveNear64GB        = $diskNearExpected
    }
    userMustConfirm = @(
        [ordered]@{ item = 'UEFI firmware (Hyper-V Generation 2)'; observedInGuest = $firmwareType; confirmedByUser = $false }
        [ordered]@{ item = '4 vCPU, fixed'; observedInGuest = $logicalProcessors; confirmedByUser = $false }
        [ordered]@{ item = '4096 MB RAM (or 8192 MB for the comparison run), dynamic memory disabled'; observedInGuest = $totalRamMB; confirmedByUser = $false }
        [ordered]@{ item = '64 GB virtual disk'; observedInGuest = $systemDriveSizeGB; confirmedByUser = $false }
        [ordered]@{ item = 'No checkpoint, snapshot or saved state during the measurement'; observedInGuest = 'not observable from the guest'; confirmedByUser = $false }
        [ordered]@{ item = 'Tiny11 baseline and Feather11 images use identical VM settings'; observedInGuest = 'not observable from the guest'; confirmedByUser = $false }
    )
}

$memorySemantics = [ordered]@{
    availableMBytes    = 'Physical RAM the system can hand to processes right now. It includes free pages and standby/cache pages that can be repurposed.'
    committedBytes     = 'Commit charge: committed memory backed by RAM or the pagefile. It can exceed installed RAM and is not the same as physical RAM in use.'
    standbyCacheBytes  = 'Sum of the standby cache lists (core, normal priority, reserve) from Win32_PerfRawData_PerfOS_Memory. Cached file data that counts as available, not as pressure.'
    cacheBytes         = 'System cache working set from Win32_PerfRawData_PerfOS_Memory.'
    interpretation     = 'Read available and standby together: low available with large standby is mostly cache. Compare committed MB with installed RAM and the pagefile to judge commit pressure.'
}

$summary = [ordered]@{
    cpuPercent          = $cpuStats
    availableMB         = $availableStats
    committedMB         = $committedStats
    standbyCacheMB      = $standbyStats
    cacheMB             = $cacheStats
    processCount        = $processStats
    runningServiceCount = $serviceStats
    startupEntries      = [ordered]@{
        total   = $startupEntries.Count
        enabled = @($startupEntries | Where-Object { $_.enabled }).Count
    }
    systemDriveC        = [ordered]@{
        sizeBytes = $systemDriveSizeBytes
        usedBytes = $systemDriveUsedBytes
        freeBytes = $systemDriveFreeBytes
    }
    pagefile            = $pageFiles
    hiberfileBytes      = $hiberfileBytes
}

$report = [ordered]@{
    schemaVersion = $schemaVersion
    tool          = [ordered]@{ name = 'Measure-FeatherVM'; version = $scriptVersion }
    reportKind    = 'Feather11 guest VM idle measurement'
    timestamp     = $startTimestamp.ToString('o')
    hostname      = $env:COMPUTERNAME
    userName      = $env:USERNAME
    isElevated    = $isElevated
    sessionName   = [Environment]::GetEnvironmentVariable('SESSIONNAME')
    userInteractive = [Environment]::UserInteractive
    os            = [ordered]@{
        caption        = Get-PropertyValue -Object $osInfo -Name 'Caption'
        version        = Get-PropertyValue -Object $osInfo -Name 'Version'
        build          = $buildFull
        displayVersion = $displayVersion
        architecture   = Get-PropertyValue -Object $osInfo -Name 'OSArchitecture'
    }
    parameters    = [ordered]@{
        warmupSeconds        = $WarmupSeconds
        sampleSeconds        = $SampleSeconds
        intervalSeconds      = $IntervalSeconds
        plannedSamples       = $plannedSamples
        achievedSamples      = $sampleIndex
        samplingStart        = $samplingStart.ToString('o')
        samplingEnd          = $samplingEnd.ToString('o')
        activePowerPlan      = $activePowerPlan
        lastBootTime         = if ($lastBootUpTime -is [datetime]) { $lastBootUpTime.ToString('o') } else { $null }
        uptimeSecondsAtStart = $uptimeSecondsAtStart
        outputPath           = $outputFullPath
    }
    vmHardwareAssumptions = $vmHardwareAssumptions
    memorySemantics       = $memorySemantics
    summary               = $summary
    samples               = [ordered]@{
        timestamps          = @($sampleTimestamps | ForEach-Object { $_.ToString('o') })
        cpuPercent          = $cpuPercent.ToArray()
        availableMBytes     = $availableMBytes.ToArray()
        committedBytes      = $committedBytes.ToArray()
        standbyCacheBytes   = $standbyCacheBytes.ToArray()
        cacheBytes          = $cacheBytes.ToArray()
        processCount        = $processCounts.ToArray()
        runningServiceCount = $runningServiceCounts.ToArray()
    }
    startupEntries = $startupEntries
    warnings       = $warnings.ToArray()
}

$json = $report | ConvertTo-Json -Depth 12
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($outputFullPath, $json + [Environment]::NewLine, $utf8NoBom)

Write-Host ''
Write-Host 'Feather11 VM measurement complete'
Write-Host ("  CPU:        average {0} %, max {1} %" -f $cpuStats.average, $cpuStats.max)
Write-Host ("  Available:  average {0} MB" -f $availableStats.average)
Write-Host ("  Committed:  average {0} MB" -f $committedStats.average)
Write-Host ("  Standby:    average {0} MB" -f $standbyStats.average)
Write-Host ("  Processes:  average {0}, max {1}" -f $processStats.average, $processStats.max)
Write-Host ("  Services:   average {0} running" -f $serviceStats.average)
Write-Host ("  Startup:    {0} entries, {1} enabled" -f $summary.startupEntries.total, $summary.startupEntries.enabled)
Write-Host ("  C: used:    {0} GB" -f [math]::Round($systemDriveUsedBytes / 1GB, 2))
Write-Host ("  Report:     {0}" -f $outputFullPath)
