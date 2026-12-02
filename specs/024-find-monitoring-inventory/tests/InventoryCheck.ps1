$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$tool = 'scom_find_monitoring_inventory'
$workflowTool = 'scom_get_object_effective_monitoring'
$profilePath = Join-Path $repo ".claude/scom-$Profile.json"
$fixture = Get-Content -LiteralPath $FixturePath -Raw | ConvertFrom-Json -AsHashtable -Depth 30 -DateKind String
$servers = (Get-Content -LiteralPath $profilePath -Raw | ConvertFrom-Json -AsHashtable).mcpServers
if ($servers.Count -ne 1 -or $fixture.profile -cne $Profile -or !$fixture.managementGroup -or !$fixture.identity) {
    throw 'Provide the independently qualified fixture and its single-server profile.'
}
$serverKey = @($servers.Keys)[0]
$inventoryName = "mcp__${serverKey}__$tool"
$workflowName = "mcp__${serverKey}__$workflowTool"

function Get-InventoryTrace([object[]] $Events) {
    $turn = 1
    $calls = [Collections.Generic.List[object]]::new()
    $byId = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    foreach ($event in $Events) {
        if ($event.type -ceq 'assistant') {
            foreach ($item in $event.message.content) {
                if ($item.type -cne 'tool_use') { continue }
                if ($item.id -isnot [string] -or !$item.id -or $item.input -isnot [Collections.IDictionary]) { throw 'Invalid wire invocation.' }
                $call = [pscustomobject]@{id=$item.id; name=$item.name; turn=$turn; arguments=$item.input; result=$null}
                $byId.Add($item.id, $call)
                $calls.Add($call)
            }
        } elseif ($event.type -ceq 'user') {
            $items = @($event.message.content | Where-Object type -CEQ 'tool_result')
            foreach ($item in $items) {
                if (!$byId.ContainsKey($item.tool_use_id)) { throw 'MCP result without a matching invocation.' }
                $call = $byId[$item.tool_use_id]
                if ($call.turn -ne $turn -or $call.result -or $item.is_error -eq $true) { throw 'Unexpected or failed MCP result.' }
                if ($items.Count -eq 1 -and $event.tool_use_result.structuredContent) {
                    $call.result = $event.tool_use_result.structuredContent
                } else {
                    $json = if ($item.content -is [string]) { $item.content } else {
                        ($item.content | Where-Object type -CEQ 'text').text -join ''
                    }
                    $call.result = ConvertFrom-Json -InputObject $json -AsHashtable -Depth 60 -DateKind String
                }
            }
        } elseif ($event.type -ceq 'result') {
            if ($event.is_error -eq $true) { throw 'Claude Code reported an error.' }
            $turn++
        }
    }
    if (!$calls.Count -or @($calls | Where-Object { $_.result -isnot [Collections.IDictionary] }).Count) {
        throw 'Missing structured tool result.'
    }
    $calls.ToArray()
}

function Invoke-InventoryCheck([string] $Prompt) {
    $summary = & "$repo/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool $tool -Prompt $Prompt |
        Out-String | ConvertFrom-Json -Depth 60 -DateKind String
    if ($LASTEXITCODE -ne 0 -or $summary.harnessExitCode -ne 0 -or $summary.mcpErrors -ne 0) {
        throw 'Inventory client run failed. See its raw transcript in tests/.out.'
    }
    $events = @(Get-Content -LiteralPath (Join-Path $repo $summary.rawOutput) | ForEach-Object {
        ConvertFrom-Json -InputObject $_ -AsHashtable -Depth 60 -DateKind String
    })
    $calls = @(Get-InventoryTrace $events)
    if (@($calls | Where-Object name -CNE $inventoryName).Count -or $calls.Count -ne $summary.toolCalls) {
        throw 'The transcript contains unexpected calls.'
    }
    [pscustomobject]@{summary=$summary; calls=$calls}
}

function Assert-InventoryGuid($Value) {
    $parsed = [guid]::Empty
    if ($Value -isnot [string] -or ![guid]::TryParseExact($Value, 'D', [ref]$parsed) -or $parsed -eq [guid]::Empty) {
        throw 'Expected a nonempty JSON GUID string.'
    }
}

function Read-InventoryPage($Page) {
    if ($Page.managementGroup -cne $fixture.managementGroup -or $Page.limit -isnot [long] -or
        $Page.returned -isnot [long] -or $Page.captured -isnot [long] -or
        $Page.coverage.complete -isnot [bool] -or $Page.coverage.families -isnot [Collections.IList] -or
        $Page.coverage.issues -isnot [Collections.IList] -or $Page.groups -isnot [Collections.IList]) {
        throw 'Incorrect page group, counts, coverage or array types.'
    }
    $rows = @(foreach ($group in $Page.groups) {
        if ($group.role -isnot [string] -or $group.rows -isnot [Collections.IList]) { throw 'Invalid row group.' }
        foreach ($row in $group.rows) {
            Assert-InventoryGuid $row.id
            Assert-InventoryGuid $row.class.id
            if ($row.role -cne $group.role -or !$row.displayName -or !$row.class.name -or $row.health -isnot [string]) {
                throw 'A selectable inventory row is missing its role, name, class or stored health.'
            }
            if ($Page.root) {
                $parent = $Page.root.id
                if (!$row.path.Count) { throw 'Missing scoped relationship path.' }
                foreach ($edge in $row.path) {
                    Assert-InventoryGuid $edge.childId
                    Assert-InventoryGuid $edge.relationshipId
                    if ($edge.parentId -cne $parent -or !$edge.relationshipClass) { throw 'Broken relationship path.' }
                    $parent = $edge.childId
                }
                if ($parent -cne $row.id -or $row.id -ceq $Page.root.id) { throw 'Path does not end at a descendant.' }
            }
            $row
        }
    })
    if ($rows.Count -ne $Page.returned -or $rows.Count -gt $Page.limit -or $Page.captured -lt $Page.returned -or
        @($rows.id | Sort-Object -Unique).Count -ne $rows.Count) {
        throw 'Incorrect or duplicate page rows.'
    }
    $rows
}

function Save-InventoryCheck($Summary, [string] $Test, [string[]] $Assertions, [hashtable] $Notes) {
    $Notes.revision = git -C $repo rev-parse HEAD
    $Notes.managementGroup = $fixture.managementGroup
    $Notes.identity = $fixture.identity
    $Notes.fixtureObservedAtUtc = $fixture.observedAtUtc
    $destination = if ($ResultPath) { $ResultPath } else { Join-Path $PSScriptRoot "results/$Test.json" }
    $receipt = @{Summary=$Summary; ProfilePath=$profilePath; Test=$Test; ResultPath=$destination; Assertions=$Assertions; Notes=$Notes}
    & "$repo/tests/Save-McpTestResult.ps1" @receipt
    if ($LASTEXITCODE -ne 0) { throw 'The redacted inventory result could not be saved.' }
}
