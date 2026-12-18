#Requires -Version 5.1
<#
.SYNOPSIS
    Measures a built Feather11 ISO without booting it.

.DESCRIPTION
    Mounts the ISO read-only, reads the install image with DISM, applies it to a
    scratch directory, measures the volume delta, loads the offline hives and
    records service, policy, startup, package, capability, driver and task
    counts. Idle RAM, idle CPU and boot time cannot be measured on a
    GitHub-hosted runner and are reported as NOT TESTED with a reason.

    This script only reads the source media. It writes the JSON report, a DISM
    log copy next to it, and scratch data below -ScratchRoot.

.PARAMETER IsoPath
    Feather11 ISO (or an already extracted media directory is not supported).

.PARAMETER OutputPath
    JSON report path.

.PARAMETER ScratchRoot
    NTFS directory with free space for the applied image (formula in the docs).

.PARAMETER Index
    Install image index inside sources\install.wim (default 1).

.PARAMETER SkipApply
    Only inspect the ISO and image metadata; do not apply the image.

.EXAMPLE
    .\Invoke-FeatherAudit.ps1 -IsoPath D:\out\Feather11.iso -OutputPath D:\out\audit.json
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$IsoPath,
    [string]$OutputPath = (Join-Path (Get-Location) 'audit-report.json'),
    [string]$ScratchRoot = (Join-Path ([System.IO.Path]::GetTempPath()) 'feather-audit'),
    [int]$Index = 1,
    [switch]$SkipApply
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this audit from an elevated PowerShell session (ISO mount, DISM apply and hive load need administrator rights).'
}

function Invoke-Native {
    param([string]$FilePath, [string[]]$Arguments, [string]$What)
    $output = & $FilePath @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        $tail = ($output | Select-Object -Last 20 | Out-String).Trim()
        throw "$What failed with exit code $LASTEXITCODE.`n$tail"
    }
    return $output
}

function Invoke-RegQuery {
    param([string]$Key, [string]$ValueName, [switch]$Recurse)
    $arguments = @('query', $Key)
    if ($Recurse) { $arguments += '/s' }
    if ($ValueName) { $arguments += @('/v', $ValueName) }
    $output = & reg.exe @arguments 2>&1
    if ($LASTEXITCODE -ne 0) { return $null }
    return $output
}

function Get-OfflineRegValue {
    param([string]$HiveRoot, [string]$SubKey, [string]$Name)
    $output = Invoke-RegQuery "$HiveRoot\$SubKey" $Name
    if ($null -eq $output) { return $null }
    foreach ($line in $output) {
        if ($line -match ("^\s+" + [regex]::Escape($Name) + "\s+(REG_[A-Z_]+)\s+(.*)$")) {
            $type = $matches[1]
            $data = $matches[2]
            if ($type -eq 'REG_DWORD') { return [Convert]::ToInt32(($data -replace '^0x', ''), 16) }
            return $data
        }
    }
    return $null
}

function Get-Field {
    param([string]$Text, [string]$Pattern)
    $found = [regex]::Matches($Text, $Pattern)
    if ($found.Count -eq 0) { return $null }
    # The last match wins: DISM prints a tool banner before the image metadata.
    return $found[$found.Count - 1].Groups[1].Value.Trim()
}

function Unload-Hive {
    param([string]$Name)
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        [GC]::Collect()
        [GC]::WaitForPendingFinalizers()
        & reg.exe unload $Name 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) { return $true }
        Start-Sleep -Milliseconds 500
    }
    return $false
}

$iso = (Resolve-Path -LiteralPath $IsoPath).Path
$outputFull = [System.IO.Path]::GetFullPath($OutputPath)
New-Item -ItemType Directory -Force -Path $ScratchRoot, (Split-Path -Parent $outputFull) | Out-Null
$scratch = Join-Path $ScratchRoot ('audit-' + [guid]::NewGuid().ToString('N'))
$apply = Join-Path $scratch 'apply'
$dismLog = Join-Path ([System.IO.Path]::GetTempPath()) ('feather-audit-' + [guid]::NewGuid().ToString('N') + '.dism.log')
$hiveSuffix = [guid]::NewGuid().ToString('N')
$systemHive = "HKLM\FeatherAuditSystem_$hiveSuffix"
$softwareHive = "HKLM\FeatherAuditSoftware_$hiveSuffix"
$defaultHive = "HKLM\FeatherAuditDefault_$hiveSuffix"
New-Item -ItemType Directory -Force -Path $apply | Out-Null

