#Requires -Version 7.5
param(
    [Parameter(Mandatory)][string] $Profile,
    [Parameter(Mandatory)][string] $FixturePath,
    [string] $ResultPath
)

. "$PSScriptRoot/InventoryCheck.ps1"

$expected = @{}
foreach ($server in $fixture.roles.Windows) { $expected.Add($server.id, @{row=$server; platform='windows'}) }
$linuxIds = @($fixture.roles.Linux | ForEach-Object { $_.id })
foreach ($server in $fixture.roles.Unix) {
    $expected.Add($server.id, @{row=$server; platform=$(if ($server.id -in $linuxIds) { 'linux' } else { 'unix' })})
}
if ($expected.Count -lt 4 -or !$fixture.sameNameService.Count) { throw 'The estate fixture needs multiple pages and a same-name exclusion.' }
$trace = Invoke-InventoryCheck @"
Use only $inventoryName. First send the JSON object {"limit":3}, with limit a JSON integer.
While inventory.nextCursor is present, continue with exactly {"limit":3,"cursor":"the previous nextCursor verbatim"}.
Stop after the final page. Send no other keys or calls.
"@

$seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
$cursor = $null
$initial = $trace.calls[0].result.inventory
foreach ($call in $trace.calls) {
    $page = $call.result.inventory
    $rows = @(Read-InventoryPage $page)
    $inputArgs = $call.arguments
    if ($inputArgs.limit -isnot [long] -or $inputArgs.limit -ne 3 -or
        $inputArgs.Count -ne $(if ($cursor) { 2 } else { 1 }) -or $inputArgs.cursor -cne $cursor -or
        ($cursor -and $inputArgs.cursor -isnot [string]) -or
        $page.limit -ne 3 -or $page.scope -cne 'estate' -or $page.criteria.type -cne 'server' -or $page.criteria.match -cne 'exact' -or
        !$page.coverage.complete -or $page.captured -ne $expected.Count -or
        $page.captureStartedAtUtc -cne $initial.captureStartedAtUtc -or $page.captureCompletedAtUtc -cne $initial.captureCompletedAtUtc -or
        $page.expiresAtUtc -cne $initial.expiresAtUtc) {
        throw 'Unexpected paging input, capture metadata or coverage.'
    }
    foreach ($family in 'Windows','Unix','Linux') {
        $expectedStatus = if ($null -eq $fixture.classes[$family]) { 'absent' } else { 'searched' }
        $actual = @($page.coverage.families | Where-Object name -CEQ $family.ToLowerInvariant())
        if ($actual.Count -ne 1 -or $actual[0].status -cne $expectedStatus) { throw "Incorrect coverage for $family." }
    }
    foreach ($row in $rows) {
        $oracle = $expected[$row.id]
        if (!$seen.Add($row.id) -or !$oracle -or $row.platform -cne $oracle.platform -or
            $row.qualifiedName -cne $oracle.row.name -or $row.class.name -cnotin $oracle.row.class -or $row.id -in $fixture.sameNameService.id) {
            throw 'A page contained a duplicate, unexpected server or incorrect identity.'
        }
    }
    $cursor = $page.nextCursor
    if ($null -ne $cursor -and ($cursor -isnot [string] -or !$cursor)) { throw 'Expected an opaque continuation string.' }
}
if ($trace.calls.Count -lt 2 -or $cursor -or $seen.Count -ne $expected.Count) { throw 'Expected the complete server ID set across pages.' }
$observed = @($expected.Values.platform | Sort-Object -Unique)
Save-InventoryCheck $trace.summary 'test-inventory-server-pages' @(
    'Matched each cursor handoff by call ID and JSON input.'
    'All distinct returned IDs, computer names, classes and platforms matched the independent estate record.'
    'The same-name non-server was excluded and all platform family statuses matched the fixture.'
) @{callIds=@($trace.calls.id); pages=$trace.calls.Count; servers=$seen.Count; livePlatforms=$observed; platformsWithoutLiveInstances=@('windows','linux','unix' | Where-Object { $_ -notin $observed })}
