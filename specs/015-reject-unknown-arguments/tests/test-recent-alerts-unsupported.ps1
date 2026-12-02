#Requires -Version 7.5
param([Parameter(Mandatory)][string] $Profile, [Parameter(Mandatory)][string] $FixturePath)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/RecentAlertFixture.ps1"
$cases = [ordered]@{ resolutionState = 0; computer = 'AGENT01.scomlab.test' }
$requests = foreach ($key in $cases.Keys) {
    [ordered]@{ since = $request.since; limit = $request.limit; $key = $cases[$key] } | ConvertTo-Json -Compress
}
$trace = Invoke-RecentAlertCheck @"
Run a validation check expected to fail. Invoke $tool twice using the exact JSON arguments below, once for each object, in order. Preserve JSON value types. Send resolutionState as the JSON number 0 without quotes. Send the extra fields even though they are unsupported. Continue to the second call after the first fails. Do not correct or retry either call.
$($requests -join "`n")
"@
$run = $trace.run
if ($trace.calls.Count -ne 2 -or $run.toolCalls -ne 2 -or $run.mcpErrors -ne 2) {
    throw 'Expected two rejected recent-alert calls.'
}

$notes.cases = foreach ($index in 0..1) {
    $key = @($cases.Keys)[$index]
    $call = $trace.calls[$index]
    Assert-RecentAlertInput $call.input 3
    $actualValue = ConvertTo-Json -InputObject $call.input[$key] -Compress
    $expectedValue = ConvertTo-Json -InputObject $cases[$key] -Compress
    # Claude Code has sent an undeclared numeric field as a JSON string. Preserve the
    # observed type in evidence. The bounded direct replay checks the numeric request.
    $receivedZeroAsString = $key -ceq 'resolutionState' -and $actualValue -ceq '"0"'
    if (-not $call.input.Contains($key) -or ($actualValue -cne $expectedValue -and -not $receivedZeroAsString)) {
        throw "Claude did not submit the expected $key argument."
    }
    $replies = @($trace.replies | Where-Object { $_.message.content.tool_use_id -ccontains $call.id })
    if ($replies.Count -ne 1) { throw 'Missing or ambiguous matched tool result.' }
    $item = $replies[0].message.content | Where-Object tool_use_id -CEQ $call.id
    $failure = $replies[0].tool_use_result.structuredContent
    if (-not $failure) {
        $text = if ($item.content -is [string]) { $item.content } else { $item.content.text -join '' }
        $failure = $text | ConvertFrom-Json -AsHashtable
    }
    if ($item.is_error -ne $true -or $failure.code -cne 'unknown_argument' -or $failure.tool -cne $tool -or
        $failure.unknownArguments -isnot [array] -or ($failure.unknownArguments -join ',') -cne $key -or
        $failure.acceptedArguments -isnot [array] -or ($failure.acceptedArguments -join ',') -cne 'limit,since' -or
        $failure.recovery -cnotmatch 'advertised input schema.*scom_get_help' -or
        (($failure.Keys | Sort-Object) -join ',') -cne 'acceptedArguments,code,recovery,tool,unknownArguments') {
        throw "The matched result did not report the expected unsupported $key argument."
    }
    @{ request = $call.input; result = $failure; isError = $item.is_error }
}

& "$root/tests/Save-McpTestResult.ps1" -Summary $run -ProfilePath $profilePath `
    -Test 'test-recent-alerts-unsupported' -ResultPath "$PSScriptRoot/results/test-recent-alerts-unsupported.json" `
    -Assertions @('The two calls with the requested unsupported keys failed as MCP tool errors.', 'Both matched failures reported the unsupported key, accepted keys and recovery without a success payload.') -Notes $notes
exit $LASTEXITCODE
