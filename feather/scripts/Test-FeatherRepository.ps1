<#
.SYNOPSIS
    Runs the Feather11 repository validation.

.DESCRIPTION
    Imports feather\scripts\Feather11.Validation.psm1 and runs every check:
    file layout, Feather recipes, unattend XML, the policy set and the workflow YAML.
    Exits with 1 when validation reports errors and 0 otherwise.

    -SelfTest runs feather\tests\Feather11.Validation.Tests.ps1 instead and exits
    with the test result.

.PARAMETER RepositoryRoot
    Repository to validate. Defaults to two levels above this script (Feather11\).

.PARAMETER Detailed
    Prints warnings and per-check details in addition to the PASS/FAIL/SKIP lines.

.PARAMETER SelfTest
    Runs the validation test harness instead of the repository validation.

.EXAMPLE
    pwsh -NoProfile -File feather\scripts\Test-FeatherRepository.ps1 -Detailed

.EXAMPLE
    pwsh -NoProfile -File feather\scripts\Test-FeatherRepository.ps1 -SelfTest
#>
[CmdletBinding()]
param(
    [string]$RepositoryRoot,
    [switch]$Detailed,
    [switch]$SelfTest
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) {
    $RepositoryRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
}

if (-not (Test-Path -LiteralPath $RepositoryRoot -PathType Container)) {
    Write-Error -Message "Repository root not found: $RepositoryRoot" -ErrorAction Continue
    exit 1
}
$RepositoryRoot = (Resolve-Path -LiteralPath $RepositoryRoot).ProviderPath

if ($SelfTest) {
    $testScript = Join-Path -Path (Join-Path -Path (Join-Path -Path $RepositoryRoot 'feather') 'tests') -ChildPath 'Feather11.Validation.Tests.ps1'
    if (-not (Test-Path -LiteralPath $testScript -PathType Leaf)) {
        Write-Error -Message "Validation test script not found: $testScript" -ErrorAction Continue
        exit 1
    }
    & $testScript -RepositoryRoot $RepositoryRoot
    $testExitCode = $LASTEXITCODE
    if ($null -eq $testExitCode) { $testExitCode = 0 }
    exit $testExitCode
}

$modulePath = Join-Path -Path $PSScriptRoot -ChildPath 'Feather11.Validation.psm1'
if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) {
    Write-Error -Message "Validation module not found: $modulePath" -ErrorAction Continue
    exit 1
}
Import-Module -Name $modulePath -Force

$summary = Invoke-FeatherValidation -RepositoryRoot $RepositoryRoot -Detailed:$Detailed
if ($summary.Errors.Count -gt 0) { exit 1 }
exit 0
