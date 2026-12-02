# Shared fixture and structured-result assertions for story 017.
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
. "$root/tests/ScomMcpLabProfile.ps1"
$tool = 'scom_find_management_packs'
$profilePath = "$root/.claude/scom-$Profile.json"
$config = Get-ScomMcpLabProfile $Profile
$build = New-ScomMcpLabProcessStartInfo $Profile
Push-Location -LiteralPath $root
try { $command = (Resolve-Path -LiteralPath $config.command).Path }
finally { Pop-Location }
if ($command -ine $build.FileName) { throw 'The profile must launch the Release host in this worktree.' }

$fixture = Get-Content -Raw -LiteralPath $FixturePath | ConvertFrom-Json -AsHashtable -DateKind String
if ($fixture.profile -cne $Profile -or -not $fixture.group -or -not $fixture.identity -or -not $fixture.recordedAtUtc -or
    $fixture.packs.Count -le 100 -or @($fixture.packs.id | Sort-Object -Unique).Count -ne $fixture.packs.Count) {
    throw 'The independent catalogue does not satisfy the fixture minimum or profile.'
}

$nameComparer = [StringComparer]::OrdinalIgnoreCase
$comparison = [StringComparison]::OrdinalIgnoreCase
$ordered = [System.Collections.Generic.List[object]]::new()
foreach ($pack in $fixture.packs) {
    $packId = [guid]::Empty
    if ($pack.id -isnot [string] -or -not [guid]::TryParseExact($pack.id, 'D', [ref]$packId) -or
        $pack.name -isnot [string] -or $pack.version -isnot [string] -or $pack.sealed -isnot [bool] -or
        ($null -ne $pack.displayName -and $pack.displayName -isnot [string])) {
        throw 'The catalogue contains an invalid ID or pack field.'
    }

    if ($pack.displayName -ceq '') { $pack.displayName = $null }
    $ordered.Add($pack)
}
$ordered.Sort([Comparison[object]]{
    param($left, $right)
    if ($null -eq $left.displayName -and $null -ne $right.displayName) { return 1 }
    if ($null -ne $left.displayName -and $null -eq $right.displayName) { return -1 }
    $byDisplay = $nameComparer.Compare($left.displayName, $right.displayName)
    if ($byDisplay -ne 0) { return $byDisplay }
    $byName = $nameComparer.Compare($left.name, $right.name)
    if ($byName -ne 0) { return $byName }
    return [StringComparer]::Ordinal.Compare($left.id.ToLowerInvariant(), $right.id.ToLowerInvariant())
})

$knownId = '01c8b236-3bce-9dba-6f1c-c119bcdc2972'
$exactSystem = 'cookdown.lab.fixtures'
$exactDisplay = 'System Center Core Monitoring'
$fragment = 'Windows Server'
$miss = 'Cookdown.Lab.NoSuchPack'

function Find-CatalogueSubstring([string]$Query) {
    $ordered | Where-Object {
        $_.name.IndexOf($Query, $comparison) -ge 0 -or
        ($null -ne $_.displayName -and $_.displayName.IndexOf($Query, $comparison) -ge 0)
    }
}

function Get-CatalogueMatch([string]$Query) {
    if ($Query.Length -eq 0) { return @{ match = 'all'; rows = @($ordered.ToArray()) } }
    $id = [guid]::Empty
    if ([guid]::TryParse($Query, [ref]$id)) {
        return @{ match = 'id'; rows = @($ordered | Where-Object { [guid]$_.id -eq $id }) }
    }
    $exact = @($ordered | Where-Object { $nameComparer.Equals($_.name, $Query) -or $nameComparer.Equals($_.displayName, $Query) })
    if ($exact.Count -gt 0) { return @{ match = 'exact'; rows = $exact } }
    return @{ match = 'contains'; rows = @(Find-CatalogueSubstring $Query) }
}

$guidRows = (Get-CatalogueMatch $knownId).rows
$systemRows = (Get-CatalogueMatch $exactSystem).rows
$displayRows = (Get-CatalogueMatch $exactDisplay).rows
$fragmentRows = Get-CatalogueMatch $fragment
if ($guidRows.Count -ne 1 -or $guidRows[0].name -cne 'System.Library' -or
    $systemRows.Count -ne 1 -or $systemRows[0].name -cne 'Cookdown.Lab.Fixtures' -or
    @(Find-CatalogueSubstring $exactSystem).Count -le $systemRows.Count -or
    $displayRows.Count -lt 1 -or -not @($displayRows | Where-Object { $nameComparer.Equals($_.displayName, $exactDisplay) }).Count -or
    @(Find-CatalogueSubstring $exactDisplay).Count -le $displayRows.Count -or
    $fragmentRows.match -cne 'contains' -or $fragmentRows.rows.Count -lt 1 -or
    (Get-CatalogueMatch $miss).rows.Count -ne 0 -or -not @($ordered | Where-Object { $null -eq $_.displayName }).Count) {
    throw 'The independent catalogue is missing a required lookup role or null-display row.'
}

