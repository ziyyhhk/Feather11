#Requires -Version 5.1
<#
.SYNOPSIS
    Captures a read-only PNG thumbnail of a Hyper-V VM console.

.DESCRIPTION
    Queries Msvm_VirtualSystemManagementService.GetVirtualSystemThumbnailImage
    in root\virtualization\v2 and converts the returned RGB565 image data to a
    PNG with System.Drawing.

    The VM is only read. Nothing is started, stopped, changed, saved or
    checkpointed. Requires Hyper-V, an elevated session and a running VM; a
    powered-off VM usually has no usable console image.

.PARAMETER VMName
    Name of exactly one Hyper-V VM.

.PARAMETER OutputPath
    PNG file to write. The parent folder is created when missing.

.PARAMETER Width
    Thumbnail width in pixels. Default: 320.

.PARAMETER Height
    Thumbnail height in pixels. Default: 240.

.EXAMPLE
    .\Get-FeatherVmScreenshot.ps1 -VMName Feather11-4GB-1a2b3c4d -OutputPath .\shot.png

.NOTES
    The Hyper-V thumbnail is 16 bpp RGB565, two little-endian bytes per pixel:
    RRRRRGGG GGGBBBBB. Large thumbnails are slow because the conversion runs
    in pure PowerShell.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$VMName,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$OutputPath,
    [ValidateRange(1, 65535)][int]$Width = 320,
    [ValidateRange(1, 65535)][int]$Height = 240
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$virtualizationNamespace = 'root\virtualization\v2'

function Get-PropertyValue {
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    $property = $Object.PSObject.Properties[$Name]
    if ($null -eq $property) { return $null }
    return $property.Value
}

# --- Preconditions ---------------------------------------------------------

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Get-FeatherVmScreenshot.ps1 must run in an elevated session (Run as Administrator).'
}

if ([System.IO.Path]::GetExtension($OutputPath) -ine '.png') {
    throw "OutputPath must end in .png, got '$OutputPath'."
}

$outputFullPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
$outputDirectory = Split-Path -Path $outputFullPath -Parent
if ($outputDirectory -and -not [System.IO.Directory]::Exists($outputDirectory)) {
    New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
}

# --- Locate the VM and the management service (read-only WMI queries) ------

$managementService = Get-CimInstance -Namespace $virtualizationNamespace -ClassName Msvm_VirtualSystemManagementService -ErrorAction Stop
if ($null -eq $managementService) {
    throw "Msvm_VirtualSystemManagementService was not found in $virtualizationNamespace. Is Hyper-V installed and the vmms service running?"
}

$escapedVmName = $VMName.Replace("'", "''")
$vmCandidates = @(
    Get-CimInstance -Namespace $virtualizationNamespace -ClassName Msvm_ComputerSystem -Filter "ElementName='$escapedVmName'" -ErrorAction Stop |
        Where-Object { $_.Caption -notlike 'Hosting Computer System*' }
)
if ($vmCandidates.Count -eq 0) {
    throw "No Hyper-V VM named '$VMName' was found."
}
if ($vmCandidates.Count -gt 1) {
    throw "More than one Hyper-V VM matches '$VMName'. VM names are expected to be unique on a host."
}
$vmInstance = $vmCandidates[0]

# --- Request the thumbnail -------------------------------------------------

$arguments = @{
    TargetSystem = $vmInstance
    WidthPixels  = [uint16]$Width
    HeightPixels = [uint16]$Height
}
$result = Invoke-CimMethod -InputObject $managementService -MethodName GetVirtualSystemThumbnailImage -Arguments $arguments -ErrorAction Stop
$returnValue = [int](Get-PropertyValue -Object $result -Name 'ReturnValue')

