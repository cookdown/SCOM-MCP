$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
$tool = 'scom_get_object_effective_monitoring'
. "$root/tests/ScomMcpLabProfile.ps1"
$config = Get-ScomMcpLabProfile $Profile
$profilePath = "$root/.claude/scom-$Profile.json"
if (!$FixturePath) { $FixturePath = "$root/tests/fixtures/local/expected-effective-monitoring.json" }
$fixture = Get-Content -LiteralPath $FixturePath -Raw | ConvertFrom-Json -AsHashtable -DateKind String
if (!$fixture.qualified -or !$fixture.profile -or !$fixture.group -or !$fixture.identity -or !$fixture.health.rows) {
    throw 'The independent effective monitoring fixture is incomplete.'
}
if (!$HostPath) { $HostPath = (New-ScomMcpLabProcessStartInfo $fixture.profile).FileName }
$hostSha256 = (Get-FileHash -LiteralPath $HostPath).Hash

function Assert-ExactObject($Actual, [string[]] $Keys, [string] $Label) {
    if ($Actual -isnot [System.Collections.IDictionary] -or $Actual.Count -ne $Keys.Count -or
        @($Keys | Where-Object { $Actual.Keys -cnotcontains $_ }).Count -ne 0) {
        throw "$Label has unexpected properties or an invalid JSON type."
    }
}

function Assert-SameValue($Actual, $Expected, [string] $Label) {
    if ($Expected -is [System.Collections.IDictionary]) {
        Assert-ExactObject $Actual @($Expected.Keys) $Label
        foreach ($key in $Expected.Keys) { Assert-SameValue $Actual[$key] $Expected[$key] "$Label.$key" }
    } elseif ($null -eq $Actual -or $null -eq $Expected -or $Actual.GetType() -ne $Expected.GetType() -or $Actual -cne $Expected) {
        throw "$Label differs from the independent fixture."
    }
}

function Assert-FixtureStable {
    $recorder = "$root/tests/fixtures/lab/scripts/Get-EffectiveMonitoringFixture.ps1"
    $current = & "$root/tools/scom/Invoke-ScomPowerShell.ps1" ([scriptblock]::Create(
        "& '$($recorder.Replace("'", "''"))' -Profile '$($fixture.profile.Replace("'", "''"))' -HealthId '$($fixture.health.object.id)' -ComputerId '$($fixture.computer.object.id)' -PackName '$($fixture.pack.name)'"
    )) | Out-String | ConvertFrom-Json -AsHashtable -DateKind String
    if ($LASTEXITCODE -ne 0 -or !$current.qualified) { throw 'The independent SDK recorder did not qualify the lab.' }
    foreach ($key in 'profile','group','identity','digests','pack') {
        Assert-SameValue $current[$key] $fixture[$key] "Fixture $key"
    }
    $current.observedEndUtc
}

function Assert-FrozenDeployment([switch] $After) {
    if (!$FrozenManifest) { return }
    $runtime = Split-Path -Parent $HostPath
    $manifest = @(Get-Content -LiteralPath $FrozenManifest -Raw | ConvertFrom-Json -AsHashtable)
    if (@(Get-ChildItem -LiteralPath $runtime -File -Recurse).Count -ne $manifest.Count) {
        throw 'Frozen deployment inventory differs.'
    }
    $configHash = $null
    foreach ($entry in $manifest) {
        $path = Join-Path $runtime $entry.path
        $actual = (Get-FileHash -LiteralPath $path).Hash
        if ($entry.path -ceq 'cookdown-scom-mcp.exe.config') { $configHash = $actual }
        if ($actual -ceq $entry.sha256) { continue }
        if (!$After -or $entry.path -cne 'cookdown-scom-mcp.exe.config') { throw "Frozen deployment bytes differ: $($entry.path)." }

        # The desktop SDK can add IRI parsing to this generated local config on first use.
        $reference = $FrozenManifest -replace '\.manifest\.json$',''
        $original = Join-Path $reference $entry.path
        if ((Get-FileHash -LiteralPath $original).Hash -cne $entry.sha256) { throw 'The immutable configuration changed.' }
        [xml]$source = Get-Content -LiteralPath $original -Raw
        [xml]$observed = Get-Content -LiteralPath $path -Raw
        $uri = $observed.DocumentElement.SelectSingleNode('uri')
        if (!$uri -or $uri.OuterXml -cne '<uri><iriParsing enabled="true" /></uri>') { throw 'Unexpected generated config change.' }
        [void]$observed.DocumentElement.RemoveChild($uri)
        if ($observed.DocumentElement.OuterXml -cne $source.DocumentElement.OuterXml) { throw 'Generated config changed beyond IRI parsing.' }
    }
    $configHash
}
function Invoke-EffectiveMonitoringCheck([System.Collections.IDictionary[]] $Arguments) {
    $before = Assert-FixtureStable
    $instructions = ($Arguments | ForEach-Object { $_ | ConvertTo-Json -Compress }) -join [Environment]::NewLine
    $prompt = @"
Call $tool exactly once for each argument object below. Send them in order as separate tool calls. Use only the specified keys and exact JSON types. Stop after the last tool result.
$instructions
"@
    $configBefore = Assert-FrozenDeployment
    $run = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool $tool -Prompt $prompt |
        Out-String | ConvertFrom-Json -DateKind String
    if ($run.harnessExitCode -ne 0 -or $run.mcpErrors -ne 0) { throw "Claude Code did not complete the checks. See ignored raw output." }
    $configAfter = Assert-FrozenDeployment -After
    $after = Assert-FixtureStable
    $events = Get-Content -LiteralPath (Join-Path $root $run.rawOutput) | ForEach-Object {
        ConvertFrom-Json -InputObject $_ -AsHashtable -Depth 70 -DateKind String
    }
    $calls = @($events | Where-Object type -eq 'assistant' |
        ForEach-Object { $_.message.content } | Where-Object type -eq 'tool_use')
    $replies = @($events | Where-Object type -eq 'user')
    if ($calls.Count -ne $Arguments.Count -or $run.toolCalls -ne $calls.Count) { throw 'Unexpected number of tool calls.' }
    $qualifiedName = "mcp__$($run.server.key)__$tool"
    $ids = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $matched = for ($index = 0; $index -lt $calls.Count; $index++) {
        $call = $calls[$index]
        if ($call.name -cne $qualifiedName -or $call.id -isnot [string] -or !$call.id -or !$ids.Add($call.id)) {
            throw 'Unexpected tool name, missing call ID or duplicate call ID.'
        }
        Assert-SameValue $call.input $Arguments[$index] 'Recorded request'
        $related = @($replies | Where-Object { $_.message.content.tool_use_id -ccontains $call.id })
        if ($related.Count -ne 1) { throw 'Missing or ambiguous result event for the tool call.' }
        $event = $related[0]
        $items = @($event.message.content | Where-Object type -CEQ 'tool_result')
        $item = @($items | Where-Object tool_use_id -CEQ $call.id)
        if ($item.Count -ne 1 -or $item[0].is_error -eq $true) { throw 'Expected one matched tool result without an MCP error.' }
        $payload = if ($items.Count -eq 1) { $event.tool_use_result.structuredContent }
        if ($null -eq $payload) {
            $content = $item[0].content
            $text = if ($content -is [string]) { $content } else { ($content | Where-Object type -ceq 'text').text -join '' }
            $payload = ConvertFrom-Json -InputObject $text -AsHashtable -DateKind String
        }
        @{ callId = $call.id; input = $call.input; result = $payload }
    }
    if ((Get-FileHash -LiteralPath $HostPath).Hash -cne $hostSha256) { throw 'The frozen MCP host changed.' }
    @{ run = $run; calls = @($matched); before = $before; after = $after; configBefore=$configBefore; configAfter=$configAfter }
}

