$repo = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$tool = 'scom_get_object_health_tree'

function Assert-TreeJson($Actual, $Expected, [string] $Label) {
    if ($Expected -is [Collections.IDictionary]) {
        if ($Actual -isnot [Collections.IDictionary] -or $Actual.Count -ne $Expected.Count) { throw "$Label has unexpected JSON fields." }
        foreach ($key in $Expected.Keys) {
            if ($Actual.Keys -cnotcontains $key) { throw "$Label is missing $key." }
            Assert-TreeJson $Actual[$key] $Expected[$key] "$Label.$key"
        }
    } elseif ($Expected -is [Collections.IList]) {
        if ($Actual -isnot [Collections.IList] -or $Actual.Count -ne $Expected.Count) { throw "$Label has the wrong JSON array length." }
        for ($i = 0; $i -lt $Expected.Count; $i++) { Assert-TreeJson $Actual[$i] $Expected[$i] "$Label[$i]" }
    } elseif ($null -eq $Expected) {
        if ($null -ne $Actual) { throw "$Label is not null." }
    } elseif ($Expected -is [int] -or $Expected -is [long]) {
        if (($Actual -isnot [int] -and $Actual -isnot [long]) -or $Actual -ne $Expected) { throw "$Label has the wrong JSON integer." }
    } elseif ($null -eq $Actual -or $Actual.GetType() -ne $Expected.GetType() -or $Actual -cne $Expected) {
        throw "$Label differs from the expected JSON value or type."
    }
}

function Invoke-TreeCall([Collections.IDictionary] $Arguments) {
    $argsJson = ConvertTo-Json -InputObject $Arguments -Compress
    $prompt = "Call $tool exactly once with this exact JSON argument object: $argsJson. Send only the keys shown, preserve JSON value types, then stop."
    $started = [datetime]::UtcNow
    $summary = & "$repo/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool $tool -Prompt $prompt |
        Out-String | ConvertFrom-Json -Depth 70 -DateKind String
    $ended = [datetime]::UtcNow
    if ($LASTEXITCODE -ne 0 -or $summary.harnessExitCode -ne 0 -or $summary.mcpErrors -ne 0 -or
        $summary.toolCalls -ne 1 -or $summary.results.Count -ne 1) {
        throw 'Expected exactly one successful MCP tool response. See ignored raw output.'
    }
    $events = Get-Content -LiteralPath (Join-Path $repo $summary.rawOutput) | ForEach-Object {
        ConvertFrom-Json -InputObject $_ -AsHashtable -Depth 70 -DateKind String
    }
    $calls = @($events | Where-Object type -CEQ 'assistant' | ForEach-Object { $_.message.content } | Where-Object type -CEQ 'tool_use')
    if ($calls.Count -ne 1 -or $calls[0].name -cne "mcp__$($summary.server.key)__$tool" -or
        $calls[0].id -isnot [string] -or !$calls[0].id) { throw 'Expected one invocation of the exact tool with a call ID.' }

    $call = $calls[0]
    Assert-TreeJson $call.input $Arguments 'Wire input'
    $matching = @($events | Where-Object type -CEQ 'user' | ForEach-Object {
        $event = $_
        $items = @($event.message.content | Where-Object type -CEQ 'tool_result')
        foreach ($item in $items) {
            if ($item.tool_use_id -cne $call.id) { continue }
            if ($item.is_error -eq $true) { throw 'The matched response was an MCP error.' }
            if ($items.Count -eq 1 -and $null -ne $event.tool_use_result.structuredContent) {
                $event.tool_use_result.structuredContent
            } else {
                $json = if ($item.content -is [string]) { $item.content } else {
                    ($item.content | Where-Object type -CEQ 'text').text -join ''
                }
                ConvertFrom-Json -InputObject $json -AsHashtable -Depth 70 -DateKind String
            }
        }
    })
    if ($matching.Count -ne 1) { throw 'Missing or duplicate matched response.' }
    [pscustomobject]@{ summary = $summary; result = $matching[0]; input = $call.input; callId = $call.id; started = $started; ended = $ended }
}