if ($returnValue -eq 4096) {
    # The Hyper-V service started an asynchronous job. Wait for it (bounded)
    # and retry once; the thumbnail is then usually returned synchronously.
    $job = Get-PropertyValue -Object $result -Name 'Job'
    $jobInstanceId = Get-PropertyValue -Object $job -Name 'InstanceID'
    if ($jobInstanceId) {
        $escapedJobId = ([string]$jobInstanceId).Replace("'", "''")
        $waitUntil = (Get-Date).AddSeconds(30)
        while ((Get-Date) -lt $waitUntil) {
            $jobState = Get-CimInstance -Namespace $virtualizationNamespace -ClassName Msvm_ConcreteJob -Filter "InstanceID='$escapedJobId'" -ErrorAction SilentlyContinue
            if ($null -eq $jobState -or [int](Get-PropertyValue -Object $jobState -Name 'JobState') -eq 7) { break }
            Start-Sleep -Milliseconds 500
        }
    }
    $result = Invoke-CimMethod -InputObject $managementService -MethodName GetVirtualSystemThumbnailImage -Arguments $arguments -ErrorAction Stop
    $returnValue = [int](Get-PropertyValue -Object $result -Name 'ReturnValue')
}

if ($returnValue -ne 0) {
    throw "GetVirtualSystemThumbnailImage failed with return value $returnValue. 0 means success; a powered-off VM usually has no usable thumbnail."
}

$imageData = Get-PropertyValue -Object $result -Name 'ImageData'
if ($null -eq $imageData -or $imageData.Count -eq 0) {
    throw 'GetVirtualSystemThumbnailImage returned no image data.'
}
$expectedLength = $Width * $Height * 2
if ($imageData.Count -ne $expectedLength) {
    throw ("Thumbnail size mismatch: expected {0} bytes for {1}x{2} RGB565, received {3}." -f $expectedLength, $Width, $Height, $imageData.Count)
}

# --- Convert RGB565 to a PNG ----------------------------------------------

Add-Type -AssemblyName System.Drawing

# 5-bit and 6-bit values expanded to 8 bits by replicating the high bits.
$fiveBitLookup = @(for ($i = 0; $i -lt 32; $i++) { ($i -shl 3) -bor ($i -shr 2) })
$sixBitLookup = @(for ($i = 0; $i -lt 64; $i++) { ($i -shl 2) -bor ($i -shr 4) })

$bitmap = $null
$locked = $null
try {
    $bitmap = New-Object -TypeName System.Drawing.Bitmap -ArgumentList $Width, $Height, ([System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $rectangle = New-Object -TypeName System.Drawing.Rectangle -ArgumentList 0, 0, $Width, $Height
    $locked = $bitmap.LockBits($rectangle, [System.Drawing.Imaging.ImageLockMode]::WriteOnly, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $stride = $locked.Stride
    $rowBytes = [math]::Abs($stride)
    [byte[]]$buffer = [System.Array]::CreateInstance([byte], ($rowBytes * $Height))

    $sourceIndex = 0
    for ($y = 0; $y -lt $Height; $y++) {
        $rowOffset = if ($stride -ge 0) { $y * $stride } else { ($Height - 1 - $y) * $rowBytes }
        for ($x = 0; $x -lt $Width; $x++) {
            $lowByte = [int]$imageData[$sourceIndex]
            $highByte = [int]$imageData[$sourceIndex + 1]
            $sourceIndex += 2
            $targetIndex = $rowOffset + ($x * 3)
            # 24 bpp memory order is B, G, R.
            $buffer[$targetIndex] = [byte]$fiveBitLookup[$lowByte -band 0x1F]
            $buffer[$targetIndex + 1] = [byte]$sixBitLookup[((($highByte -band 0x07) -shl 3) -bor ($lowByte -shr 5))]
            $buffer[$targetIndex + 2] = [byte]$fiveBitLookup[$highByte -shr 3]
        }
    }

    [System.Runtime.InteropServices.Marshal]::Copy($buffer, 0, [IntPtr]$locked.Scan0, $buffer.Length)
    $bitmap.Save($outputFullPath, [System.Drawing.Imaging.ImageFormat]::Png)
} finally {
    if ($null -ne $bitmap) {
        if ($null -ne $locked) { $bitmap.UnlockBits($locked) }
        $bitmap.Dispose()
    }
}

Write-Host ("Screenshot saved: {0} ({1}x{2}, {3} RGB565 bytes)" -f $outputFullPath, $Width, $Height, $imageData.Count)
[pscustomobject]@{
    VMName     = $VMName
    Path       = $outputFullPath
    Width      = $Width
    Height     = $Height
    Bytes      = $imageData.Count
    CapturedAt = (Get-Date).ToString('o')
}
