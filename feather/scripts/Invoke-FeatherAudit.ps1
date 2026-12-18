#Requires -Version 5.1
<#
.SYNOPSIS
    Measures a built Feather11 ISO without booting it.

.DESCRIPTION
    Mounts the ISO, reads the install image with DISM, applies it to a scratch
    directory, measures the real volume delta, loads the offline hives and
    records service, policy, startup, package, capability, driver and task
    counts. Idle RAM, idle CPU and boot time cannot be measured on a
    GitHub-hosted runner and are reported as NOT TESTED with a reason.

    This script only reads the ISO and writes below -ScratchRoot. It never
    changes the source image.

.PARAMETER IsoPath
    Feather11 ISO produced by the build workflow.

.PARAMETER OutputPath
    JSON report path.

.PARAMETER ScratchRoot
    NTFS directory with at least 25 GB free (defaults to the runner temp dir).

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

function Invoke-Checked {
    param([string]$FilePath, [string[]]$Arguments)
    & $FilePath @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$FilePath failed with exit code $LASTEXITCODE" }
}

function Get-RegValue {
    param([string]$HiveRoot, [string]$SubKey, [string]$Name)
    try {
        $item = Get-ItemProperty -LiteralPath "Registry::$HiveRoot\$SubKey" -Name $Name -ErrorAction Stop
        return $item.$Name
    } catch {
        return $null
    }
}

$iso = (Resolve-Path -LiteralPath $IsoPath).Path
$outputFull = [System.IO.Path]::GetFullPath($OutputPath)
New-Item -ItemType Directory -Force -Path $ScratchRoot, (Split-Path -Parent $outputFull) | Out-Null
$scratch = Join-Path $ScratchRoot ('audit-' + [guid]::NewGuid().ToString('N'))
$apply = Join-Path $scratch 'apply'
$wim = Join-Path $scratch 'install.wim'
$dismLog = Join-Path $scratch 'dism.log'
New-Item -ItemType Directory -Force -Path $apply | Out-Null

$report = [ordered]@{
    schemaVersion = 1
    generatedAt = (Get-Date).ToUniversalTime().ToString('o')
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
}

