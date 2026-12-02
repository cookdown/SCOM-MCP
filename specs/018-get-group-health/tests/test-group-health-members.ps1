#Requires -Version 7.5
param([Parameter(Mandatory)][string] $Profile, [string] $FixturePath, [string] $ResultPath)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/GroupHealthCheck.ps1"

$trace = Invoke-GroupHealthCheck @(
    @{ objectId = $fixture.primary.id }
    @{ objectId = $fixture.primary.id; limit = [long]1 }
    @{ objectId = $fixture.parent.id }
)
Assert-GroupHealth $trace.calls[0] $fixture.primary
Assert-GroupHealth $trace.calls[1] $fixture.primary -Limit 1
Assert-GroupHealth $trace.calls[2] $fixture.parent
Save-GroupHealthCheck $trace 'test-group-health-members' @(
    'Default and limit-one calls matched the independently sorted direct members and uncut counts.'
    'Party Checkout Scope Parent matched the failed Checkout API row, parent counts and no expansion of the nested group.'
)
exit $LASTEXITCODE
