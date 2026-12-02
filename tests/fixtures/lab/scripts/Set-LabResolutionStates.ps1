<#
.SYNOPSIS
    Creates the lab's custom alert resolution states. A lab write with -AllowLabWrite.
.DESCRIPTION
    Resolution states live in the operational database, not in a management pack, so a pack import
    does not bring them. This script adds the two custom states the stories expect, if they are
    missing:

      160  Cookdown.Lab.Fixtures.Investigating
      161  Cookdown.Lab.Fixtures.Parked

    A code already used with a different name is left alone and reported as a failure: rename or
    pick codes by hand. When tests/fixtures/local/expected-resolution-state.json is missing, it is
    written with state 160 for stories 003 and 004. An existing file is never changed.

    Without -AllowLabWrite it only reads SCOM and prints what it would add.

    Run inside tools/scom/Invoke-ScomPowerShell.ps1. Guide: tests/fixtures/lab/README.md.
.EXAMPLE
    .\tools\scom\Invoke-ScomPowerShell.ps1 { & .\tests\fixtures\lab\scripts\Set-LabResolutionStates.ps1 -ManagementServer <server> -AllowLabWrite }
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $ManagementServer,
    [switch] $AllowLabWrite
)

. (Join-Path $PSScriptRoot 'LabSetup.Common.ps1')

$States = @(
    @{ Code = 160; Name = 'Cookdown.Lab.Fixtures.Investigating' }
    @{ Code = 161; Name = 'Cookdown.Lab.Fixtures.Parked' }
)
$localDir = Join-Path $LabRepoRoot 'tests\fixtures\local'
$expectedPath = Join-Path $localDir 'expected-resolution-state.json'

[void](Connect-LabGroup $ManagementServer)

function Get-States { return @(Get-SCOMAlertResolutionState) }

$existing = Get-States
$toAdd = @()
foreach ($s in $States) {
    $row = @($existing | Where-Object { [int]$_.ResolutionState -eq $s.Code }) | Select-Object -First 1
    if ($null -eq $row) { "ADD $($s.Code) $($s.Name)"; $toAdd += $s; continue }
    if ($row.Name -cne $s.Name) { Stop-Setup "guard: code $($s.Code) is already used by '$($row.Name)'. Pick other codes by hand." }
    "EXISTS $($s.Code) $($s.Name)"
}
$writeExpected = -not (Test-Path -LiteralPath $expectedPath -PathType Leaf)
if ($writeExpected) { 'WRITE tests/fixtures/local/expected-resolution-state.json (state 160)' }
else { 'KEEP tests/fixtures/local/expected-resolution-state.json (exists, not changed)' }

if (-not $AllowLabWrite) {
    Write-PlanOnly
    exit 0
}

foreach ($s in $toAdd) {
    try { [void](Add-SCOMAlertResolutionState -ResolutionStateCode $s.Code -Name $s.Name) }
    catch { Stop-Setup "add: state $($s.Code) failed: $($_.Exception.Message)" }
}

# --- Read back.
$now = Get-States
foreach ($s in $States) {
    $row = @($now | Where-Object { [int]$_.ResolutionState -eq $s.Code }) | Select-Object -First 1
    if ($null -eq $row -or $row.Name -cne $s.Name) { Stop-Setup "read-back: state $($s.Code) '$($s.Name)' is not in the catalogue." }
}

if ($writeExpected) {
    if (-not (Test-Path -LiteralPath $localDir)) { [void](New-Item -ItemType Directory -Path $localDir) }
    $json = [ordered]@{ code = $States[0].Code; name = $States[0].Name } | ConvertTo-Json
    [IO.File]::WriteAllText($expectedPath, $json, (New-Object Text.UTF8Encoding($false)))
}
'PASS both custom resolution states are in the catalogue'
exit 0
