# Feather11.Validation.Tests.ps1
#
# Plain PowerShell assertion harness for the Feather11 validation module.
# No Pester: every assertion is a simple boolean check.
#
# The harness creates a temporary repository tree, copies the minimal real
# configuration, validates a known-good recipe, then injects one violation at a
# time (Core flavor, forbidden option, duplicate option, invalid XML, protected
# registry key, bad expert action) and asserts each one fails.
#
# Exits with 1 when any assertion fails and 0 otherwise.

[CmdletBinding()]
param(
    [string]$RepositoryRoot
)

$ErrorActionPreference = 'Stop'

$script:AssertionCount = 0
$script:FailureCount = 0

function Assert-True {
    param([bool]$Condition, [string]$Message)
    $script:AssertionCount++
    if ($Condition) {
        Write-Host ("ok {0} - {1}" -f $script:AssertionCount, $Message)
    } else {
        $script:FailureCount++
        Write-Host ("not ok {0} - {1}" -f $script:AssertionCount, $Message) -ForegroundColor Red
    }
}

function Assert-Equal {
    param($Expected, $Actual, [string]$Message)
    $same = [string]::Equals([string]$Expected, [string]$Actual, [StringComparison]::Ordinal)
    Assert-True $same ("{0} (expected '{1}', got '{2}')" -f $Message, $Expected, $Actual)
}

function Assert-Match {
    param([string]$Pattern, [string]$Text, [string]$Message)
    $matched = [bool]($Text -match $Pattern)
    if ($matched) {
        Assert-True $true $Message
    } else {
        Assert-True $false ("{0} (pattern '{1}' not found in '{2}')" -f $Message, $Pattern, $Text)
    }
}

function Assert-CheckPasses {
    param($Result, [string]$Message)
    Assert-True ($null -ne $Result) ("{0} - result is not null" -f $Message)
    if ($null -eq $Result) { return }
    Assert-Equal 'PASS' $Result.Status ("{0} - status" -f $Message)
}

function Assert-CheckFails {
    param($Result, [string]$Pattern, [string]$Message)
    Assert-True ($null -ne $Result) ("{0} - result is not null" -f $Message)
    if ($null -eq $Result) { return }
    Assert-Equal 'FAIL' $Result.Status ("{0} - status" -f $Message)
    $errors = @($Result.Errors) -join ' | '
    Assert-Match $Pattern $errors ("{0} - errors" -f $Message)
}

if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) {
    $RepositoryRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
}
$RepositoryRoot = [IO.Path]::GetFullPath($RepositoryRoot)
$modulePath = Join-Path -Path (Join-Path -Path (Join-Path -Path $RepositoryRoot 'feather') 'scripts') -ChildPath 'Feather11.Validation.psm1'
Import-Module -Name $modulePath -Force

