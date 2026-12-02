#Requires -Version 7.5
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]+$')][string] $Profile,
    [Parameter(Mandatory)][string] $ExpectedGroup,
    [Parameter(Mandatory)][guid] $ComputerId,
    [Parameter(Mandatory)][guid] $OperatingSystemId,
    [Parameter(Mandatory)][guid] $GeneratedAlertId,
    [string] $ResultPath
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/ObjectHealthTreeCheck.ps1"
Test-TreeSuccess $false 'test-object-health-tree-path'
exit $LASTEXITCODE
