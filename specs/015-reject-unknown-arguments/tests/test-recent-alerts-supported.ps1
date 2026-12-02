#Requires -Version 7.5
param([Parameter(Mandatory)][string] $Profile, [Parameter(Mandatory)][string] $FixturePath)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/RecentAlertFixture.ps1"
$inputJson = $request | ConvertTo-Json -Compress
$trace = Invoke-RecentAlertCheck "Call $tool exactly once with arguments $inputJson. Then stop."
$run = $trace.run
if ($trace.calls.Count -ne 1 -or $run.toolCalls -ne 1 -or $run.mcpErrors -ne 0) {
    throw 'Expected one successful recent-alert call.'
}
Assert-RecentAlertInput $trace.calls[0].input 2
$result = $run.results[0]
$match = @($result.alerts | Where-Object { [guid]$_.id -eq [guid]$expected.alertId })
if ($result.error -or $result.limit -ne $expected.limit -or
    [datetimeoffset]$result.since -ne [datetimeoffset]$expected.since -or
    $match.Count -ne 1 -or [datetimeoffset]$match[0].timeRaised -ne [datetimeoffset]$expected.timeRaised) {
    throw 'The supported call did not return the independently observed alert and requested window.'
}
$notes.request = $trace.calls[0].input
$notes.matchedAlert = $match[0]
$notes.returnedCount = @($result.alerts).Count
$run.results = @([pscustomobject]@{ since = $result.since; limit = $result.limit; truncated = $result.truncated })

& "$root/tests/Save-McpTestResult.ps1" -Summary $run -ProfilePath $profilePath `
    -Test 'test-recent-alerts-supported' -ResultPath "$PSScriptRoot/results/test-recent-alerts-supported.json" `
    -Assertions @('One supported call succeeded.', 'The result matched the independently observed alert ID and raised time.') -Notes $notes
exit $LASTEXITCODE
