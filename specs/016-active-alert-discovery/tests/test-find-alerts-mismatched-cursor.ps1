#Requires -Version 7.5
param([Parameter(Mandatory)][string] $Profile, [Parameter(Mandatory)][string] $FixturePath)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/FindAlertFixture.ps1"

$trace = Invoke-FindAlertsCheck @"
Run a two-call $tool check. First send {"limit":1} with no resolutionState or cursor.
Then send {"limit":1,"resolutionState":255,"cursor":"<the first result nextCursor verbatim>"}.
Send limit and resolutionState as JSON integers. The second call is expected to fail. Stop after it and do not retry.
"@
$run = $trace.run
if ($trace.matched.Count -ne 2 -or $run.toolCalls -ne 2 -or $run.mcpErrors -ne 1) {
    throw 'Expected one active page and one failure.'
}
$activeCall = $trace.matched[0]
Assert-FindAlertInput $activeCall.input $null $null
Assert-FindAlertPage $activeCall $expectedActive.Count 'nonClosed' $null
if (-not $activeCall.result.nextCursor -or $activeCall.result.complete -ne $false) {
    throw 'The first active page did not provide a continuation.'
}
$rejected = $trace.matched[1]
Assert-FindAlertInput $rejected.input $activeCall.result.nextCursor 255
if (-not $rejected.isError -or $rejected.result.code -cne 'cursor_scope_mismatch' -or
    $rejected.result.recovery -cnotmatch 'fresh query without a cursor' -or $rejected.result.Contains('alerts')) {
    throw 'The matched reply did not explicitly reject the changed predicate with fresh-query recovery.'
}
$notes.rejectedReply = $rejected.result
$notes.rejectedResolutionState = 255

Save-FindAlertsCheck $run 'test-find-alerts-mismatched-cursor' @(
    'The original active page supplied a cursor.'
    'Passing it with resolutionState 255 produced the matched MCP scope mismatch and fresh-query recovery.'
)
exit $LASTEXITCODE
