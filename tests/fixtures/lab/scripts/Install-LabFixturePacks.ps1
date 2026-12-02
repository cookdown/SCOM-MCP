<#
.SYNOPSIS
    Imports the Cookdown lab fixture management packs into a SCOM lab. A lab write with -AllowLabWrite.
.DESCRIPTION
    Imports each pack in tests/fixtures/lab/management-packs that is missing, or installed at a lower
    version. A pack installed at the same or a higher version is left as it is. Importing over an
    older version replaces the whole unsealed pack: anything added to it in the lab, such as story
    008's rule article in Cookdown.Lab.Party.Checkout, is removed, and the script says so.

    Before importing, it checks that every pack each one references is installed at the version the
    file asks for or higher, and stops naming any gap (for example a library from the Windows Server
    management pack download).

    Without -AllowLabWrite it only reads SCOM and prints what it would import.

    Run inside tools/scom/Invoke-ScomPowerShell.ps1. Guide: tests/fixtures/lab/README.md.
.EXAMPLE
    .\tools\scom\Invoke-ScomPowerShell.ps1 { & .\tests\fixtures\lab\scripts\Install-LabFixturePacks.ps1 -ManagementServer <server> -AllowLabWrite }
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $ManagementServer,
    [switch] $AllowLabWrite
)

. (Join-Path $PSScriptRoot 'LabSetup.Common.ps1')

$packDir = Join-Path $LabRepoRoot 'tests\fixtures\lab\management-packs'
$files = @(Get-ChildItem -LiteralPath $packDir -Filter '*.xml' | Sort-Object Name)
if ($files.Count -eq 0) { Stop-Setup "guard: no pack files in $packDir." }

$packs = foreach ($file in $files) {
    try { [xml]$xml = Get-Content -Raw -LiteralPath $file.FullName }
    catch { Stop-Setup "guard: $($file.Name) is not valid XML." }
    $identity = $xml.ManagementPack.Manifest.Identity
    [pscustomobject]@{
        File       = $file
        Name       = [string]$identity.ID
        Version    = [Version][string]$identity.Version
        References = @($xml.ManagementPack.Manifest.References.Reference | ForEach-Object {
            [pscustomobject]@{ Name = [string]$_.ID; Version = [Version][string]$_.Version }
        })
    }
}

$group = Connect-LabGroup $ManagementServer
$installed = @{}
foreach ($mp in $group.ManagementPacks.GetManagementPacks()) { $installed[$mp.Name] = $mp.Version }

# --- Prerequisites: packs each file references, other than the fixture packs themselves.
$ours = @($packs | ForEach-Object { $_.Name })
$gaps = @()
foreach ($p in $packs) {
    foreach ($r in $p.References) {
        if ($ours -contains $r.Name) { continue }
        if (-not $installed.ContainsKey($r.Name)) { $gaps += "$($p.Name) needs $($r.Name) $($r.Version), which is not installed" }
        elseif ($installed[$r.Name] -lt $r.Version) { $gaps += "$($p.Name) needs $($r.Name) $($r.Version) or later; $($installed[$r.Name]) is installed" }
    }
}
if ($gaps.Count -gt 0) { Stop-Setup ("prerequisites: " + ($gaps -join '; ')) }
'PASS prerequisites: every referenced pack is installed'

# --- Import, in file order.
$toImport = @()
foreach ($p in $packs) {
    if ($installed.ContainsKey($p.Name) -and $installed[$p.Name] -ge $p.Version) {
        "EXISTS $($p.Name) $($installed[$p.Name]) (file $($p.Version))"
        continue
    }
    $from = if ($installed.ContainsKey($p.Name)) { " over $($installed[$p.Name])" } else { '' }
    "IMPORT $($p.Name) $($p.Version)$from"
    if ($from) { "NOTE $($p.Name): importing over $($installed[$p.Name]) replaces the whole unsealed pack, so anything added to it in the lab is removed. For Cookdown.Lab.Party.Checkout, run specs/008-workflow-details/tests/Set-KnowledgeFixture.ps1 again afterwards." }
    $toImport += $p
}

if (-not $AllowLabWrite) {
    Write-PlanOnly
    exit 0
}

foreach ($p in $toImport) {
    try { Import-SCOMManagementPack -Fullname $p.File.FullName }
    catch { Stop-Setup "import: $($p.Name) failed: $($_.Exception.Message)" }
}

# --- Read back.
foreach ($p in $packs) {
    $mp = @($group.ManagementPacks.GetManagementPacks([Microsoft.EnterpriseManagement.Configuration.ManagementPackCriteria]::new("Name = '$($p.Name)'"))) | Select-Object -First 1
    if ($null -eq $mp) { Stop-Setup "read-back: $($p.Name) is not installed." }
    if ($mp.Version -lt $p.Version) { Stop-Setup "read-back: $($p.Name) is $($mp.Version), not $($p.Version) or later." }
}
'PASS every fixture pack is installed'
exit 0
