<#
.SYNOPSIS
    Seeds the private Azure Storage container with SCOM SDK assemblies from a SCOM install.

.DESCRIPTION
    Microsoft's SCOM SDK assemblies are not redistributable, so they cannot live in this
    public repository. This script copies them from a licensed SCOM install into a private
    Azure Storage container, from which the release workflow downloads them to compile against.
    They are never shipped: the build output and the release artifacts contain no Microsoft SCOM
    assembly.

    Run this once per SCOM generation you want to be able to build against. It is idempotent —
    re-running it overwrites the blobs for that version.

    The container must NOT permit anonymous access. Verify with:
        az storage account show -n <account> --query allowBlobPublicAccess

.PARAMETER StorageAccount
    Name of the Azure Storage account.

.PARAMETER SdkVersion
    Which SCOM generation these assemblies come from — used as the blob prefix, and selected
    at build time by the SCOM_SDK_VERSION pipeline variable. For example: 2016, 2019, 2022, 2025.

.PARAMETER SourcePath
    Folder containing the assemblies. Defaults to discovering a local SCOM install.

.EXAMPLE
    # From a machine with the SCOM 2022 operations console installed
    ./packaging/upload-scom-sdk.ps1 -StorageAccount <account> -SdkVersion 2022

.EXAMPLE
    ./packaging/upload-scom-sdk.ps1 -StorageAccount <account> -SdkVersion 2016 `
        -SourcePath 'C:\path\to\SDK Binaries'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$StorageAccount,
    [Parameter(Mandatory = $true)][ValidatePattern('^\d{4}$')][string]$SdkVersion,
    [string]$SourcePath,
    [string]$Container = 'scom-sdk'
)

$ErrorActionPreference = 'Stop'

# The build references only Core and OperationsManager; Runtime and Packaging are uploaded
# because the roadmap needs them and a second trip to a SCOM machine is a nuisance.
#
# Not redistribution: our own licensed copy, private, read only by the release identity. The
# release artifact contains no Microsoft SCOM assembly (see packaging/build-bundle.ps1).
$assemblies = @(
    'Microsoft.EnterpriseManagement.Core.dll',
    'Microsoft.EnterpriseManagement.OperationsManager.dll',
    'Microsoft.EnterpriseManagement.Runtime.dll',
    'Microsoft.EnterpriseManagement.Packaging.dll'
)

if (-not $SourcePath) {
    $candidates = @(
        "$env:ProgramFiles\Microsoft System Center\Operations Manager\Server\SDK Binaries",
        "$env:ProgramFiles\Microsoft System Center\Operations Manager\Console\SDK Binaries",
        "${env:ProgramFiles(x86)}\Microsoft System Center\Operations Manager\Console\SDK Binaries"
    )
    $SourcePath = $candidates | Where-Object { Test-Path (Join-Path $_ $assemblies[0]) } | Select-Object -First 1

    if (-not $SourcePath) {
        throw "No SCOM install found. Run this on a machine with the SCOM operations console, or pass -SourcePath."
    }
}

Write-Host "Source: $SourcePath" -ForegroundColor Cyan

$missing = $assemblies | Where-Object { -not (Test-Path (Join-Path $SourcePath $_)) }
if ($missing) {
    throw "Missing from ${SourcePath}: $($missing -join ', ')"
}

# The assemblies carry no obvious marker of which SCOM generation they came from.
$manifest = [ordered]@{
    sdkVersion  = $SdkVersion
    sourcePath  = $SourcePath
    uploadedUtc = (Get-Date).ToUniversalTime().ToString('o')
    uploadedBy  = if ($env:USERNAME) { "$env:USERDOMAIN\$env:USERNAME" } else { $env:USER }
    machine     = if ($env:COMPUTERNAME) { $env:COMPUTERNAME } else { [System.Net.Dns]::GetHostName() }
    assemblies  = @(
        $assemblies | ForEach-Object {
            $file = Join-Path $SourcePath $_
            [ordered]@{
                name          = $_
                fileVersion   = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($file).FileVersion
                sha256        = (Get-FileHash $file -Algorithm SHA256).Hash.ToLower()
            }
        }
    )
}

$manifestPath = Join-Path $env:TEMP "scom-sdk-$SdkVersion-manifest.json"
$manifest | ConvertTo-Json -Depth 5 | Set-Content $manifestPath -Encoding utf8

Write-Host "`nAssemblies to upload:" -ForegroundColor Cyan
$manifest.assemblies | ForEach-Object { "  $($_.name)  $($_.fileVersion)" }

az storage container create `
    --account-name $StorageAccount --name $Container `
    --public-access off --auth-mode login --output none
if ($LASTEXITCODE -ne 0) { throw "Could not create or access container '$Container'." }

foreach ($assembly in $assemblies) {
    Write-Host "Uploading $SdkVersion/$assembly"
    az storage blob upload `
        --account-name $StorageAccount --container-name $Container `
        --name "$SdkVersion/$assembly" --file (Join-Path $SourcePath $assembly) `
        --overwrite --auth-mode login --output none
    if ($LASTEXITCODE -ne 0) { throw "Failed to upload $assembly." }
}

az storage blob upload `
    --account-name $StorageAccount --container-name $Container `
    --name "$SdkVersion/manifest.json" --file $manifestPath `
    --overwrite --auth-mode login --output none

Remove-Item $manifestPath -Force

Write-Host "`nDone. Build against these with SCOM_SDK_VERSION=$SdkVersion." -ForegroundColor Green
