#Requires -Version 7.5
param([Parameter(Mandatory)][string] $Profile, [Parameter(Mandatory)][string] $FixturePath)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/FindAlertFixture.ps1"

$trace = Invoke-FindAlertsCheck @"
Run this exact tool check with $tool. Always send limit as the JSON integer 1.
1. Call with {"limit":1}, omitting resolutionState and cursor.
2. While the result has complete false, call again with {"limit":1,"cursor":"<previous result nextCursor>"}. Preserve each cursor verbatim. Make the calls in sequence and omit resolutionState throughout the traversal. Remember the first nextCursor.
3. After completion, replay the first nextCursor exactly once with limit 1 and no resolutionState.
4. Call once with {"limit":1,"resolutionState":255}, omitting cursor. Then stop. Do not make other calls.
"@
$run = $trace.run
$pages = $expectedActive.Count
if ($trace.matched.Count -ne $pages + 2 -or $run.toolCalls -ne $pages + 2 -or $run.mcpErrors -ne 0) {
    throw 'Expected one call per active row, one replay and one explicit Closed call.'
}

$next = $null
for ($i = 0; $i -lt $pages; $i++) {
    $call = $trace.matched[$i]
    Assert-FindAlertInput $call.input $next $null
    Assert-FindAlertPage $call $pages 'nonClosed' $null
    $page = $call.result
    $row = $page.alerts[0]
    if ($row.id -cne $expectedActive[$i].id -or $row.resolutionState.code -ne $expectedActive[$i].resolutionState -or
        [datetimeoffset]$row.timeRaised -ne [datetimeoffset]$expectedActive[$i].timeRaised) {
        throw "Page $($i + 1) differs from the independent raised-time/ID order, ID or state."
    }
    if ($i -eq 0) { $firstPage = $page }
    if ($page.captureStartedAtUtc -cne $firstPage.captureStartedAtUtc -or
        $page.captureCompletedAtUtc -cne $firstPage.captureCompletedAtUtc -or
        $page.expiresAtUtc -cne $firstPage.expiresAtUtc) {
        throw 'The active traversal changed the capture interval or expiry.'
    }
    $complete = $i -eq $pages - 1
    if ($page.complete -ne $complete -or [bool]$page.nextCursor -eq $complete) {
        throw 'Page completion and continuation disagree.'
    }
    $next = $page.nextCursor
}

$replay = $trace.matched[$pages]
Assert-FindAlertInput $replay.input $firstPage.nextCursor $null
Assert-FindAlertPage $replay $pages 'nonClosed' $null
if ((ConvertTo-Json -InputObject $replay.result -Depth 20 -Compress) -cne
    (ConvertTo-Json -InputObject $trace.matched[1].result -Depth 20 -Compress)) {
    throw 'Replay changed the saved rows, continuation or capture metadata.'
}

$closedCall = $trace.matched[$pages + 1]
Assert-FindAlertInput $closedCall.input $null 255
Assert-FindAlertPage $closedCall $expectedClosed.Count 'exact' 255
$closedRow = $closedCall.result.alerts[0]
if ($closedRow.id -cnotin $expectedClosed -or $closedRow.resolutionState.code -ne 255 -or
    $closedCall.result.complete -ne $false -or -not $closedCall.result.nextCursor) {
    throw 'The explicit Closed page did not return a known Closed alert and continuation.'
}

Save-FindAlertsCheck $run 'test-find-alerts-happy' @(
    'Active traversal matched independent states, membership and ordering including the old and custom-state alerts.'
    'Replaying the first continuation returned the same captured values and absolute deadline.'
    'The fresh exact Closed page returned an independently known Closed row and reported its applied filter.'
)
exit $LASTEXITCODE