$tempRoot = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath ('feather11-validation-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null

function Write-TestJson {
    param([string]$Path, $Object)
    $json = ConvertTo-Json -InputObject $Object -Depth 12
    [IO.File]::WriteAllText($Path, $json)
}

function Write-TestText {
    param([string]$Path, [string]$Text)
    [IO.File]::WriteAllText($Path, $Text)
}

function New-TestRecipe {
    return [pscustomobject][ordered]@{
        SchemaVersion        = 1
        Flavor               = 'Regular'
        Mode                 = 'Custom'
        CoreAcknowledged     = $false
        ExpertAcknowledged   = $true
        ExpertActions        = @([pscustomobject]@{ Kind = 'Service'; Identity = 'DiagTrack'; Mode = 'Disable' })
        SelectedOptions      = @('search', 'edge', 'privacy', 'widgets')
        UpdatePackages       = @()
        Compression          = 'Recovery'
        ImageIndex           = 1
        CompactInstallation  = $true
    }
}

function Invoke-RecipeCase {
    param($Recipe, [string]$Name)
    $path = Join-Path -Path $tempRecipes -ChildPath ($Name + '.json')
    Write-TestJson -Path $path -Object $Recipe
    return (Test-FeatherRecipe -Path $path -RepositoryRoot $tempRoot)
}

try {
    $tempConfig = Join-Path -Path (Join-Path -Path $tempRoot 'feather') -ChildPath 'config'
    $tempRecipes = Join-Path -Path (Join-Path -Path $tempRoot 'feather') -ChildPath 'recipes'
    $tempCatalog = Join-Path -Path (Join-Path -Path (Join-Path -Path $tempRoot 'src') 'Tiny11Builder.Core') -ChildPath 'CleanupCatalog.cs'
    $tempWorkflows = Join-Path -Path (Join-Path -Path $tempRoot '.github') -ChildPath 'workflows'
    foreach ($directory in @($tempConfig, $tempRecipes, (Split-Path -Path $tempCatalog -Parent), $tempWorkflows)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }

    $sourceConfig = Join-Path -Path (Join-Path -Path $RepositoryRoot 'feather') -ChildPath 'config'
    Copy-Item -LiteralPath (Join-Path -Path $sourceConfig -ChildPath 'guard-policy.json') -Destination $tempConfig -Force
    Copy-Item -LiteralPath (Join-Path -Path $sourceConfig -ChildPath 'feather-policies.json') -Destination $tempConfig -Force
    Copy-Item -LiteralPath (Join-Path -Path (Join-Path -Path (Join-Path -Path $RepositoryRoot 'src') 'Tiny11Builder.Core') -ChildPath 'CleanupCatalog.cs') -Destination $tempCatalog -Force
    $featherCatalogSource = Join-Path -Path (Join-Path -Path (Join-Path -Path $RepositoryRoot 'src') 'Tiny11Builder.Core') -ChildPath 'FeatherCatalog.cs'
    if (Test-Path -LiteralPath $featherCatalogSource -PathType Leaf) {
        Copy-Item -LiteralPath $featherCatalogSource -Destination (Join-Path -Path (Split-Path -Path $tempCatalog -Parent) -ChildPath 'FeatherCatalog.cs') -Force
    }
    Copy-Item -LiteralPath (Join-Path -Path $RepositoryRoot 'autounattend.xml') -Destination (Join-Path -Path $tempRoot 'autounattend.xml') -Force
    Copy-Item -LiteralPath (Join-Path -Path (Join-Path -Path (Join-Path -Path $RepositoryRoot '.github') 'workflows') -ChildPath 'build.yml') -Destination $tempWorkflows -Force

    # --- Layout ---------------------------------------------------------
    Assert-CheckPasses (Test-FeatherRepositoryFileLayout -RepositoryRoot $RepositoryRoot) 'real repository layout passes'
    Assert-CheckFails (Test-FeatherRepositoryFileLayout -RepositoryRoot $tempRoot) 'Missing required file' 'incomplete tree fails the layout check'

    # --- Recipe: known-good baseline -------------------------------------
    Assert-CheckPasses (Invoke-RecipeCase -Recipe (New-TestRecipe) -Name 'good') 'known-good recipe passes'

    # --- Recipe: Core flavor ---------------------------------------------
    $recipe = New-TestRecipe
    $recipe.Flavor = 'Core'
    $recipe.CoreAcknowledged = $true
    Assert-CheckFails (Invoke-RecipeCase -Recipe $recipe -Name 'core-flavor') 'Flavor must be Regular' 'Core flavor is rejected'

    # --- Recipe: forbidden option ----------------------------------------
    $recipe = New-TestRecipe
    $recipe.SelectedOptions = @('search', 'edge-files')
    Assert-CheckFails (Invoke-RecipeCase -Recipe $recipe -Name 'forbidden-option') 'forbidden' 'forbidden option (edge-files) is rejected'

    # --- Recipe: duplicate option ----------------------------------------
    $recipe = New-TestRecipe
    $recipe.SelectedOptions = @('search', 'search')
    Assert-CheckFails (Invoke-RecipeCase -Recipe $recipe -Name 'duplicate-option') 'Duplicate selected option' 'duplicate option is rejected'

    # --- Recipe: unknown option ------------------------------------------
    $recipe = New-TestRecipe
    $recipe.SelectedOptions = @('search', 'not-a-real-option')
    Assert-CheckFails (Invoke-RecipeCase -Recipe $recipe -Name 'unknown-option') 'does not exist in CleanupCatalog' 'unknown option is rejected'

    # --- Recipe: bad expert action ---------------------------------------
    $recipe = New-TestRecipe
    $recipe.ExpertActions = @([pscustomobject]@{ Kind = 'Package'; Identity = 'Microsoft.WindowsCalculator'; Mode = 'Remove' })
    Assert-CheckFails (Invoke-RecipeCase -Recipe $recipe -Name 'bad-expert-kind') 'forbidden Kind|not allowed' 'forbidden expert action kind is rejected'

    # --- Recipe: protected service as expert action ----------------------
    $recipe = New-TestRecipe
    $recipe.ExpertActions = @([pscustomobject]@{ Kind = 'Service'; Identity = 'wuauserv'; Mode = 'Disable' })
    Assert-CheckFails (Invoke-RecipeCase -Recipe $recipe -Name 'protected-service') 'protected service' 'expert action on a protected service is rejected'

    # --- Recipe: Service + Remove is not allowed -------------------------
    $recipe = New-TestRecipe
    $recipe.ExpertActions = @([pscustomobject]@{ Kind = 'Service'; Identity = 'DiagTrack'; Mode = 'Remove' })
    Assert-CheckFails (Invoke-RecipeCase -Recipe $recipe -Name 'service-remove') 'not allowed for Kind' 'Service + Remove expert action is rejected'

    # --- Unattend XML ----------------------------------------------------
    Assert-CheckPasses (Test-FeatherUnattendXml -Path (Join-Path -Path $tempRoot 'autounattend.xml')) 'real autounattend.xml passes'

    $badXmlPath = Join-Path -Path $tempRoot 'bad-unattend.xml'
    Write-TestText -Path $badXmlPath -Text '<unattend><settings pass="windowsPE">'
    Assert-CheckFails (Test-FeatherUnattendXml -Path $badXmlPath) 'not well-formed' 'malformed XML is rejected'

    $namespacePath = Join-Path -Path $tempRoot 'namespace-unattend.xml'
    Write-TestText -Path $namespacePath -Text '<unattend><settings pass="windowsPE" /><settings pass="oobeSystem" /></unattend>'
    Assert-CheckFails (Test-FeatherUnattendXml -Path $namespacePath) 'namespace' 'unattend XML without the Microsoft namespace is rejected'

    $missingPassPath = Join-Path -Path $tempRoot 'missing-pass-unattend.xml'
    Write-TestText -Path $missingPassPath -Text '<unattend xmlns="urn:schemas-microsoft-com:unattend"><settings pass="windowsPE" /></unattend>'
    Assert-CheckFails (Test-FeatherUnattendXml -Path $missingPassPath) 'oobeSystem' 'unattend XML without the oobeSystem pass is rejected'

    $productKeyPath = Join-Path -Path $tempRoot 'productkey-unattend.xml'
    Write-TestText -Path $productKeyPath -Text @'
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend">
  <settings pass="windowsPE">
    <component name="Microsoft-Windows-Setup" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
      <UserData>
        <ProductKey>
          <Key>XXXXX-XXXXX-XXXXX-XXXXX-XXXXX</Key>
        </ProductKey>
      </UserData>
    </component>
  </settings>
  <settings pass="oobeSystem" />
</unattend>
'@
    Assert-CheckFails (Test-FeatherUnattendXml -Path $productKeyPath) 'ProductKey' 'unattend XML with a non-empty ProductKey is rejected'

    # --- Policy set ------------------------------------------------------
    $policiesPath = Join-Path -Path $tempConfig -ChildPath 'feather-policies.json'
    Assert-CheckPasses (Test-FeatherPolicySet -RepositoryRoot $tempRoot) 'empty policy set passes'

    $goodPolicy = [pscustomobject][ordered]@{
        hive      = 'Software'
        key       = 'Policies\Microsoft\Windows\CloudContent'
        name      = 'DisableWindowsConsumerFeatures'
        type      = 'DWord'
        value     = 1
        option    = 'ads'
        rationale = 'Suppress consumer content.'
    }
    Write-TestJson -Path $policiesPath -Object ([pscustomobject]@{ policies = @($goodPolicy) })
    Assert-CheckPasses (Test-FeatherPolicySet -RepositoryRoot $tempRoot) 'benign policy entry passes'

    $protectedPolicy = [pscustomobject][ordered]@{
        hive      = 'Software'
        key       = 'Microsoft\Windows Defender\Features'
        name      = 'TamperProtection'
        type      = 'DWord'
        value     = 0
        option    = 'feather-telemetry-off'
        rationale = 'Injected violation for the test.'
    }
    Write-TestJson -Path $policiesPath -Object ([pscustomobject]@{ policies = @($protectedPolicy) })
    Assert-CheckFails (Test-FeatherPolicySet -RepositoryRoot $tempRoot) 'protected registry area' 'policy writing to a protected registry area is rejected'

    $conflictingPolicy = [pscustomobject][ordered]@{
        hive      = 'Software'
        key       = 'Policies\Microsoft\Windows\CloudContent'
        name      = 'DisableWindowsConsumerFeatures'
        type      = 'DWord'
        value     = 0
        option    = 'ads'
        rationale = 'Injected duplicate with a different value.'
    }
    Write-TestJson -Path $policiesPath -Object ([pscustomobject]@{ policies = @($goodPolicy, $conflictingPolicy) })
    Assert-CheckFails (Test-FeatherPolicySet -RepositoryRoot $tempRoot) 'different value' 'duplicate hive/key/name with a different value is rejected'

    Write-TestJson -Path $policiesPath -Object ([pscustomobject]@{ policies = @($goodPolicy) })

    # --- Workflow YAML ---------------------------------------------------
    Assert-CheckPasses (Test-FeatherWorkflowYaml -RepositoryRoot $tempRoot) 'real build workflow passes the heuristic check'

    $badWorkflowPath = Join-Path -Path $tempWorkflows -ChildPath 'bad.yml'
    Write-TestText -Path $badWorkflowPath -Text ("name: Bad workflow`n" + "jobs:`n" + "  build:`n" + "`truns-on: windows-latest`n")
    Assert-CheckFails (Test-FeatherWorkflowYaml -RepositoryRoot $tempRoot) 'tab|on:' 'workflow with tab indentation and no on: is rejected'

    Write-TestText -Path $badWorkflowPath -Text ("name: Still bad`n" + "on: push`n")
    Assert-CheckFails (Test-FeatherWorkflowYaml -RepositoryRoot $tempRoot) 'jobs' 'workflow without jobs is rejected'
    Remove-Item -LiteralPath $badWorkflowPath -Force

    # --- End-to-end ------------------------------------------------------
    $summary = Invoke-FeatherValidation -RepositoryRoot $RepositoryRoot 6>$null
    Assert-True ($null -ne $summary) 'Invoke-FeatherValidation returns a result'
    if ($null -ne $summary) {
        Assert-Equal 'PASS' $summary.Status 'real repository validation status'
        Assert-Equal 0 @($summary.Errors).Count 'real repository has no validation errors'
        Assert-True (@($summary.Checks).Count -ge 5) 'Invoke-FeatherValidation runs every check group'
    }
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
if ($script:FailureCount -gt 0) {
    Write-Host ("{0} of {1} assertions failed." -f $script:FailureCount, $script:AssertionCount) -ForegroundColor Red
    exit 1
}
Write-Host ("All {0} assertions passed." -f $script:AssertionCount)
exit 0
