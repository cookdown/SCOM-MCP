#Requires -Version 7.5
param([Parameter(Mandatory)][string] $Profile, [Parameter(Mandatory)][string] $Deployment,
    [string] $ExpectedSha256, [switch] $EnableWrites, [switch] $DisableDataWarehouse)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/OfflineHelpFixture.ps1"
$fixture = Get-OfflineHelpFixture $Profile $Deployment $ExpectedSha256 `
    -EnableWrites:$EnableWrites -DisableDataWarehouse:$DisableDataWarehouse
$run = Invoke-HelpClient $fixture 'Call scom_get_help with {}. Wait for the catalogue. If scom_list_recent_alerts is listed, call scom_get_help with that exact toolName. Only make those two help calls, in order.'
$trace = Get-HelpTrace $run
$selected = 'scom_list_recent_alerts'
if ($trace.calls.Count -ne 2 -or $trace.calls[0].input.Count -ne 0 -or
    $trace.calls[1].input.Count -ne 1 -or $trace.calls[1].input.toolName -cne $selected -or
    $run.toolCalls -ne 2 -or $run.mcpErrors -ne 0) { throw 'Expected catalogue then named help.' }

$catalogue, $detail = $run.results
$installed = $fixture.discovery.tools
$version = $fixture.discovery._meta.'io.modelcontextprotocol/serverInfo'.version
if ($catalogue.serverVersion -cne $version -or $detail.serverVersion -cne $version -or
    $catalogue.detailHint -notmatch 'toolName' -or $catalogue.tools.Count -ne $installed.Count) { throw 'Catalogue metadata mismatch.' }
foreach ($tool in $installed) {
    $rows = @($catalogue.tools | Where-Object name -CEQ $tool.name)
    if ($rows.Count -ne 1 -or -not $rows[0].purpose -or $rows[0].changesScom -isnot [bool] -or
        $rows[0].changesScom -ne (-not $tool.annotations.readOnlyHint)) { throw "Catalogue mismatch for $($tool.name)." }
}
$schema = ($installed | Where-Object name -CEQ $selected).inputSchema | ConvertTo-Json -Depth 30 -Compress
$reported = $detail.inputSchema | ConvertTo-Json -Depth 30 -Compress
$example = $detail.guide.exampleArguments | ConvertTo-Json -Depth 10 -Compress
if ($detail.name -cne $selected -or $schema -cne $reported -or -not (Test-Json -Json $example -Schema $schema) -or
    $detail.guide.exampleArguments.limit -notin (1..200)) { throw 'Example or input contract mismatch.' }
if ($detail.guide.whenToUse -notmatch 'time raised' -or $detail.guide.whenToUse -notmatch 'Closed' -or
    $detail.guide.limitations -notmatch 'older active' -or $detail.guide.result -notmatch 'truncated means additional' -or
    $detail.guide.nextStep -notmatch 'alerts\[\]\.id to scom_get_alert\.id') { throw 'Missing recent-alert guidance.' }

$assertions = @('Two help calls in order, with exact inputs and no other tool.',
    'Catalogue parity, write flags and version match independent tools/list.',
    'Selected schema and example match discovery. Guidance covers raised time, Closed, older active alerts, truncation and alert ID handoff.')
& "$root/tests/Save-McpTestResult.ps1" -Summary $run -ProfilePath "$root/.claude/scom-$Profile.json" -Test 'test-help-catalogue' -Assertions $assertions -Notes $fixture.notes -ResultPath "$PSScriptRoot/results/test-help-catalogue.json"
exit $LASTEXITCODE
