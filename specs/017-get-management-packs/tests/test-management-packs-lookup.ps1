#Requires -Version 7.5
param([Parameter(Mandatory)][string] $Profile, [Parameter(Mandatory)][string] $FixturePath, [string] $ResultPath)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/ManagementPackFixture.ps1"

$queries = @($knownId, $exactSystem, $exactDisplay, $fragment, $miss)
$instructions = ($queries | ForEach-Object { @{ query = $_ } | ConvertTo-Json -Compress }) -join "`n"
$trace = Invoke-ManagementPackCheck @"
Call $tool exactly once for each of these JSON arguments, in this order. Omit limit and cursor. Then stop.
$instructions
"@
if ($trace.calls.Count -ne $queries.Count) { throw 'Expected exactly five lookup calls.' }

$evidence = for ($index = 0; $index -lt $queries.Count; $index++) {
    $query = $queries[$index]
    $call = $trace.calls[$index]
    Assert-PackRequest $call $query
    $page = Assert-PackPage $call $query (Get-CatalogueMatch $query) 0
    @{ query = $page.query; match = $page.match; total = $page.total; returned = $page.packs.Count }
}
Save-ManagementPackCheck $trace.run 'test-management-packs-lookup' @(
    'The actual five queries matched the agreed GUID, exact system, exact display, contains and miss inputs.'
    'Each result matched the independently recorded catalogue field for field in order, with the predicted mode and total.'
) $evidence
exit $LASTEXITCODE
