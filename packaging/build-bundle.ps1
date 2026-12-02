<#
.SYNOPSIS
    Builds the server and packs it into a distributable .mcpb bundle and .zip.

.DESCRIPTION
    Must run on Windows with the SCOM operations console (or management server role)
    installed, because compiling needs Microsoft's SCOM SDK assemblies. Those assemblies are
    NOT redistributable, so this script asserts they are absent from the output rather than
    packing them: the published bundle resolves them at runtime from the target machine's own
    SCOM install (see ScomSdkResolver).

.PARAMETER Version
    Version to stamp into the artifacts, without a leading "v".

.PARAMETER ScomSdkPath
    Overrides SCOM SDK discovery. Normally unnecessary on a machine with the console installed.

.PARAMETER SkipBuild
    Reuses the existing publish output instead of rebuilding, then re-assembles and re-packs.
    Used by CI to pack *after* the binary has been Authenticode signed — packing first would
    seal an unsigned executable into the bundle.

.EXAMPLE
    ./packaging/build-bundle.ps1 -Version 0.1.0
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][ValidatePattern('^\d+\.\d+\.\d+(?:-[0-9A-Za-z]+(?:[.-][0-9A-Za-z]+)*)?$')][string]$Version,
    [string]$ScomSdkPath,
    [string]$OutputDirectory = "artifacts",
    [switch]$SkipBuild
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot

if ($ScomSdkPath) { $env:SCOM_SDK_PATH = $ScomSdkPath }

$outDir = [IO.Path]::GetFullPath((Join-Path $repoRoot $OutputDirectory))
if (-not $outDir.StartsWith($repoRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Choose an artifact output directory inside the repository.'
}
$publishDir = Join-Path $outDir 'publish'
$bundleDir = Join-Path $outDir 'bundle'

Write-Host "Building cookdown-scom-mcp $Version" -ForegroundColor Cyan

if ($SkipBuild) {
    if (-not (Test-Path $publishDir)) {
        throw "-SkipBuild was given but there is no publish output at $publishDir."
    }
    Write-Host "Reusing existing publish output (skipping build)" -ForegroundColor Yellow
}
else {
    if (Test-Path $publishDir) { Remove-Item $publishDir -Recurse -Force }
    New-Item $publishDir -ItemType Directory -Force | Out-Null

    dotnet publish (Join-Path $repoRoot 'src/CookdownCommunity.Scom.Mcp.Host/CookdownCommunity.Scom.Mcp.Host.csproj') `
        --configuration Release `
        --output $publishDir `
        -p:Version=$Version
    if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed." }
}

if (Test-Path $bundleDir) { Remove-Item $bundleDir -Recurse -Force }
New-Item $bundleDir -ItemType Directory -Force | Out-Null

# Never relax this. A release artifact containing one of these is a licensing problem, not a
# bug, and all that prevents it is <Private>false</Private> on two Reference items.
$leaked = @(Get-ChildItem $publishDir -Filter 'Microsoft.EnterpriseManagement.*.dll' -Recurse)
if ($leaked.Count -gt 0) {
    throw @"
Microsoft SCOM SDK assemblies reached the publish output and must not be redistributed:
$($leaked.Name -join ", ")
Restore <Private>false</Private> on the Reference items in the Adapter project.
"@
}
Write-Host "Verified: no Microsoft SCOM SDK assemblies in the output" -ForegroundColor Green

# MCPB layout: manifest at the bundle root, payload under server/.
$payload = Join-Path $bundleDir 'server'
& (Join-Path $repoRoot 'tools/package/New-CookdownScomMcpPackage.ps1') -NoBuild -BuildOutput $publishDir -PayloadDirectory $payload
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath (Join-Path $payload 'THIRD-PARTY-NOTICES.txt'))) {
    throw 'Could not stage the verified package payload.'
}
Copy-Item -LiteralPath (Join-Path $repoRoot 'LICENSE') -Destination $payload
Copy-Item (Join-Path $repoRoot 'README.md') $bundleDir
Copy-Item (Join-Path $repoRoot 'LICENSE') $bundleDir

$manifestPath = Join-Path $bundleDir 'manifest.json'
$manifest = Get-Content (Join-Path $PSScriptRoot 'mcpb/manifest.json') -Raw | ConvertFrom-Json
$manifest.version = $Version
$manifest | ConvertTo-Json -Depth 12 | Set-Content $manifestPath -Encoding utf8

Write-Host "Packing bundle" -ForegroundColor Cyan
npx --yes @anthropic-ai/mcpb@2 pack $bundleDir (Join-Path $outDir 'cookdown-scom-mcp.mcpb')
if ($LASTEXITCODE -ne 0) { throw "mcpb pack failed." }

# A plain zip as well, for Claude Code and anything else driven from a config file.
Compress-Archive -Path "$payload/*" -DestinationPath (Join-Path $outDir 'cookdown-scom-mcp.zip') -Force

# Not the checksum file itself: CI's sign-then-repack runs this twice, so a stale
# SHA256SUMS.txt would be listed in the new one and every `sha256sum -c` would report FAILED.
$sumsFile = Join-Path $outDir 'SHA256SUMS.txt'
$sumLines = Get-Item -LiteralPath (Join-Path $outDir 'cookdown-scom-mcp.mcpb'), (Join-Path $outDir 'cookdown-scom-mcp.zip') | ForEach-Object {
    $hash = (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLower()
    "$hash  $($_.Name)"
}
# LF, written explicitly: this runs on a Windows runner, where Set-Content would emit CRLF, and
# `sha256sum -c` / `shasum -c` on Linux and macOS then look for a filename with a trailing CR
# and report every file missing. Verification is the whole point of this file.
[System.IO.File]::WriteAllText($sumsFile, ($sumLines -join "`n") + "`n", [System.Text.UTF8Encoding]::new($false))

Write-Host "`nArtifacts in $outDir" -ForegroundColor Green
Get-Content $sumsFile
