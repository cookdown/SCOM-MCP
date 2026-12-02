#Requires -Version 7.5
param([Parameter(Mandatory)][string] $Profile, [string] $FixturePath, [string] $ResultPath)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/GroupHealthCheck.ps1"

$trace = Invoke-GroupHealthCheck @(
    @{ objectId = $fixture.primary.id }
    @{ objectId = $fixture.primary.id; countsOnly = $true }
)
Assert-GroupHealth $trace.calls[0] $fixture.primary
Assert-GroupHealth $trace.calls[1] $fixture.primary -CountsOnly
Save-GroupHealthCheck $trace 'test-group-health-counts-only' @(
    'The default and counts-only calls returned the same independently derived counts.'
    'The counts-only result omitted both members and truncated.'
)
exit $LASTEXITCODE