function Read-TreeRecord([string] $Destination) {
    $recorder = Join-Path $repo 'tests/fixtures/lab/scripts/Get-ObjectHealthTreeFixture.ps1'
    $recorderArguments = @('-Profile', $Profile, '-ExpectedGroup', $ExpectedGroup, '-ComputerId', $ComputerId.ToString('D'),
        '-OperatingSystemId', $OperatingSystemId.ToString('D'), '-Phase', 'Error', '-GeneratedAlertId', $GeneratedAlertId.ToString('D'))
    $json = & powershell.exe -NoProfile -NonInteractive -File $recorder @recorderArguments | Out-String
    if ($LASTEXITCODE -ne 0) { throw 'Independent Error-state SDK recording failed.' }
    $record = ConvertFrom-Json -InputObject $json -AsHashtable -Depth 50 -DateKind String
    if ($record.phase -cne 'Error' -or $record.profile -cne $Profile -or $record.managementGroup -cne $ExpectedGroup -or
        !$record.identity -or $record.computer.id -cne $ComputerId.ToString('D') -or
        $record.operatingSystem.id -cne $OperatingSystemId.ToString('D') -or $record.fixtureAlert.id -cne $GeneratedAlertId.ToString('D')) {
        throw 'The recorder did not confirm the assigned Error fixture and identity.'
    }
    $path = Join-Path $repo "tests/fixtures/local/$Destination"
    New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force | Out-Null
    Set-Content -LiteralPath $path -Value $json -Encoding utf8
    $record
}

function Get-ExpectedTree($Record, [bool] $Cut) {
    $rows = @{}
    foreach ($row in $Record.nodes) { $rows[$row.key] = $row }
    $keys = @($Record.orderedKeys)
    if ($Cut) { $keys = @($keys | Select-Object -First $Record.cutLimit) }
    $numbers = @{}
    for ($i = 0; $i -lt $keys.Count; $i++) { $numbers[$keys[$i]] = $i + 1 }

    # The cut is deliberately at the fixture's in-tree Computer dependency. Every
    # dependency in that prefix is unread. Other aggregate edges within the prefix remain.
    $parents = @{}
    $cuts = @{}
    foreach ($key in $keys) {
        $row = $rows[$key]
        if ($Cut -and ($row.Contains('memberCount') -or @($row.childKeys | Where-Object { !$numbers.ContainsKey($_) }).Count)) {
            $cuts[$key] = @{ code = 'nodeLimit'; reason = 'The node limit was reached.' }
        }
        if ($Cut -and $row.Contains('memberCount')) { continue }
        foreach ($child in $row.childKeys) {
            if (!$numbers.ContainsKey($child) -or $child -ceq $Record.rootKey) { continue }
            if (!$parents.ContainsKey($child)) { $parents[$child] = [Collections.Generic.List[int]]::new() }
            if (!$parents[$child].Contains($numbers[$key])) { $parents[$child].Add($numbers[$key]) }
        }
    }

    $paths = [Collections.Generic.List[object]]::new()
    $objectIds = [Collections.Generic.List[string]]::new()
    $nodes = @(foreach ($key in $keys) {
        $row = $rows[$key]
        if (!$objectIds.Contains($row.objectId)) { $objectIds.Add($row.objectId) }
        $monitor = @{}
        foreach ($field in 'id','name','displayName','kind') {
            if ($row.monitor.Contains($field)) { $monitor[$field] = $row.monitor[$field] }
        }
        $node = @{ node = $numbers[$key]; objectId = $row.objectId; monitor = $monitor; state = $row.state }
        if ($key -cne $Record.rootKey) { $node.parents = $parents[$key].ToArray() }
        if ($row.monitor.Contains('rollup')) { $node.rollup = $row.monitor.rollup }
        if (!$Cut -and $row.Contains('memberCount')) { $node.memberCount = $row.memberCount }
        if ($cuts.ContainsKey($key)) { $node.cut = $cuts[$key] }
        if ($node.cut -or !$row.childKeys.Count) {
            $path = [Collections.Generic.List[int]]::new()
            $current = $key
            while ($true) {
                $path.Insert(0, $numbers[$current])
                if ($current -ceq $Record.rootKey) { break }
                $parent = $parents[$current][0]
                if ($parent -ge $numbers[$current]) { throw 'Independent first parents do not lead to the root.' }
                $current = $keys[$parent - 1]
            }
            $paths.Add(@{ end = $(if ($node.cut) { 'cut' } else { 'deepest' }); nodes = $path.ToArray() })
        }
        $node
    })

    $object = @{}
    foreach ($key in $Record.computer.Keys) { $object[$key] = $Record.computer[$key] }
    $object.state = $rows[$Record.rootKey].state
    @{
        object = $object
        complete = !$Cut
        nodes = $nodes
        memberObjects = @(foreach ($id in $objectIds) {
            if ($id -cne $Record.computer.id) { $Record.objectFacts | Where-Object id -CEQ $id }
        })
        paths = $paths.ToArray()
    }
}

