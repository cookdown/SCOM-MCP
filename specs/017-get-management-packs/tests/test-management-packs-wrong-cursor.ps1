#Requires -Version 7.5
param([Parameter(Mandatory)][string] $Profile, [Parameter(Mandatory)][string] $FixturePath, [string] $ResultPath)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/ManagementPackFixture.ps1"

$trace = Invoke-ManagementPackCheck @"
Call $tool with exactly {"query":""}, omitting limit and cursor.
Then call again with query "Windows Server" and cursor equal to the first call's managementPacks.nextCursor verbatim. Omit limit.
Stop after the second call and do not retry.
"@
if ($trace.calls.Count -ne 2) { throw 'Expected exactly two calls.' }
$initial, $wrong = $trace.calls
Assert-PackRequest $initial ''
$page = Assert-PackPage $initial '' (Get-CatalogueMatch '') 0
Assert-PackRequest $wrong $fragment $page.nextCursor
if ($wrong.isError -or $wrong.result.Count -ne 1 -or $wrong.result.error -isnot [string] -or
    $wrong.result.error -cnotmatch 'different query.*Start a fresh query without a cursor') {
    throw 'The changed-query cursor did not return the expected structured error and recovery.'
}
Save-ManagementPackCheck $trace.run 'test-management-packs-wrong-cursor' @(
    'The blank first page matched the catalogue and supplied a nextCursor.'
    'The actual different-query call reused that cursor and returned only the structured recovery error.'
) @(@{ total = $page.total; returned = $page.packs.Count; hasNextCursor = $true }, $wrong.result)
exit $LASTEXITCODE
