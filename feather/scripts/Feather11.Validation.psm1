# Feather11.Validation.psm1
#
# Dependency-free validation helpers for the Feather11 repository.
# Target: PowerShell 7 (pwsh). Also runs on Windows PowerShell 5.1.
# No Pester, no external modules and no network access are required.

Set-StrictMode -Version Latest

$script:ModuleRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
$script:UnattendNamespace = 'urn:schemas-microsoft-com:unattend'
$script:KnownExpertKinds = @('ProvisionedApp', 'SystemApp', 'Feature', 'Capability', 'Package', 'Service', 'ComponentPayload', 'FilePayload')
$script:KnownExpertModes = @('Disable', 'Remove')
$script:KnownPolicyHives = @('Software', 'DefaultUser', 'System')
$script:KnownPolicyTypes = @('DWord', 'QWord', 'String', 'ExpandString', 'MultiString', 'Binary', 'None')

#region Internal helpers

function Join-FeatherPath {
    param(
        [Parameter(Mandatory)][string]$Base,
        [Parameter(Mandatory)][string]$Relative
    )
    $path = $Base
    foreach ($part in ($Relative -split '[\\/]')) {
        if (-not [string]::IsNullOrWhiteSpace($part)) {
            $path = Join-Path -Path $path -ChildPath $part
        }
    }
    return $path
}

