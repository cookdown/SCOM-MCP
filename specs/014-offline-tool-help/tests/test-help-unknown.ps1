#Requires -Version 7.5
param([Parameter(Mandatory)][string] $Profile, [Parameter(Mandatory)][string] $Deployment,
    [string] $ExpectedSha256, [switch] $EnableWrites, [switch] $DisableDataWarehouse)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/OfflineHelpFixture.ps1"
$fixture = Get-OfflineHelpFixture $Profile $Deployment $ExpectedSha256 `
    -EnableWrites:$EnableWrites -DisableDataWarehouse:$DisableDataWarehouse
$run = Invoke-HelpClient $fixture 'Call scom_get_help exactly once with toolName scom_nonexistent_tool. Stop after the error. Do not follow the recovery hint.'
$trace = Get-HelpTrace $run
if ($trace.calls.Count -ne 1 -or $trace.calls[0].input.Count -ne 1 -or
    $trace.calls[0].input.toolName -cne 'scom_nonexistent_tool' -or $run.mcpErrors -ne 1) { throw 'Expected one failing help call.' }

# The shared harness counts MCP errors but omits their payload. Use only the matching tool_result.
$reply = @($trace.replies | Where-Object { $_.message.content.tool_use_id -contains $trace.calls[0].id })
if ($reply.Count -ne 1) { throw 'Missing matching tool result.' }
$item = $reply[0].message.content | Where-Object tool_use_id -CEQ $trace.calls[0].id
$failure = $reply[0].tool_use_result.structuredContent
if (-not $failure) {
    $payload = if ($item.content -is [string]) { $item.content } else { ($item.content.text -join '') }
    $failure = $payload | ConvertFrom-Json -AsHashtable
}
if (-not $item.is_error -or $failure.error -cne 'Unknown tool.' -or
    $failure.requestedName -cne 'scom_nonexistent_tool' -or $failure.recovery -notmatch 'scom_get_help with no arguments' -or
    $failure.guide -or $failure.tools) { throw 'Expected an explicit unknown-name error and catalogue recovery.' }

$fixture.notes.errorResult = $failure
$assertions = @('Only the requested unknown-name help call was made.',
    'Matched MCP error contains the exact name and catalogue recovery, with no invented guidance.')
& "$root/tests/Save-McpTestResult.ps1" -Summary $run -ProfilePath "$root/.claude/scom-$Profile.json" -Test 'test-help-unknown' -Assertions $assertions -Notes $fixture.notes -ResultPath "$PSScriptRoot/results/test-help-unknown.json"
exit $LASTEXITCODE
