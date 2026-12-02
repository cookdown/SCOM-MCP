#Requires -Version 7.5
param([Parameter(Mandatory)][string] $Profile, [Parameter(Mandatory)][string] $FixturePath, [string] $ResultPath)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/ManagementPackFixture.ps1"

$trace = Invoke-ManagementPackCheck @"
Call $tool first with exactly {"query":""}, omitting limit and cursor.
While managementPacks.nextCursor is present, call again with query as the empty string and cursor as that nextCursor verbatim. Omit limit.
Stop when nextCursor is absent.
"@
$expected = Get-CatalogueMatch ''
if ($trace.calls.Count -ne [Math]::Ceiling($expected.rows.Count / 100)) { throw 'Unexpected page count.' }

$cursor = ''
$offset = 0
$seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
$evidence = foreach ($call in $trace.calls) {
    Assert-PackRequest $call '' $cursor
    $page = Assert-PackPage $call '' $expected $offset
    $offset += $page.packs.Count
    $cursor = $page.nextCursor
    if ($cursor -and -not $seen.Add($cursor)) { throw 'A continuation unexpectedly repeated.' }
    @{ total = $page.total; returned = $page.packs.Count; hasNextCursor = [bool]$cursor }
}
if ($offset -ne $expected.rows.Count -or $cursor) { throw 'The client did not traverse the complete catalogue.' }
Save-ManagementPackCheck $trace.run 'test-management-packs-pages' @(
    'The actual blank-query calls omitted limit and followed each preceding cursor verbatim.'
    'The default pages matched every independent catalogue row in order and held a fixed total.'
    'Rows without a display name omitted it, and the final page omitted nextCursor.'
) $evidence
exit $LASTEXITCODE
