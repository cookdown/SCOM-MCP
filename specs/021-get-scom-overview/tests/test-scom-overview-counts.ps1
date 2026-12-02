#Requires -Version 7.5
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]+$')][string] $Profile,
    [Parameter(Mandatory)][string] $ExpectedGroup,
    [string] $ResultPath
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/ScomOverviewCheck.ps1"

$before = Read-OverviewRecord 'expected-scom-overview.json'
$trace = Invoke-OverviewCalls @(@{})
$after = Read-OverviewRecord 'expected-scom-overview-counts-after.json'
$result = Assert-OverviewSuccess $trace.summary.results[0] $trace 24 $before $after
$roles = @{}
foreach ($record in $before, $after) {
    $open = @($record.alerts | Where-Object resolutionState -ne 255)
    $closed = @($record.alerts | Where-Object resolutionState -eq 255)
    $roles = @{
        olderRecentlyModified = @($open | Where-Object {
            (Get-OverviewUtc $_.timeRaised) -lt $result.since -and (Get-OverviewUtc $_.lastModified) -ge $result.since
        })
        recentCustom = @($open | Where-Object {
            $_.resolutionState -eq 160 -and $_.severity -eq 1 -and (Get-OverviewUtc $_.timeRaised) -ge $result.since
        })
        openError = @($open | Where-Object severity -eq 2)
        recentClosed = @($closed | Where-Object { (Get-OverviewUtc $_.timeRaised) -ge $result.since })
        closedError = @($closed | Where-Object severity -eq 2)
    }
    foreach ($role in $roles.Keys) {
        if (!$roles[$role].Count) { throw "The record lacks a qualifying $role fixture at the echoed cutoff." }
    }
}
Save-OverviewCheck $trace 'test-scom-overview-counts' @(
    'An empty argument object applied 24 hours and echoed a UTC cutoff on the SQL datetime grid.',
    'All three integer counts agreed with the stable independent partial-alert observations.',
    'The independent observations held all required default-window alert roles.'
) @{
    identity = $before.identity
    managementGroup = $before.managementGroup
    beforeUtc = $before.observedEndUtc
    afterUtc = $after.observedEndUtc
    roleIds = @{ olderRecentlyModified = $roles.olderRecentlyModified[0].id; recentCustom = $roles.recentCustom[0].id
        openError = $roles.openError[0].id; recentClosed = $roles.recentClosed[0].id; closedError = $roles.closedError[0].id }
}
exit $LASTEXITCODE