function Assert-EffectiveMonitoring($Call, $Object, $Counts, [string[]] $RowIds, [string[]] $TimedOut = @()) {
    Assert-ExactObject $Call.result @('effectiveMonitoring') 'Success result'
    $result = $Call.result.effectiveMonitoring
    Assert-ExactObject $result @('object','counts','settingsEstablished','truncated','workflows') 'Effective monitoring'
    Assert-SameValue $result.object $Object.object 'Object'
    Assert-SameValue $result.counts $Counts 'Counts'
    Assert-SameValue $result.settingsEstablished ($TimedOut.Count -eq 0) 'Settings established'
    Assert-SameValue $result.truncated ($RowIds.Count -lt $Object.rows.Count) 'Truncation'
    if ($result.workflows -isnot [System.Collections.IList] -or $result.workflows.Count -ne $RowIds.Count) {
        throw 'Returned workflow count differs from the fixture.'
    }
    $byId = @{}
    foreach ($row in $Object.rows) { $byId[$row.id] = $row }
    for ($i = 0; $i -lt $RowIds.Count; $i++) {
        $expectedRow = $byId[$RowIds[$i]]
        $actualRow = $result.workflows[$i]
        if ($RowIds[$i] -cin $TimedOut) {
            $copy = [ordered]@{}; foreach ($key in $expectedRow.Keys) { $copy[$key] = $expectedRow[$key] }; $expectedRow = $copy
            foreach ($key in 'effectiveValue','override') { $expectedRow.Remove($key) }
            $expectedRow.effective = 'unknown'
            $expectedRow.unknownReason = 'timedOut'
            if ($actualRow.reason -isnot [string] -or [string]::IsNullOrWhiteSpace($actualRow.reason)) { throw 'A timed-out row has no reason text.' }
            $expectedRow.reason = $actualRow.reason
        }
        Assert-SameValue $actualRow $expectedRow "Workflow row $i"
    }
}

function Save-EffectiveMonitoringCheck($Trace, [string] $Test, [string[]] $Assertions, [hashtable] $Extra = @{}) {
    $Trace.run.results = @($Trace.calls | ForEach-Object {
        $value = $_.result.effectiveMonitoring
        @{
            callId = $_.callId
            input = $_.input
            result = if ($value) {
                @{ object = $value.object; counts = $value.counts; settingsEstablished = $value.settingsEstablished;
                    truncated = $value.truncated; timedOut = @($value.workflows | Where-Object unknownReason -CEQ 'timedOut' | ForEach-Object id) }
            } else { $_.result }
        }
    })
    $notes = @{
        managementGroup = $fixture.group; identity = $fixture.identity; recordedAtUtc = $fixture.observedEndUtc
        checkedBeforeUtc = $Trace.before; checkedAfterUtc = $Trace.after; hostSha256 = $hostSha256; configBefore = $Trace.configBefore; configAfter = $Trace.configAfter
        revision = (git -C $root rev-parse HEAD)
    } + $Extra
    $outputPath = if ($ResultPath) { $ResultPath } else { "$PSScriptRoot/results/$Test.json" }
    & "$root/tests/Save-McpTestResult.ps1" -Summary $Trace.run -ProfilePath $profilePath -Test $Test -ResultPath $outputPath -Assertions $Assertions -Notes $notes
}