$mounted = $false
$loaded = @()
try {
    Write-Host "Mounting $iso read-only"
    $disk = Mount-DiskImage -ImagePath $iso -Access ReadOnly -PassThru
    $mounted = $true
    $drive = ($disk | Get-Volume).DriveLetter
    if (-not $drive) { throw 'The ISO mounted without a drive letter.' }
    $root = "${drive}:"
    $sourceWim = Join-Path $root 'sources\install.wim'
    if (-not (Test-Path -LiteralPath $sourceWim)) {
        $sourceEsd = Join-Path $root 'sources\install.esd'
        if (-not (Test-Path -LiteralPath $sourceEsd)) { throw 'The ISO has no sources\install.wim or install.esd.' }
        Write-Host 'Exporting ESD to WIM for measurement'
        Invoke-Checked dism.exe @('/English', "/Export-Image", "/SourceImageFile:$sourceEsd", "/SourceIndex:$Index", "/DestinationImageFile:$wim", '/Compress:recovery', '/CheckIntegrity')
    } else {
        Copy-Item -LiteralPath $sourceWim -Destination $wim
    }

    $wimInfo = & dism.exe /English "/Get-WimInfo" "/wimFile:$wim" "/index:$Index"
    if ($LASTEXITCODE -ne 0) { throw 'DISM could not read the install image.' }
    $text = $wimInfo -join "`n"
    $field = { param($pattern) if ($text -match $pattern) { $Matches[1].Trim() } else { $null } }
    $report.image = [ordered]@{
        index = $Index
        name = & $field '(?m)^Name\s*:\s*(.+)$'
        edition = & $field '(?m)^Edition\s*:\s*(.+)$'
        architecture = & $field '(?m)^Architecture\s*:\s*(.+)$'
        version = & $field '(?m)^Version\s*:\s*(.+)$'
        wimBytes = (Get-Item -LiteralPath $wim).Length
    }

    if (-not $SkipApply) {
        $volumeName = (Get-Item -LiteralPath $ScratchRoot).PSDrive.Name
        $before = (Get-PSDrive -Name $volumeName).Used
        Write-Host "Applying image to $apply (this takes several minutes)"
        Invoke-Checked dism.exe @('/English', "/Apply-Image", "/ImageFile:$wim", "/Index:$Index", "/ApplyDir:$apply", '/CheckIntegrity', "/LogPath:$dismLog")
        $after = (Get-PSDrive -Name $volumeName).Used
        $files = @(Get-ChildItem -LiteralPath $apply -Recurse -Force -File)
        $directories = @(Get-ChildItem -LiteralPath $apply -Recurse -Force -Directory)
        $report.installed = [ordered]@{
            appliedBytesByVolumeDelta = [long]($after - $before)
            logicalFileBytes = [long](($files | Measure-Object -Property Length -Sum).Sum)
            files = $files.Count
            directories = $directories.Count
            note = 'Volume delta is the real allocated footprint of the applied image (hard links counted once). It is measured before first boot.'
        }

        $systemHive = Join-Path $apply 'Windows\System32\config\SYSTEM'
        $softwareHive = Join-Path $apply 'Windows\System32\config\SOFTWARE'
        $defaultHive = Join-Path $apply 'Users\Default\NTUSER.DAT'
        & reg.exe load 'HKLM\FeatherAuditSystem' $systemHive | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'Could not load the offline SYSTEM hive.' }
        $loaded += 'HKLM\FeatherAuditSystem'
        & reg.exe load 'HKLM\FeatherAuditSoftware' $softwareHive | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'Could not load the offline SOFTWARE hive.' }
        $loaded += 'HKLM\FeatherAuditSoftware'
        & reg.exe load 'HKLM\FeatherAuditDefault' $defaultHive | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'Could not load the offline default-user hive.' }
        $loaded += 'HKLM\FeatherAuditDefault'

        $current = (Get-ItemProperty -LiteralPath 'Registry::HKLM\FeatherAuditSystem\Select' -Name Current).Current
        $servicesKey = "HKLM\FeatherAuditSystem\ControlSet{0:D3}\Services" -f $current
        $starts = @{}
        foreach ($service in Get-ChildItem -LiteralPath "Registry::$servicesKey") {
            $start = (Get-ItemProperty -LiteralPath $service.PSPath -Name Start -ErrorAction SilentlyContinue).Start
            $starts[$service.PSChildName] = if ($null -eq $start) { -1 } else { [int]$start }
        }
        $report.services = [ordered]@{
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
            allowTelemetry = Get-RegValue 'HKLM\FeatherAuditSoftware' 'Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry'
            backgroundAppsDenied = Get-RegValue 'HKLM\FeatherAuditSoftware' 'Policies\Microsoft\Windows\AppPrivacy' 'LetAppsRunInBackground'
            activityFeed = Get-RegValue 'HKLM\FeatherAuditSoftware' 'Policies\Microsoft\Windows\System' 'EnableActivityFeed'
            crossDeviceClipboard = Get-RegValue 'HKLM\FeatherAuditSoftware' 'Policies\Microsoft\Windows\System' 'AllowCrossDeviceClipboard'
            deliveryOptimizationMode = Get-RegValue 'HKLM\FeatherAuditSoftware' 'Policies\Microsoft\Windows\DeliveryOptimization' 'DODownloadMode'
            webSearch = Get-RegValue 'HKLM\FeatherAuditSoftware' 'Policies\Microsoft\Windows\Windows Search' 'DisableWebSearch'
            edgeBackgroundMode = Get-RegValue 'HKLM\FeatherAuditSoftware' 'Policies\Microsoft\Edge' 'BackgroundModeEnabled'
            edgeStartupBoost = Get-RegValue 'HKLM\FeatherAuditSoftware' 'Policies\Microsoft\Edge' 'StartupBoostEnabled'
            globalBackgroundApps = Get-RegValue 'HKLM\FeatherAuditDefault' 'Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled'
            consumerFeatures = Get-RegValue 'HKLM\FeatherAuditSoftware' 'Policies\Microsoft\Windows\CloudContent' 'DisableWindowsConsumerFeatures'
            copilot = Get-RegValue 'HKLM\FeatherAuditSoftware' 'Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot'
            widgets = Get-RegValue 'HKLM\FeatherAuditSoftware' 'Policies\Microsoft\Dsh' 'AllowNewsAndInterests'
            defenderDisabled = Get-RegValue 'HKLM\FeatherAuditSoftware' 'Policies\Microsoft\Windows Defender' 'DisableAntiSpyware'
            updateBlocked = Get-RegValue 'HKLM\FeatherAuditSoftware' 'Policies\Microsoft\Windows\WindowsUpdate\AU' 'NoAutoUpdate'
        }

        $packages = & dism.exe /English "/Image:$apply" /Get-Packages
        $apps = & dism.exe /English "/Image:$apply" /Get-ProvisionedAppxPackages
        $capabilities = & dism.exe /English "/Image:$apply" /Get-Capabilities
        $drivers = & dism.exe /English "/Image:$apply" /Get-Drivers
        $features = & dism.exe /English "/Image:$apply" /Get-Features
        $report.packages = [ordered]@{
            packages = @($packages | Select-String -Pattern '^Package Identity').Count
            provisionedApps = @($apps | Select-String -Pattern '^PackageName').Count
            capabilities = @($capabilities | Select-String -Pattern '^Capability Identity').Count
            drivers = @($drivers | Select-String -Pattern '^Published Name').Count
            enabledFeatures = @($features | Select-String -Pattern '^State\s*:\s*Enabled').Count
        }

        $runKeys = @(
            'HKLM\FeatherAuditSoftware\Microsoft\Windows\CurrentVersion\Run',
            'HKLM\FeatherAuditSoftware\WOW6432Node\Microsoft\Windows\CurrentVersion\Run',
            'HKLM\FeatherAuditDefault\Software\Microsoft\Windows\CurrentVersion\Run'
        )
        $runEntries = 0
        foreach ($key in $runKeys) {
            if (Test-Path -LiteralPath "Registry::$key") {
                $runEntries += (Get-Item -LiteralPath "Registry::$key").Property.Count
            }
        }
        $startupFolders = @(
            (Join-Path $apply 'ProgramData\Microsoft\Windows\Start Menu\Programs\StartUp'),
            (Join-Path $apply 'Users\Default\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup')
        )
        $folderEntries = @($startupFolders | Where-Object { Test-Path -LiteralPath $_ } | ForEach-Object { Get-ChildItem -LiteralPath $_ -Force }).Count
        $report.startup = [ordered]@{ runEntries = $runEntries; startupFolderEntries = $folderEntries }

        $tasks = @(Get-ChildItem -LiteralPath (Join-Path $apply 'Windows\System32\Tasks') -Recurse -File -ErrorAction SilentlyContinue)
        $disabled = 0
        foreach ($task in $tasks) {
            $xml = [System.IO.File]::ReadAllText($task.FullName)
            if ($xml -match '<Enabled>\s*false\s*</Enabled>') { $disabled++ }
        }
        $report.scheduledTasks = [ordered]@{ total = $tasks.Count; disabled = $disabled }
    }
} finally {
    foreach ($hive in $loaded) { & reg.exe unload $hive | Out-Null }
    if ($mounted) {
        Write-Host 'Dismounting ISO'
        Dismount-DiskImage -ImagePath $iso -ErrorAction SilentlyContinue | Out-Null
    }
    if (Test-Path -LiteralPath $scratch) {
        Write-Host "Removing $scratch"
        Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
    }
}

$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $outputFull -Encoding UTF8
Write-Host "Audit report: $outputFull"
$report | ConvertTo-Json -Depth 8
