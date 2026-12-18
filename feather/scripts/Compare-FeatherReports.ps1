#Requires -Version 5.1
<#
.SYNOPSIS
    Compares two Feather11 audit reports (for example stock Windows 11 or Tiny11
    as the baseline vs Feather11).

.DESCRIPTION
    Reads the JSON produced by Invoke-FeatherAudit.ps1 and prints a Markdown
    table plus an optional JSON diff. Missing fields are reported as "n/a",
    never guessed. This is an offline comparison: it does not claim idle RAM,
    CPU or boot-time results.

.PARAMETER Baseline
    Audit JSON of the baseline image.

.PARAMETER Candidate
    Audit JSON of the Feather11 image.

.PARAMETER OutputPath
    Optional Markdown output file.

.PARAMETER Json
    Emit the diff as JSON instead of Markdown.

.EXAMPLE
    .\Compare-FeatherReports.ps1 -Baseline baseline.json -Candidate feather.json
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Baseline,
    [Parameter(Mandatory)][string]$Candidate,
    [string]$OutputPath,
    [switch]$Json
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$baselineReport = Get-Content -LiteralPath $Baseline -Raw | ConvertFrom-Json
$candidateReport = Get-Content -LiteralPath $Candidate -Raw | ConvertFrom-Json

function Get-PathValue {
    param($Object, [string]$Path)
    $current = $Object
    foreach ($part in $Path.Split('.')) {
        if ($null -eq $current) { return $null }
        $property = $current.PSObject.Properties[$part]
        if ($null -eq $property) { return $null }
        $current = $property.Value
    }
    return $current
}

$metrics = @(
    'image.edition',
    'image.version',
    'image.wimBytes',
    'installed.appliedBytesByVolumeDelta',
    'installed.logicalFileBytes',
    'installed.files',
    'installed.directories',
    'services.total',
    'services.automatic',
    'services.manual',
    'services.disabled',
    'packages.packages',
    'packages.provisionedApps',
    'packages.capabilities',
    'packages.drivers',
    'packages.enabledFeatures',
    'startup.runEntries',
    'startup.startupFolderEntries',
    'scheduledTasks.total',
    'scheduledTasks.disabled'
)

$baselinePolicies = Get-PathValue $baselineReport 'policies'
$candidatePolicies = Get-PathValue $candidateReport 'policies'
$policyNames = @()
if ($baselinePolicies) { $policyNames += $baselinePolicies.PSObject.Properties.Name }
if ($candidatePolicies) {
    foreach ($name in $candidatePolicies.PSObject.Properties.Name) {
        if ($policyNames -notcontains $name) { $policyNames += $name }
    }
}
foreach ($name in $policyNames) { $metrics += "policies.$name" }

$rows = foreach ($metric in $metrics) {
    $left = Get-PathValue $baselineReport $metric
    $right = Get-PathValue $candidateReport $metric
    $delta = if ($left -is [long] -or $left -is [int]) {
        if ($right -is [long] -or $right -is [int]) { [long]$right - [long]$left } else { $null }
    } else { $null }
    [pscustomobject]@{
        Metric = $metric
        Baseline = if ($null -eq $left) { 'n/a' } else { $left }
        Feather11 = if ($null -eq $right) { 'n/a' } else { $right }
        Delta = if ($null -eq $delta) { '' } elseif ($delta -gt 0) { "+$delta" } else { "$delta" }
    }
}

$notTested = [ordered]@{
    idleRam = 'NOT TESTED offline - run feather/scripts/Measure-FeatherVM.ps1 in a VM'
    idleCpu = 'NOT TESTED offline - run feather/scripts/Measure-FeatherVM.ps1 in a VM'
    bootTime = 'NOT TESTED offline - run feather/scripts/Measure-FeatherVM.ps1 in a VM'
}

if ($Json) {
    $result = [ordered]@{ baseline = (Split-Path $Baseline -Leaf); candidate = (Split-Path $Candidate -Leaf); rows = $rows; notTested = $notTested }
    $text = $result | ConvertTo-Json -Depth 6
} else {
    $lines = @(
        '# Feather11 audit comparison',
        '',
        "- Baseline: ``$(Split-Path $Baseline -Leaf)``",
        "- Feather11: ``$(Split-Path $Candidate -Leaf)``",
        '',
        '| Metric | Baseline | Feather11 | Delta |',
        '| --- | --- | --- | --- |'
    )
    foreach ($row in $rows) { $lines += "| $($row.Metric) | $($row.Baseline) | $($row.Feather11) | $($row.Delta) |" }
    $lines += @(
        '',
        'Idle RAM, idle CPU and boot time are **NOT TESTED** by this offline comparison.',
        'Use feather/docs/VM-TESTING.md for those measurements.'
    )
    $text = $lines -join "`n"
}

if ($OutputPath) {
    Set-Content -LiteralPath $OutputPath -Value $text -Encoding UTF8
    Write-Host "Wrote $OutputPath"
} else {
    $text
}
