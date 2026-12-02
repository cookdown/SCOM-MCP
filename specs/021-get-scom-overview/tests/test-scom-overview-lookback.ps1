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
$crossing = Find-OverviewCrossing $before
$trace = Invoke-OverviewCalls @(@{ hours = $crossing.longer }, @{ hours = $crossing.shorter })
$after = Read-OverviewRecord 'expected-scom-overview-lookback-after.json'
$wide = Assert-OverviewSuccess $trace.summary.results[0] $trace $crossing.longer $before $after
$narrow = Assert-OverviewSuccess $trace.summary.results[1] $trace $crossing.shorter $before $after
$extra = @($wide.facts.openRaisedSince | Where-Object { $_ -cnotin $narrow.facts.openRaisedSince })
if ($wide.since -ge $narrow.since -or $extra.Count -ne 1 -or $extra[0] -cne $crossing.id -or
    $wide.counts.openRaisedSince -ne ($narrow.counts.openRaisedSince + 1) -or
    $wide.counts.open -ne $narrow.counts.open -or $wide.counts.openError -ne $narrow.counts.openError) {
    throw 'The echoed cutoffs did not cross exactly the selected open alert.'
}
foreach ($record in $before, $after) {
    $row = $record.alerts | Where-Object id -CEQ $crossing.id
    if ((Get-OverviewUtc $row.lastModified) -lt $narrow.since) {
        throw 'The crossing alert was not modified inside the shorter echoed window.'
    }
    $closed = @($record.alerts | Where-Object {
        $_.resolutionState -eq 255 -and (Get-OverviewUtc $_.timeRaised) -gt $narrow.since
    })
    if (!$closed.Count) { throw 'No Closed alert was raised after both echoed cutoffs.' }
}
Save-OverviewCheck $trace 'test-scom-overview-lookback' @(
    'Both applied windows echoed UTC cutoffs on the SQL datetime grid.',
    'Both results agreed with the stable independent observations. The shorter window removed exactly the selected recently modified alert.',
    'A Closed alert raised after both cutoffs was excluded, and the unrestricted open and Error counts stayed equal.'
) @{
    identity = $before.identity
    managementGroup = $before.managementGroup
    beforeUtc = $before.observedEndUtc
    afterUtc = $after.observedEndUtc
    crossingId = $crossing.id
    recentClosedId = $closed[0].id
}
exit $LASTEXITCODE