$report = [ordered]@{
    schemaVersion = 1
    status = 'running'
    startedAt = (Get-Date).ToUniversalTime().ToString('o')
    finishedAt = $null
    iso = [ordered]@{ path = $iso; bytes = (Get-Item -LiteralPath $iso).Length; sha256 = (Get-FileHash -LiteralPath $iso -Algorithm SHA256).Hash }
    image = $null
    installed = $null
    services = $null
    policies = $null
    packages = $null
    startup = $null
    scheduledTasks = $null
    notTested = [ordered]@{
        idleRam = 'GitHub Actions cannot provide an interactive Windows desktop VM with nested virtualization; run feather/scripts/Measure-FeatherVM.ps1 in a real VM.'
        idleCpu = 'Same reason: no bootable guest on the hosted runner.'
        bootTime = 'Same reason: no bootable guest on the hosted runner.'
        firstBoot = 'Same reason: the applied image is measured offline, before first boot.'
    }
    error = $null
}

$mountedByUs = $false
$loaded = @()
$failure = $null
try {
    $alreadyMounted = $false
    try {
        $existing = Get-DiskImage -ImagePath $iso -ErrorAction Stop
        $alreadyMounted = [bool]$existing.Attached
    } catch {
        $alreadyMounted = $false
    }
    Write-Host "Mounting $iso read-only"
    if ($alreadyMounted) {
        $disk = Get-DiskImage -ImagePath $iso
    } else {
        $disk = Mount-DiskImage -ImagePath $iso -Access ReadOnly -PassThru
        $mountedByUs = $true
    }
    $volume = $disk | Get-Volume
    $drive = if ($volume) { $volume.DriveLetter } else { $null }
    if (-not $drive) { throw 'The ISO mounted without a drive letter.' }
    $root = "${drive}:"

    $sourceWim = Join-Path $root 'sources\install.wim'
    $sourceEsd = Join-Path $root 'sources\install.esd'
    $sourceSwm = Join-Path $root 'sources\install.swm'
    $wim = $null
    if (Test-Path -LiteralPath $sourceWim) {
        $wim = $sourceWim
    } elseif (Test-Path -LiteralPath $sourceEsd) {
        $wim = $sourceEsd
    } elseif (Test-Path -LiteralPath $sourceSwm) {
        throw 'Split WIM media (install.swm) is not supported by this audit. Use the single-image output of the build.'
    } else {
        throw 'The ISO has no sources\install.wim or install.esd.'
    }

    # The build output is single-edition, so a source index can legitimately be out of range here.
    $list = Invoke-Native dism.exe @('/English', '/Get-WimInfo', "/wimFile:$wim") 'DISM Get-WimInfo list'
    $indices = @($list | Select-String -Pattern '^[ \t]*Index[ \t]+:[ \t]*([0-9]+)' |
        ForEach-Object { [int]$_.Matches[0].Groups[1].Value })
    $effectiveIndex = if ($indices -contains $Index) { $Index } elseif ($indices.Count -eq 1) {
        Write-Warning "Index $Index is not in this image; using its only image (index $($indices[0]))."
        $indices[0]
    } else {
        throw "Index $Index is not in this image. Available: $($indices -join ', ')."
    }
    $wimInfo = Invoke-Native dism.exe @('/English', '/Get-WimInfo', "/wimFile:$wim", "/index:$effectiveIndex") 'DISM Get-WimInfo'
    $text = $wimInfo -join "`n"
    $report.image = [ordered]@{
        sourceIndex = $Index
        appliedIndex = $effectiveIndex
        name = Get-Field $text '(?m)^[ \t]*Name[ \t]+:[ \t]*(.+)$'
        edition = Get-Field $text '(?m)^[ \t]*Edition[ \t]+:[ \t]*(.+)$'
        architecture = Get-Field $text '(?m)^[ \t]*Architecture[ \t]+:[ \t]*(.+)$'
        version = Get-Field $text '(?m)^[ \t]*Version[ \t]+:[ \t]*([0-9][0-9.]*)[ \t]*$'
        wimBytes = (Get-Item -LiteralPath $wim).Length
    }

    if (-not $SkipApply) {
        $volumeName = (Get-Item -LiteralPath $ScratchRoot).PSDrive.Name
        $beforeDrive = Get-PSDrive -Name $volumeName
        if ($null -eq $beforeDrive.Used -or $null -eq $beforeDrive.Free) {
            throw "The scratch volume '$volumeName' does not report Used/Free space; choose a local NTFS path."
        }
        $uncompressed = Get-Field $text '(?m)^[ \t]*Size[ \t]+:[ \t]*([0-9,]+) bytes$'
        if ($uncompressed) {
            $imageBytes = [long]($uncompressed -replace '[^0-9]', '')
            $required = $imageBytes + (2GB)
            if ($beforeDrive.Free -lt $required) {
                throw ("The scratch volume needs at least {0:N1} GiB free for this image plus 2 GiB margin; {1:N1} GiB is available." -f
                    ($required / 1GB), ($beforeDrive.Free / 1GB))
            }
        }
        $beforeUsed = [long]$beforeDrive.Used

        Write-Host "Applying image to $apply (this takes several minutes)"
        $applyArguments = @('/English', '/Apply-Image', "/ImageFile:$wim", "/Index:$effectiveIndex",
            "/ApplyDir:$apply", "/LogPath:$dismLog")
        # /CheckIntegrity is not supported for solid-compressed ESD sources.
        if ($wim -notlike '*.esd') { $applyArguments += '/CheckIntegrity' }
        Invoke-Native dism.exe $applyArguments 'DISM Apply-Image' | Out-Null

        $afterDrive = Get-PSDrive -Name $volumeName
        $afterUsed = [long]$afterDrive.Used
        $delta = $afterUsed - $beforeUsed
        if ($delta -lt 0) { Write-Warning "The volume-delta measurement is negative ($delta); another process freed space during the apply." }

        $entries = @()
        $enumerationError = $null
        $enumerationErrors = @()
        $entries = @(Get-ChildItem -LiteralPath $apply -Recurse -Force -ErrorAction SilentlyContinue -ErrorVariable +enumerationErrors)
        if ($enumerationErrors.Count -gt 0) {
            $enumerationError = "$($enumerationErrors.Count) path(s) were inaccessible; first: $($enumerationErrors[0].Exception.Message)"
        }
        $files = @($entries | Where-Object { -not $_.PSIsContainer })
        $directories = @($entries | Where-Object { $_.PSIsContainer })
        $logicalBytes = [long]0
        if ($files.Count -gt 0) { $logicalBytes = [long](($files | Measure-Object -Property Length -Sum).Sum) }
        $report.installed = [ordered]@{
            volume = $volumeName
            usedBefore = $beforeUsed
            usedAfter = $afterUsed
            freeBefore = [long]$beforeDrive.Free
            freeAfter = [long]$afterDrive.Free
            appliedBytesByVolumeDelta = $delta
            logicalFileBytes = $logicalBytes
            files = $files.Count
            directories = $directories.Count
            enumerationError = $enumerationError
            note = 'Allocated-bytes delta of the whole scratch volume (Get-PSDrive Used = size minus free) across the DISM apply. Hard links are counted once and allocation honours compression, but it is volume-wide: NTFS metadata, the pagefile if it is on this volume, and anything else writing there during the apply are included. The DISM log is written outside this volume. This is a pre-first-boot figure; Windows creates more files on first boot, so it is not the final installed size.'
        }

        # DISM queries run before any hive is loaded: DISM loads the image's own hives
        # internally and fails with error 32 when they are already mounted.
        $packages = Invoke-Native dism.exe @('/English', "/Image:$apply", '/Get-Packages') 'DISM Get-Packages'
        $apps = Invoke-Native dism.exe @('/English', "/Image:$apply", '/Get-ProvisionedAppxPackages') 'DISM Get-ProvisionedAppxPackages'
        $capabilities = Invoke-Native dism.exe @('/English', "/Image:$apply", '/Get-Capabilities') 'DISM Get-Capabilities'
        $drivers = Invoke-Native dism.exe @('/English', "/Image:$apply", '/Get-Drivers', '/Format:List') 'DISM Get-Drivers'
        $features = Invoke-Native dism.exe @('/English', "/Image:$apply", '/Get-Features') 'DISM Get-Features'
        $report.packages = [ordered]@{
            total = @($packages | Select-String -Pattern '^[ \t]*Package Identity').Count
            installed = @($packages | Select-String -Pattern '^[ \t]*State[ \t]*:[ \t]*Installed').Count
            provisionedApps = @($apps | Select-String -Pattern '^[ \t]*PackageName').Count
            capabilitiesKnown = @($capabilities | Select-String -Pattern '^[ \t]*Capability Identity').Count
            capabilitiesInstalled = @($capabilities | Select-String -Pattern '^[ \t]*State[ \t]*:[ \t]*Installed').Count
            drivers = @($drivers | Select-String -Pattern '^[ \t]*Published Name').Count
            enabledFeatures = @($features | Select-String -Pattern '^[ \t]*State[ \t]*:[ \t]*Enabled').Count
        }

        $systemPath = Join-Path $apply 'Windows\System32\config\SYSTEM'
        $softwarePath = Join-Path $apply 'Windows\System32\config\SOFTWARE'
        $defaultPath = Join-Path $apply 'Users\Default\NTUSER.DAT'
        foreach ($pair in @(@($systemHive, $systemPath), @($softwareHive, $softwarePath), @($defaultHive, $defaultPath))) {
            Invoke-Native reg.exe @('load', $pair[0], $pair[1]) "Registry load $($pair[0])" | Out-Null
            $loaded += $pair[0]
        }

        $current = Get-OfflineRegValue $systemHive 'Select' 'Current'
        if ($null -eq $current) { throw 'The offline SYSTEM hive has no Select\Current value.' }
        $servicesKey = "$systemHive\ControlSet{0:D3}\Services" -f $current
        $servicesOutput = Invoke-RegQuery $servicesKey 'Start' -Recurse
        if ($null -eq $servicesOutput) { throw "Could not enumerate $servicesKey." }
        $starts = @{}
        $currentService = $null
        # reg.exe prints keys under HKEY_LOCAL_MACHINE without the HKLM abbreviation.
        $servicesRelativeKey = $servicesKey.Substring($servicesKey.IndexOf('\') + 1)
        foreach ($line in $servicesOutput) {
            if ($line -match '^HKEY_LOCAL_MACHINE\\(.+)$') {
                $full = $matches[1]
                if ($full.StartsWith($servicesRelativeKey + '\', [StringComparison]::OrdinalIgnoreCase)) {
                    $relative = $full.Substring($servicesRelativeKey.Length + 1)
                    $currentService = if ($relative.Contains("\")) { $null } else { $relative }
                } else { $currentService = $null }
            } elseif ($line -match '^\s+Start\s+REG_DWORD\s+0x([0-9A-Fa-f]+)') {
                if ($currentService) { $starts[$currentService] = [Convert]::ToInt32($matches[1], 16) }
            }
        }
        $report.services = [ordered]@{
            query = $servicesKey
            queryLines = @($servicesOutput).Count
            queryKeyLines = @($servicesOutput | Where-Object { $_ -match '^HKEY_LOCAL_MACHINE\\' }).Count
            queryStartLines = @($servicesOutput | Where-Object { $_ -match '^\s+Start\s+REG_DWORD' }).Count
            total = $starts.Count
            boot = @($starts.Values | Where-Object { $_ -eq 0 }).Count
            automatic = @($starts.Values | Where-Object { $_ -eq 2 }).Count
            manual = @($starts.Values | Where-Object { $_ -eq 3 }).Count
            disabled = @($starts.Values | Where-Object { $_ -eq 4 }).Count
            specific = [ordered]@{}
        }
        foreach ($name in 'WinDefend', 'wuauserv', 'DiagTrack', 'dmwappushservice', 'WSearch', 'SysMain', 'Audiosrv', 'Dhcp', 'WpnService', 'WinREAgent') {
            $report.services.specific[$name] = if ($starts.ContainsKey($name)) { $starts[$name] } else { 'absent' }
        }

        $report.policies = [ordered]@{
            allowTelemetry = Get-OfflineRegValue $softwareHive 'Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry'
            backgroundAppsDenied = Get-OfflineRegValue $softwareHive 'Policies\Microsoft\Windows\AppPrivacy' 'LetAppsRunInBackground'
            activityFeed = Get-OfflineRegValue $softwareHive 'Policies\Microsoft\Windows\System' 'EnableActivityFeed'
            crossDeviceClipboard = Get-OfflineRegValue $softwareHive 'Policies\Microsoft\Windows\System' 'AllowCrossDeviceClipboard'
            deliveryOptimizationMode = Get-OfflineRegValue $softwareHive 'Policies\Microsoft\Windows\DeliveryOptimization' 'DODownloadMode'
            webSearch = Get-OfflineRegValue $softwareHive 'Policies\Microsoft\Windows\Windows Search' 'DisableWebSearch'
            edgeBackgroundMode = Get-OfflineRegValue $softwareHive 'Policies\Microsoft\Edge' 'BackgroundModeEnabled'
            edgeStartupBoost = Get-OfflineRegValue $softwareHive 'Policies\Microsoft\Edge' 'StartupBoostEnabled'
            globalBackgroundApps = Get-OfflineRegValue $defaultHive 'Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled'
            consumerFeatures = Get-OfflineRegValue $softwareHive 'Policies\Microsoft\Windows\CloudContent' 'DisableWindowsConsumerFeatures'
            copilot = Get-OfflineRegValue $softwareHive 'Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot'
            widgets = Get-OfflineRegValue $softwareHive 'Policies\Microsoft\Dsh' 'AllowNewsAndInterests'
            defenderDisabled = Get-OfflineRegValue $softwareHive 'Policies\Microsoft\Windows Defender' 'DisableAntiSpyware'
            updateBlocked = Get-OfflineRegValue $softwareHive 'Policies\Microsoft\Windows\WindowsUpdate\AU' 'NoAutoUpdate'
        }

        $runKeys = @(
            "$softwareHive\Microsoft\Windows\CurrentVersion\Run",
            "$softwareHive\WOW6432Node\Microsoft\Windows\CurrentVersion\Run",
            "$defaultHive\Software\Microsoft\Windows\CurrentVersion\Run"
        )
        $runEntries = 0
        foreach ($key in $runKeys) {
            $output = Invoke-RegQuery $key
            if ($null -eq $output) { continue }
            $runEntries += @($output | Where-Object { $_ -match '\s+REG_(SZ|EXPAND_SZ|DWORD|BINARY|MULTI_SZ)\s' }).Count
        }
        $startupFolders = @(
            (Join-Path $apply 'ProgramData\Microsoft\Windows\Start Menu\Programs\StartUp'),
            (Join-Path $apply 'Users\Default\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup')
        )
        $folderEntries = @($startupFolders | Where-Object { Test-Path -LiteralPath $_ } |
            ForEach-Object { Get-ChildItem -LiteralPath $_ -Force }).Count
        $report.startup = [ordered]@{ runEntries = $runEntries; startupFolderEntries = $folderEntries }

        $tasksRoot = Join-Path $apply 'Windows\System32\Tasks'
        $taskErrors = @()
        $tasks = @(Get-ChildItem -LiteralPath $tasksRoot -Recurse -File -Force -ErrorAction SilentlyContinue -ErrorVariable +taskErrors)
        $disabled = 0
        foreach ($task in $tasks) {
            $xml = [System.IO.File]::ReadAllText($task.FullName)
            if ($xml -match '<Enabled>\s*false\s*</Enabled>') { $disabled++ }
        }
        $report.scheduledTasks = [ordered]@{
            rootExists = (Test-Path -LiteralPath $tasksRoot)
            total = if ($tasks.Count -gt 0) { $tasks.Count } else { $null }
            disabledTotal = if ($tasks.Count -gt 0) { $disabled } else { $null }
            inaccessible = $taskErrors.Count
            error = if ($tasks.Count -gt 0) { $null } else { 'Task files could not be enumerated on the applied image (ACL-protected); count not measured.' }
            note = 'Counts every task file containing any <Enabled>false</Enabled>, including tasks Windows already ships disabled.'
        }
    }
} catch {
    $failure = $_
} finally {
    foreach ($hive in $loaded) {
        if (-not (Unload-Hive $hive)) { Write-Warning "Could not unload $hive; the scratch tree may not be removable." }
    }
    if ($mountedByUs) {
        try { Dismount-DiskImage -ImagePath $iso -ErrorAction Stop | Out-Null }
        catch { Write-Warning "Could not dismount $iso : $($_.Exception.Message)" }
    }
}

$report.finishedAt = (Get-Date).ToUniversalTime().ToString('o')
$report.status = if ($failure) { 'failed' } else { 'ok' }
if ($failure) { $report.error = $failure.Exception.Message }

# Always publish the report before the expensive scratch deletion.
$temporary = "$outputFull.tmp"
$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $temporary -Encoding UTF8
Move-Item -LiteralPath $temporary -Destination $outputFull -Force
if (Test-Path -LiteralPath $dismLog) {
    Copy-Item -LiteralPath $dismLog -Destination "$outputFull.dism.log" -Force
    Remove-Item -LiteralPath $dismLog -Force -ErrorAction SilentlyContinue
}
if (Test-Path -LiteralPath $scratch) {
    Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
}
if ($failure) { throw $failure }

Write-Host "Audit report: $outputFull"