function Resolve-FeatherRepositoryRoot {
    param([string]$RepositoryRoot)
    if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) { $RepositoryRoot = $script:ModuleRoot }
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($RepositoryRoot)
    if (-not [IO.Directory]::Exists($full)) {
        throw [System.ArgumentException]::new("Repository root does not exist: $full")
    }
    if ($full.Length -gt 3) { $full = $full.TrimEnd([char]'\', [char]'/') }
    return $full
}

function New-FeatherCheckResult {
    param([Parameter(Mandatory)][string]$Name)
    return [pscustomobject]@{
        Name     = $Name
        Status   = 'PASS'
        Errors   = [System.Collections.Generic.List[string]]::new()
        Warnings = [System.Collections.Generic.List[string]]::new()
        Details  = [System.Collections.Generic.List[string]]::new()
    }
}

function Add-FeatherError {
    param($Result, [string]$Message)
    [void]$Result.Errors.Add($Message)
}

function Add-FeatherWarning {
    param($Result, [string]$Message)
    [void]$Result.Warnings.Add($Message)
}

function Add-FeatherDetail {
    param($Result, [string]$Message)
    [void]$Result.Details.Add($Message)
}

function Complete-FeatherCheckResult {
    param($Result)
    if ($Result.Errors.Count -gt 0) { $Result.Status = 'FAIL' }
    return $Result
}

function New-FeatherSkippedCheck {
    param([Parameter(Mandatory)][string]$Name, [string]$Reason)
    $result = New-FeatherCheckResult -Name $Name
    $result.Status = 'SKIP'
    if (-not [string]::IsNullOrWhiteSpace($Reason)) { Add-FeatherDetail $result $Reason }
    return $result
}

function Test-FeatherJsonObject {
    param($Value)
    if ($null -eq $Value) { return $false }
    if ($Value -is [System.Collections.IEnumerable]) { return $false }
    if ($Value -is [System.ValueType]) { return $false }
    return $true
}

function Test-FeatherJsonProperty {
    param($Object, [Parameter(Mandatory)][string]$Name)
    if ($null -eq $Object) { return $false }
    foreach ($property in $Object.PSObject.Properties) {
        if ([string]::Equals($property.Name, $Name, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

function Get-FeatherJsonProperty {
    param($Object, [Parameter(Mandatory)][string]$Name)
    if ($null -eq $Object) { return $null }
    foreach ($property in $Object.PSObject.Properties) {
        if ([string]::Equals($property.Name, $Name, [StringComparison]::OrdinalIgnoreCase)) {
            return ,$property.Value
        }
    }
    return $null
}

function Read-FeatherJsonFile {
    param([Parameter(Mandatory)][string]$Path)
    if (-not [IO.File]::Exists($Path)) {
        throw [System.IO.FileNotFoundException]::new("JSON file not found: $Path", $Path)
    }
    $text = [IO.File]::ReadAllText($Path)
    if ([string]::IsNullOrWhiteSpace($text)) {
        throw [System.IO.InvalidDataException]::new("JSON file is empty: $Path")
    }
    try {
        return ConvertFrom-Json -InputObject $text
    } catch {
        throw [System.IO.InvalidDataException]::new("Invalid JSON in ${Path}: $($_.Exception.Message)")
    }
}

function Get-FeatherStringList {
    param($Value)
    $items = @()
    if ($null -ne $Value) {
        foreach ($item in @($Value)) {
            if ($item -is [string] -and -not [string]::IsNullOrWhiteSpace($item)) { $items += $item }
        }
    }
    return ,$items
}

function Get-FeatherGuardPolicy {
    param([string]$RepositoryRoot)
    $root = Resolve-FeatherRepositoryRoot -RepositoryRoot $RepositoryRoot
    $path = Join-FeatherPath -Base $root -Relative 'feather\config\guard-policy.json'
    $policy = Read-FeatherJsonFile -Path $path
    if (-not (Test-FeatherJsonProperty $policy 'schemaVersion')) {
        throw [System.IO.InvalidDataException]::new('guard-policy.json is missing schemaVersion.')
    }
    $version = [string](Get-FeatherJsonProperty $policy 'schemaVersion')
    if ($version -ne '1') {
        throw [System.IO.InvalidDataException]::new("guard-policy.json must use schemaVersion 1 (found '$version').")
    }
    return $policy
}

function Get-FeatherCatalogOptionIds {
    param([Parameter(Mandatory)][string]$CatalogPath)
    if (-not [IO.File]::Exists($CatalogPath)) {
        throw [System.IO.FileNotFoundException]::new("Cleanup catalog not found: $CatalogPath", $CatalogPath)
    }
    $text = [IO.File]::ReadAllText($CatalogPath)
    $ids = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $pattern = '(?:App|Feature|Policy|NativePayloadOptions\.Option|new)\(\s*"([^"]+)"'
    foreach ($match in [regex]::Matches($text, $pattern)) {
        [void]$ids.Add($match.Groups[1].Value)
    }
    return ,$ids
}

function Normalize-FeatherRegistryKey {
    param([string]$Key)
    if ([string]::IsNullOrWhiteSpace($Key)) { return '' }
    $normalized = ($Key -replace '/', '\').Trim([char]'\')
    foreach ($prefix in @('HKEY_LOCAL_MACHINE\', 'HKLM\', 'HKEY_CURRENT_USER\', 'HKCU\', 'HKEY_USERS\', 'HKU\')) {
        if ($normalized.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
            $normalized = $normalized.Substring($prefix.Length)
        }
    }
    foreach ($prefix in @('SOFTWARE\', 'SYSTEM\', 'Software\', 'System\')) {
        if ($normalized.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
            $normalized = $normalized.Substring($prefix.Length)
        }
    }
    return $normalized
}

function Test-FeatherProtectedRegistryKey {
    param([string]$Key, [string[]]$Fragments)
    $normalized = Normalize-FeatherRegistryKey -Key $Key
    if ([string]::IsNullOrWhiteSpace($normalized)) { return $null }
    foreach ($fragment in $Fragments) {
        if ([string]::IsNullOrWhiteSpace($fragment)) { continue }
        $normalizedFragment = Normalize-FeatherRegistryKey -Key $fragment
        if (-not [string]::IsNullOrWhiteSpace($normalizedFragment) -and
            $normalized.StartsWith($normalizedFragment, [StringComparison]::OrdinalIgnoreCase)) {
            return $fragment
        }
    }
    return $null
}

function ConvertTo-FeatherCanonicalJson {
    param($Value)
    if ($null -eq $Value) { return 'null' }
    return (ConvertTo-Json -InputObject $Value -Depth 20 -Compress)
}

#endregion

#region Exported checks

function Test-FeatherRepositoryFileLayout {
    <#
    .SYNOPSIS
        Checks that the upstream and Feather11 files the project needs are present.
    #>
    [CmdletBinding()]
    param([string]$RepositoryRoot)

    $result = New-FeatherCheckResult -Name 'Repository file layout'
    $root = Resolve-FeatherRepositoryRoot -RepositoryRoot $RepositoryRoot
    $requiredFiles = @(
        'NOTICE.md',
        'Tiny11Builder.sln',
        'feather\config\feather-options.md',
        'feather\config\guard-policy.json',
        'feather\config\feather-policies.json',
        'feather\scripts\Feather11.Validation.psm1',
        'feather\scripts\Test-FeatherRepository.ps1',
        'feather\tests\Feather11.Validation.Tests.ps1'
    )
    $requiredDirectories = @('src\Tiny11Builder.Core')

    foreach ($relative in $requiredFiles) {
        $full = Join-FeatherPath -Base $root -Relative $relative
        if ([IO.File]::Exists($full)) {
            Add-FeatherDetail $result "Found file: $relative"
        } else {
            Add-FeatherError $result "Missing required file: $relative"
        }
    }
    foreach ($relative in $requiredDirectories) {
        $full = Join-FeatherPath -Base $root -Relative $relative
        if ([IO.Directory]::Exists($full)) {
            Add-FeatherDetail $result "Found directory: $relative"
        } else {
            Add-FeatherError $result "Missing required directory: $relative"
        }
    }
    return (Complete-FeatherCheckResult $result)
}

function Test-FeatherRecipe {
    <#
    .SYNOPSIS
        Validates a Feather11 recipe JSON file against the Feather guard rules.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Path,
        [string]$RepositoryRoot
    )

    $result = New-FeatherCheckResult -Name ('Recipe: ' + (Split-Path -Path $Path -Leaf))
    $root = Resolve-FeatherRepositoryRoot -RepositoryRoot $RepositoryRoot

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        Add-FeatherError $result "Recipe file not found: $Path"
        return (Complete-FeatherCheckResult $result)
    }
    $fullPath = (Resolve-Path -LiteralPath $Path).ProviderPath

    $recipe = $null
    try { $recipe = Read-FeatherJsonFile -Path $fullPath }
    catch {
        Add-FeatherError $result $_.Exception.Message
        return (Complete-FeatherCheckResult $result)
    }
    if (-not (Test-FeatherJsonObject $recipe)) {
        Add-FeatherError $result 'Recipe JSON root must be an object.'
        return (Complete-FeatherCheckResult $result)
    }

    $guard = $null
    try { $guard = Get-FeatherGuardPolicy -RepositoryRoot $root }
    catch { Add-FeatherError $result "Guard policy: $($_.Exception.Message)" }

    $forbiddenOptions = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $forbiddenKinds = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $allowedKinds = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $protectedServices = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $allowedModes = $null
    if ($null -ne $guard) {
        foreach ($id in (Get-FeatherStringList (Get-FeatherJsonProperty $guard 'forbiddenOptions'))) { [void]$forbiddenOptions.Add($id) }
        foreach ($kind in (Get-FeatherStringList (Get-FeatherJsonProperty $guard 'forbiddenExpertKinds'))) { [void]$forbiddenKinds.Add($kind) }
        foreach ($kind in (Get-FeatherStringList (Get-FeatherJsonProperty $guard 'allowedExpertKinds'))) { [void]$allowedKinds.Add($kind) }
        foreach ($service in (Get-FeatherStringList (Get-FeatherJsonProperty $guard 'protectedServices'))) { [void]$protectedServices.Add($service) }
        $allowedModes = Get-FeatherJsonProperty $guard 'allowedExpertModes'
    }

    $catalogIds = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $catalogLoaded = $false
    $catalogPath = Join-FeatherPath -Base $root -Relative 'src\Tiny11Builder.Core\CleanupCatalog.cs'
    try {
        $catalogIds = Get-FeatherCatalogOptionIds -CatalogPath $catalogPath
        # Feather-owned options live in FeatherCatalog.cs; accept them when that file exists.
        $featherCatalogPath = Join-FeatherPath -Base $root -Relative 'src\Tiny11Builder.Core\FeatherCatalog.cs'
        if ([IO.File]::Exists($featherCatalogPath)) {
            $featherCatalogIds = Get-FeatherCatalogOptionIds -CatalogPath $featherCatalogPath
            foreach ($featherCatalogId in $featherCatalogIds) { [void]$catalogIds.Add($featherCatalogId) }
        }
        $catalogLoaded = $true
    } catch {
        Add-FeatherError $result "Cleanup catalog: $($_.Exception.Message)"
    }

    if (-not (Test-FeatherJsonProperty $recipe 'SchemaVersion')) {
        Add-FeatherError $result 'SchemaVersion is required and must be 1.'
    } else {
        $parsedVersion = 0
        $rawVersion = Get-FeatherJsonProperty $recipe 'SchemaVersion'
        if (-not [int]::TryParse([string]$rawVersion, [ref]$parsedVersion) -or $parsedVersion -ne 1) {
            Add-FeatherError $result "SchemaVersion must be 1 (found '$rawVersion')."
        }
    }

    if (-not (Test-FeatherJsonProperty $recipe 'Flavor')) {
        Add-FeatherError $result 'Flavor is required and must be Regular.'
    } else {
        $flavor = [string](Get-FeatherJsonProperty $recipe 'Flavor')
        if (-not [string]::Equals($flavor, 'Regular', [StringComparison]::OrdinalIgnoreCase)) {
            Add-FeatherError $result "Flavor must be Regular for Feather11 recipes (found '$flavor')."
        }
    }

    if (-not (Test-FeatherJsonProperty $recipe 'Mode')) {
        Add-FeatherError $result 'Mode is required and must be Custom.'
    } else {
        $mode = [string](Get-FeatherJsonProperty $recipe 'Mode')
        if (-not [string]::Equals($mode, 'Custom', [StringComparison]::OrdinalIgnoreCase)) {
            Add-FeatherError $result "Mode must be Custom for Feather11 recipes (found '$mode')."
        }
    }

    if (Test-FeatherJsonProperty $recipe 'CoreAcknowledged') {
        $acknowledged = Get-FeatherJsonProperty $recipe 'CoreAcknowledged'
        if ($acknowledged -eq $true) {
            Add-FeatherError $result 'CoreAcknowledged must be false for Feather11 recipes.'
        } elseif ($acknowledged -isnot [bool]) {
            Add-FeatherError $result "CoreAcknowledged must be a boolean (found '$acknowledged')."
        }
    }

    $selectedOptions = @()
    if (-not (Test-FeatherJsonProperty $recipe 'SelectedOptions')) {
        Add-FeatherError $result 'SelectedOptions is required.'
    } else {
        $rawOptions = Get-FeatherJsonProperty $recipe 'SelectedOptions'
        if ($null -eq $rawOptions) { $rawOptions = @() }
        if ($rawOptions -isnot [System.Collections.IList]) { $rawOptions = @($rawOptions) }
        $seenOptions = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($option in $rawOptions) {
            if ($option -isnot [string] -or [string]::IsNullOrWhiteSpace($option)) {
                Add-FeatherError $result "SelectedOptions contains an invalid entry: '$option'."
                continue
            }
            if (-not $seenOptions.Add($option)) {
                Add-FeatherError $result "Duplicate selected option: '$option'."
            }
            if ($catalogLoaded -and -not $catalogIds.Contains($option)) {
                Add-FeatherError $result "Selected option '$option' does not exist in CleanupCatalog.cs or FeatherCatalog.cs."
            }
            if ($forbiddenOptions.Contains($option)) {
                Add-FeatherError $result "Selected option '$option' is forbidden for Feather11 recipes (guard-policy.json)."
            }
            $selectedOptions += $option
        }
    }
    Add-FeatherDetail $result ("Selected options: " + $selectedOptions.Count)

    $expertActionCount = 0
    if (Test-FeatherJsonProperty $recipe 'ExpertActions') {
        $rawActions = Get-FeatherJsonProperty $recipe 'ExpertActions'
        if ($null -eq $rawActions) { $rawActions = @() }
        if ($rawActions -isnot [System.Collections.IList]) { $rawActions = @($rawActions) }
        $seenActions = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $actionIndex = 0
        foreach ($action in $rawActions) {
            $actionIndex++
            $expertActionCount++
            $label = "ExpertActions[$actionIndex]"
            if (-not (Test-FeatherJsonObject $action)) {
                Add-FeatherError $result "$label must be an object."
                continue
            }
            $kind = [string](Get-FeatherJsonProperty $action 'Kind')
            $identity = [string](Get-FeatherJsonProperty $action 'Identity')
            $actionMode = [string](Get-FeatherJsonProperty $action 'Mode')

            if ([string]::IsNullOrWhiteSpace($kind)) {
                Add-FeatherError $result "$label is missing 'Kind'."
            } elseif ($script:KnownExpertKinds -notcontains $kind) {
                Add-FeatherError $result "$label uses unknown Kind '$kind'."
            } elseif ($forbiddenKinds.Contains($kind)) {
                Add-FeatherError $result "$label uses forbidden Kind '$kind' (guard-policy.json)."
            } elseif ($allowedKinds.Count -gt 0 -and -not $allowedKinds.Contains($kind)) {
                Add-FeatherError $result "$label uses Kind '$kind', which is not allowed (guard-policy.json allows: $($allowedKinds -join ', '))."
            }

            if ([string]::IsNullOrWhiteSpace($actionMode)) {
                Add-FeatherError $result "$label is missing 'Mode'."
            } elseif ($script:KnownExpertModes -notcontains $actionMode) {
                Add-FeatherError $result "$label uses unknown Mode '$actionMode'."
            } else {
                $modesForKind = $null
                if ($null -ne $allowedModes) { $modesForKind = Get-FeatherJsonProperty $allowedModes $kind }
                if ($null -ne $modesForKind -and @($modesForKind) -notcontains $actionMode) {
                    Add-FeatherError $result "$label Mode '$actionMode' is not allowed for Kind '$kind' (guard-policy.json)."
                }
            }

            if ([string]::IsNullOrWhiteSpace($identity)) {
                Add-FeatherError $result "$label is missing 'Identity'."
            } else {
                if ($identity.IndexOf('\') -ge 0 -or $identity.IndexOf('/') -ge 0) {
                    Add-FeatherError $result "$label Identity must not contain path separators: '$identity'."
                }
                if ($kind -eq 'Service' -and $protectedServices.Contains($identity)) {
                    Add-FeatherError $result "$label targets protected service '$identity' (guard-policy.json)."
                }
            }

            if (-not [string]::IsNullOrWhiteSpace($kind) -and -not [string]::IsNullOrWhiteSpace($identity)) {
                if (-not $seenActions.Add($kind + ':' + $identity)) {
                    Add-FeatherError $result "$label duplicates an earlier action for $kind '$identity'."
                }
            }
        }
    } else {
        Add-FeatherDetail $result 'ExpertActions: not present (defaults to empty).'
    }
    if ($expertActionCount -gt 0) {
        $expertAcknowledged = Get-FeatherJsonProperty $recipe 'ExpertAcknowledged'
        if ($expertAcknowledged -ne $true) {
            Add-FeatherError $result 'ExpertAcknowledged must be true when ExpertActions are present.'
        }
    }
    Add-FeatherDetail $result ("Expert actions: " + $expertActionCount)

    return (Complete-FeatherCheckResult $result)
}

function Test-FeatherUnattendXml {
    <#
    .SYNOPSIS
        Validates an unattend XML file: well-formed, correct namespace, required passes and no product key.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$Path)

    $result = New-FeatherCheckResult -Name ('Unattend XML: ' + (Split-Path -Path $Path -Leaf))
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        Add-FeatherError $result "File not found: $Path"
        return (Complete-FeatherCheckResult $result)
    }
    $fullPath = (Resolve-Path -LiteralPath $Path).ProviderPath

    $document = $null
    try {
        [xml]$document = [IO.File]::ReadAllText($fullPath)
    } catch {
        Add-FeatherError $result "XML is not well-formed: $($_.Exception.Message)"
        return (Complete-FeatherCheckResult $result)
    }
    if ($null -eq $document -or $null -eq $document.DocumentElement) {
        Add-FeatherError $result 'XML document has no root element.'
        return (Complete-FeatherCheckResult $result)
    }

    $rootNamespace = $document.DocumentElement.NamespaceURI
    if (-not [string]::Equals($rootNamespace, $script:UnattendNamespace, [StringComparison]::Ordinal)) {
        Add-FeatherError $result "Root element must use the '$($script:UnattendNamespace)' namespace (found '$rootNamespace')."
    }

    $passes = @{}
    foreach ($settings in @($document.SelectNodes("//*[local-name()='settings']"))) {
        $passName = $settings.GetAttribute('pass')
        if (-not [string]::IsNullOrWhiteSpace($passName)) { $passes[$passName.ToLowerInvariant()] = $true }
    }
    foreach ($requiredPass in @('windowsPE', 'oobeSystem')) {
        if (-not $passes.ContainsKey($requiredPass.ToLowerInvariant())) {
            Add-FeatherError $result "Missing <settings pass=""$requiredPass""> element."
        }
    }

    foreach ($productKey in @($document.SelectNodes("//*[local-name()='ProductKey']"))) {
        $keyNodes = @($productKey.SelectNodes(".//*[local-name()='Key']"))
        $foundValue = $false
        foreach ($keyNode in $keyNodes) {
            if (-not [string]::IsNullOrWhiteSpace($keyNode.InnerText)) { $foundValue = $true }
        }
        if (-not $foundValue -and $keyNodes.Count -eq 0 -and -not [string]::IsNullOrWhiteSpace($productKey.InnerText)) {
            $foundValue = $true
        }
        if ($foundValue) { Add-FeatherError $result 'ProductKey contains a non-empty key value.' }
    }

    return (Complete-FeatherCheckResult $result)
}

function Test-FeatherPolicySet {
    <#
    .SYNOPSIS
        Validates feather\config\feather-policies.json entries, duplicates and protected registry areas.
    #>
    [CmdletBinding()]
    param([string]$RepositoryRoot)

    $result = New-FeatherCheckResult -Name 'Feather policy set'
    $root = Resolve-FeatherRepositoryRoot -RepositoryRoot $RepositoryRoot
    $path = Join-FeatherPath -Base $root -Relative 'feather\config\feather-policies.json'
    if (-not [IO.File]::Exists($path)) {
        $result.Status = 'SKIP'
        Add-FeatherDetail $result 'feather-policies.json is not present.'
        return $result
    }

    $document = $null
    try { $document = Read-FeatherJsonFile -Path $path }
    catch {
        Add-FeatherError $result $_.Exception.Message
        return (Complete-FeatherCheckResult $result)
    }

    $fragments = @()
    try {
        $guard = Get-FeatherGuardPolicy -RepositoryRoot $root
        $fragments = Get-FeatherStringList (Get-FeatherJsonProperty $guard 'protectedRegistryFragments')
    } catch {
        Add-FeatherError $result "Guard policy: $($_.Exception.Message)"
    }

    $entries = $document
    if (Test-FeatherJsonObject $document) {
        if (Test-FeatherJsonProperty $document 'policies') {
            $entries = Get-FeatherJsonProperty $document 'policies'
        } elseif (Test-FeatherJsonProperty $document 'documentation') {
            $entries = @()
        } else {
            $entries = @($document)
        }
    }
    if ($null -eq $entries) { $entries = @() }
    if ($entries -isnot [System.Collections.IList]) { $entries = @($entries) }

    $seen = @{}
    $index = 0
    foreach ($entry in $entries) {
        $index++
        $label = "Policy entry #$index"
        if (-not (Test-FeatherJsonObject $entry)) {
            Add-FeatherError $result "$label must be an object."
            continue
        }
        foreach ($field in @('hive', 'key', 'name', 'type', 'option', 'rationale')) {
            if (-not (Test-FeatherJsonProperty $entry $field)) {
                Add-FeatherError $result "$label is missing '$field'."
                continue
            }
            $fieldValue = Get-FeatherJsonProperty $entry $field
            if ($null -eq $fieldValue -or ($fieldValue -is [string] -and [string]::IsNullOrWhiteSpace($fieldValue))) {
                Add-FeatherError $result "$label has an empty '$field'."
            }
        }
        if (-not (Test-FeatherJsonProperty $entry 'value')) {
            Add-FeatherError $result "$label is missing 'value'."
        } elseif ($null -eq (Get-FeatherJsonProperty $entry 'value')) {
            Add-FeatherError $result "$label has a null 'value'."
        }

        $hive = [string](Get-FeatherJsonProperty $entry 'hive')
        $key = [string](Get-FeatherJsonProperty $entry 'key')
        $name = [string](Get-FeatherJsonProperty $entry 'name')
        $type = [string](Get-FeatherJsonProperty $entry 'type')

        if (-not [string]::IsNullOrWhiteSpace($type) -and $script:KnownPolicyTypes -notcontains $type) {
            Add-FeatherWarning $result "$label uses unrecognized registry type '$type'."
        }
        if (-not [string]::IsNullOrWhiteSpace($hive) -and $script:KnownPolicyHives -notcontains $hive) {
            Add-FeatherWarning $result "$label uses unrecognized hive '$hive'."
        }

        if (-not [string]::IsNullOrWhiteSpace($key)) {
            $fragment = Test-FeatherProtectedRegistryKey -Key $key -Fragments $fragments
            if ($null -ne $fragment) {
                Add-FeatherError $result "$label writes to protected registry area '$fragment' (guard-policy.json)."
            }
        }

        if (-not [string]::IsNullOrWhiteSpace($hive) -and -not [string]::IsNullOrWhiteSpace($key) -and -not [string]::IsNullOrWhiteSpace($name)) {
            $identity = ($hive + '|' + (($key -replace '/', '\').Trim([char]'\')) + '|' + $name).ToLowerInvariant()
            $canonical = ConvertTo-FeatherCanonicalJson -Value (Get-FeatherJsonProperty $entry 'value')
            if ($seen.ContainsKey($identity)) {
                if ($seen[$identity] -ne $canonical) {
                    Add-FeatherError $result "$label repeats $hive\$key\$name with a different value."
                } else {
                    Add-FeatherWarning $result "$label repeats $hive\$key\$name with the same value."
                }
            } else {
                $seen[$identity] = $canonical
            }
        }
    }
    Add-FeatherDetail $result ("Policy entries: " + $index)
    return (Complete-FeatherCheckResult $result)
}

function Test-FeatherWorkflowYaml {
    <#
    .SYNOPSIS
        Heuristic structural check of .github\workflows YAML files. GitHub validates the full YAML.
    #>
    [CmdletBinding()]
    param([string]$RepositoryRoot)

    $result = New-FeatherCheckResult -Name 'Workflow YAML (heuristic)'
    $root = Resolve-FeatherRepositoryRoot -RepositoryRoot $RepositoryRoot
    $workflowDirectory = Join-FeatherPath -Base $root -Relative '.github\workflows'
    if (-not [IO.Directory]::Exists($workflowDirectory)) {
        $result.Status = 'SKIP'
        Add-FeatherDetail $result '.github\workflows is not present.'
        return $result
    }
    $files = @(Get-ChildItem -LiteralPath $workflowDirectory -File |
        Where-Object { $_.Extension -in @('.yml', '.yaml') } | Sort-Object Name)
    if ($files.Count -eq 0) {
        $result.Status = 'SKIP'
        Add-FeatherDetail $result 'No workflow files found.'
        return $result
    }

    foreach ($file in $files) {
        $lines = @(Get-Content -LiteralPath $file.FullName)
        if ($lines.Count -eq 0) {
            Add-FeatherError $result "$($file.Name): file is empty."
            continue
        }
        $hasName = $false
        $hasOn = $false
        $hasJobs = $false
        $lineNumber = 0
        foreach ($line in $lines) {
            $lineNumber++
            if ($line -match '^name\s*:') { $hasName = $true }
            if ($line -match '^(on|"on"|''on'')\s*:') { $hasOn = $true }
            if ($line -match '^jobs\s*:') { $hasJobs = $true }
            if ($line -match '^\s*\t') {
                Add-FeatherError $result "$($file.Name):$lineNumber uses a tab for indentation."
            } elseif ($line.Contains("`t")) {
                Add-FeatherWarning $result "$($file.Name):$lineNumber contains a tab character."
            }
        }
        if (-not $hasName) { Add-FeatherError $result "$($file.Name): missing a top-level 'name:' key." }
        if (-not $hasOn) { Add-FeatherError $result "$($file.Name): missing a top-level 'on:' key." }
        if (-not $hasJobs) { Add-FeatherError $result "$($file.Name): missing a top-level 'jobs:' key." }
        Add-FeatherDetail $result "$($file.Name): checked $($lines.Count) lines."
    }
    Add-FeatherDetail $result 'Heuristic only; GitHub performs the authoritative YAML validation when workflows run.'
    return (Complete-FeatherCheckResult $result)
}

function Invoke-FeatherValidation {
    <#
    .SYNOPSIS
        Runs every Feather11 validation check and returns Errors, Warnings and Checks.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$RepositoryRoot,
        [switch]$Detailed
    )

    $root = Resolve-FeatherRepositoryRoot -RepositoryRoot $RepositoryRoot
    $checks = @()

    $checks += Test-FeatherRepositoryFileLayout -RepositoryRoot $root

    $recipesDirectory = Join-FeatherPath -Base $root -Relative 'feather\recipes'
    $recipeFiles = @()
    if ([IO.Directory]::Exists($recipesDirectory)) {
        $recipeFiles = @(Get-ChildItem -LiteralPath $recipesDirectory -File -Filter '*.json' | Sort-Object Name)
    }
    if ($recipeFiles.Count -eq 0) {
        $checks += New-FeatherSkippedCheck -Name 'Recipes' -Reason 'No recipe files found in feather\recipes.'
    } else {
        foreach ($recipeFile in $recipeFiles) {
            $checks += Test-FeatherRecipe -Path $recipeFile.FullName -RepositoryRoot $root
        }
    }

    $unattendPath = Join-FeatherPath -Base $root -Relative 'autounattend.xml'
    if ([IO.File]::Exists($unattendPath)) {
        $checks += Test-FeatherUnattendXml -Path $unattendPath
    } else {
        $checks += New-FeatherSkippedCheck -Name 'Unattend XML' -Reason 'autounattend.xml is not present.'
    }

    $checks += Test-FeatherPolicySet -RepositoryRoot $root
    $checks += Test-FeatherWorkflowYaml -RepositoryRoot $root

    $errors = @()
    $warnings = @()
    foreach ($check in $checks) {
        foreach ($message in $check.Errors) { $errors += "$($check.Name): $message" }
        foreach ($message in $check.Warnings) { $warnings += "$($check.Name): $message" }
    }

    foreach ($check in $checks) {
        Write-Host ("[{0}] {1}" -f $check.Status, $check.Name)
        foreach ($message in $check.Errors) { Write-Host ("        ERROR: {0}" -f $message) }
        if ($Detailed) {
            foreach ($message in $check.Warnings) { Write-Host ("        WARN:  {0}" -f $message) }
            foreach ($message in $check.Details) { Write-Host ("        {0}" -f $message) }
        }
    }

    $passed = @($checks | Where-Object { $_.Status -eq 'PASS' }).Count
    $failed = @($checks | Where-Object { $_.Status -eq 'FAIL' }).Count
    $skipped = @($checks | Where-Object { $_.Status -eq 'SKIP' }).Count
    Write-Host ''
    Write-Host ("Checks: {0}  Passed: {1}  Failed: {2}  Skipped: {3}  Errors: {4}  Warnings: {5}" -f $checks.Count, $passed, $failed, $skipped, $errors.Count, $warnings.Count)
    if ($errors.Count -gt 0) {
        Write-Host 'Validation FAILED.'
    } else {
        Write-Host 'Validation PASSED.'
    }

    $status = 'PASS'
    if ($errors.Count -gt 0) { $status = 'FAIL' }
    return [pscustomobject]@{
        RepositoryRoot = $root
        Status         = $status
        Checks         = @($checks)
        Errors         = @($errors)
        Warnings       = @($warnings)
    }
}

#endregion

Export-ModuleMember -Function Test-FeatherRepositoryFileLayout, Test-FeatherRecipe, Test-FeatherUnattendXml, Test-FeatherPolicySet, Test-FeatherWorkflowYaml, Invoke-FeatherValidation