function Invoke-ManagementPackCheck([string]$Prompt) {
    $run = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool $tool -Prompt $Prompt |
        Out-String | ConvertFrom-Json -DateKind String
    if ($run.harnessExitCode -ne 0) { throw "Claude Code harness failed ($($run.failure)). See ignored raw output." }
    $events = Get-Content -LiteralPath (Join-Path $root $run.rawOutput) | ForEach-Object {
        ConvertFrom-Json -InputObject $_ -AsHashtable -Depth 70 -DateKind String
    }
    $calls = @($events | Where-Object type -eq 'assistant' | ForEach-Object { $_.message.content } | Where-Object type -eq 'tool_use')
    $replies = @($events | Where-Object type -eq 'user')
    $qualifiedName = "mcp__$($run.server.key)__$tool"
    $callIds = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $matched = foreach ($call in $calls) {
        if ($call.name -cne $qualifiedName -or -not $callIds.Add($call.id)) { throw 'Unexpected tool or duplicate call ID.' }
        $eventsForCall = @($replies | Where-Object { $_.message.content.tool_use_id -ccontains $call.id })
        if ($eventsForCall.Count -ne 1) { throw 'The matched tool result is missing or ambiguous.' }
        $event = $eventsForCall[0]
        $items = @($event.message.content | Where-Object tool_use_id -CEQ $call.id)
        if ($items.Count -ne 1) { throw 'The call must have exactly one matched tool result.' }
        $item = $items[0]
        $toolResultsInEvent = @($event.message.content | Where-Object type -EQ 'tool_result')
        $result = if ($toolResultsInEvent.Count -eq 1 -and $toolResultsInEvent[0].tool_use_id -ceq $call.id) {
            $event.tool_use_result.structuredContent
        }
        if ($null -eq $result) {
            $text = if ($item.content -is [string]) { $item.content } else { $item.content.text -join '' }
            $result = $text | ConvertFrom-Json -AsHashtable -DateKind String
        }
        @{ input = $call.input; isError = $item.is_error -eq $true; result = $result }
    }
    if ($run.mcpErrors -ne 0 -or $run.toolCalls -ne $calls.Count) { throw 'Unexpected MCP errors or call count.' }
    @{ run = $run; calls = @($matched) }
}

function Assert-PackRequest($Call, [string]$Query, [string]$Cursor = '') {
    $count = if ($Cursor) { 2 } else { 1 }
    if ($Call.input.Count -ne $count -or $Call.input.query -isnot [string] -or $Call.input.query -cne $Query -or
        ($Cursor -and ($Call.input.cursor -isnot [string] -or $Call.input.cursor -cne $Cursor))) {
        throw 'The recorded client request differs from the required wire arguments.'
    }
}

function Assert-PackPage($Call, [string]$Query, $Expected, [int]$Offset) {
    $total = $Expected.rows.Count
    $count = [Math]::Min(100, $total - $Offset)
    $hasNext = $Offset + $count -lt $total
    $page = $Call.result.managementPacks
    $expectedKeys = @('match','packs','query','total')
    if ($hasNext) { $expectedKeys += 'nextCursor' }
    if ($Call.isError -or $Call.result.Count -ne 1 -or $null -eq $page -or
        (($page.Keys | Sort-Object) -join ',') -cne (($expectedKeys | Sort-Object) -join ',') -or
        $page.query -isnot [string] -or $page.query -cne $Query -or
        $page.match -isnot [string] -or $page.match -cne $Expected.match -or
        $page.total -isnot [long] -or $page.total -ne $total -or
        $page.packs -isnot [System.Collections.IList] -or $page.packs.Count -ne $count -or
        ($hasNext -and ($page.nextCursor -isnot [string] -or -not $page.nextCursor))) {
        throw "Result envelope, JSON types, total, row count or continuation differs at offset $Offset."
    }

    for ($index = 0; $index -lt $count; $index++) {
        $actual = $page.packs[$index]
        $row = $Expected.rows[$Offset + $index]
        $hasDisplay = $null -ne $row.displayName
        $fields = if ($hasDisplay) { 'displayName,name,sealed,version' } else { 'name,sealed,version' }
        if ((($actual.Keys | Sort-Object) -join ',') -cne $fields -or
            $actual.name -isnot [string] -or $actual.name -cne $row.name -or
            $actual.version -isnot [string] -or $actual.version -cne $row.version -or
            $actual.sealed -isnot [bool] -or $actual.sealed -ne $row.sealed -or
            ($hasDisplay -and ($actual.displayName -isnot [string] -or $actual.displayName -cne $row.displayName))) {
            throw "The returned row differs from the independent catalogue at offset $($Offset + $index)."
        }
    }

    return $page
}

function Save-ManagementPackCheck($Run, [string]$Test, [string[]]$Assertions, [object[]]$Results) {
    $Run.results = $Results
    $notes = @{
        managementGroup = $fixture.group
        identity = $fixture.identity
        observedAtUtc = $fixture.recordedAtUtc
        catalogueRows = $fixture.packs.Count
        nullDisplayNames = @($ordered | Where-Object { $null -eq $_.displayName }).Count
        hostSha256 = (Get-FileHash -LiteralPath $command).Hash
    }
    $outputPath = if ($ResultPath) { $ResultPath } else { "$PSScriptRoot/results/$Test.json" }
    & "$root/tests/Save-McpTestResult.ps1" -Summary $Run -ProfilePath $profilePath -Test $Test `
        -ResultPath $outputPath -Assertions $Assertions -Notes $notes
}