function Test-TreeSuccess([bool] $Cut, [string] $Test) {
    $before = Read-TreeRecord 'expected-object-health-tree.json'
    $expected = Get-ExpectedTree $before $Cut
    $arguments = [ordered]@{ objectId = $before.computer.id }
    if ($Cut) { $arguments.limit = [int]$before.cutLimit }
    $trace = Invoke-TreeCall $arguments
    $after = Read-TreeRecord "$Test-after.json"
    foreach ($field in 'identity','requiredPath','orderedKeys','nodes','objectFacts') {
        Assert-TreeJson $after[$field] $before[$field] "Independent recording $field"
    }
    Assert-TreeJson (Get-ExpectedTree $after $Cut) $expected 'Before/after expected result'

    $result = $trace.result
    if ($result -isnot [Collections.IDictionary] -or $result.Count -ne 1 -or
        $result.Keys -cnotcontains 'objectHealthTree') { throw 'Expected only objectHealthTree.' }
    $tree = $result.objectHealthTree
    if ($tree.readAt -isnot [string] -or $tree.readAt -cnotmatch '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,7})?Z$') {
        throw 'readAt is not an ISO 8601 UTC string.'
    }
    $readAt = [datetime]::Parse($tree.readAt, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
    if ($readAt -lt $trace.started -or $readAt -gt $trace.ended) { throw 'readAt is outside the observed tool session.' }
    $expected.readAt = $tree.readAt
    Assert-TreeJson $tree $expected 'objectHealthTree'

    $end = if ($Cut) { 'cut' } else { 'deepest' }
    $pathKeys = if ($Cut) { @($before.requiredPath | Select-Object -First 3) } else { @($before.requiredPath) }
    $pathNumbers = @(foreach ($key in $pathKeys) { [Array]::IndexOf($before.orderedKeys, $key) + 1 })
    if (!@($tree.paths | Where-Object { $_.end -ceq $end -and ($_.nodes -join ',') -ceq ($pathNumbers -join ',') }).Count) {
        throw 'The required fixture path does not have the expected termination.'
    }
    Save-TreeCheck $trace $Test @(
        'Actual JSON arguments and response paired by call ID.',
        'Structured tree matched stable before and after independent SDK records.',
        "The required fixture path ended $end at the recorded monitor."
    ) @{
        managementGroup = $before.managementGroup; identity = $before.identity
        nodes = $tree.nodes.Count; expectedLimit = $arguments.limit; fixtureAlertId = $before.fixtureAlert.id
    }
}

function Save-TreeCheck($Trace, [string] $Test, [string[]] $Assertions, [hashtable] $Notes) {
    $path = if ($ResultPath) { $ResultPath } else { Join-Path $PSScriptRoot "results/$Test.json" }
    $Notes.revision = git -C $repo rev-parse HEAD
    $Notes.callId = $Trace.callId
    $Notes.input = ($Trace.input | ConvertTo-Json -Compress | ConvertFrom-Json)
    $receipt = @{
        Summary = $Trace.summary; ProfilePath = Join-Path $repo ".claude/scom-$Profile.json"
        Test = $Test; ResultPath = $path; Assertions = $Assertions; Notes = $Notes
    }
    & "$repo/tests/Save-McpTestResult.ps1" @receipt
}
