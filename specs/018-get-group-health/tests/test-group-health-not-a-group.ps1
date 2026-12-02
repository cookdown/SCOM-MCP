#Requires -Version 7.5
param([Parameter(Mandatory)][string] $Profile, [string] $FixturePath, [string] $ResultPath)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/GroupHealthCheck.ps1"

$trace = Invoke-GroupHealthCheck @(@{ objectId = $fixture.nonGroupId })
$result = $trace.calls[0].result
Assert-ExactObject $result @('error') 'Non-group result'
if ($result.error -isnot [string] -or $result.error -cne "Object $($fixture.nonGroupId) is not a group.") {
    throw 'Expected the exact structured non-group error naming the submitted ID.'
}
Save-GroupHealthCheck $trace 'test-group-health-not-a-group' @(
    'The Party Checkout service ID returned the exact non-group error without an MCP error or groupHealth.'
)
exit $LASTEXITCODE
