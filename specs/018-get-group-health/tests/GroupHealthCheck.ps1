$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
$tool = 'scom_get_group_health'
. "$root/tests/ScomMcpLabProfile.ps1"
$config = Get-ScomMcpLabProfile $Profile
$hostBuild = New-ScomMcpLabProcessStartInfo $Profile
Push-Location $root
try { $command = (Resolve-Path -LiteralPath $config.command).Path }
finally { Pop-Location }
if ($command -ine $hostBuild.FileName) { throw 'The MCP profile must run the Release build in this worktree.' }
$profilePath = "$root/.claude/scom-$Profile.json"
if (-not $FixturePath) { $FixturePath = "$root/tests/fixtures/local/expected-group-health.json" }
$fixture = Get-Content -LiteralPath $FixturePath -Raw | ConvertFrom-Json -AsHashtable -DateKind String
if ($fixture.profile -cne $Profile -or $fixture.group -isnot [string] -or -not $fixture.group -or
    $fixture.identity -isnot [string] -or -not $fixture.identity -or $fixture.recordedAtUtc -isnot [string]) {
    throw 'The independent fixture lacks the requested profile, SDK group, effective identity or capture time.'
}

function Assert-ExactObject($Actual, [string[]] $Keys, [string] $Label) {
    if ($Actual -isnot [System.Collections.IDictionary] -or $Actual.Count -ne $Keys.Count -or
        @($Keys | Where-Object { $Actual.Keys -cnotcontains $_ }).Count -ne 0) {
        throw "$Label has unexpected properties or an invalid JSON type."
    }
}

function Assert-FixtureStable {
    $raw = & powershell.exe -NoProfile -NonInteractive -File "$PSScriptRoot/Get-GroupHealthFixture.ps1" -Profile $Profile -PrimaryId $fixture.primary.id
    if ($LASTEXITCODE -ne 0) { throw 'The independent fixture recorder did not qualify the live lab.' }
    $current = $raw | Out-String | ConvertFrom-Json -AsHashtable -DateKind String
    foreach ($key in 'profile', 'group', 'identity', 'primary', 'parent', 'nonGroupId') {
        $expectedJson = ConvertTo-Json -InputObject $fixture[$key] -Compress -Depth 8
        $currentJson = ConvertTo-Json -InputObject $current[$key] -Compress -Depth 8
        if ($expectedJson -cne $currentJson) { throw "Independent fixture drift: $key has changed." }
    }
    $current.recordedAtUtc
}

function Invoke-GroupHealthCheck([System.Collections.IDictionary[]] $Arguments) {
    $before = Assert-FixtureStable
    $instructions = ($Arguments | ForEach-Object { $_ | ConvertTo-Json -Compress }) -join [Environment]::NewLine
    $prompt = @"
Call $tool exactly once for each argument object below. Send them in order, as separate tool calls. Send only the specified keys with their exact JSON types. Stop after the last response.
$instructions
"@
    $run = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool $tool -Prompt $prompt |
        Out-String | ConvertFrom-Json -DateKind String
    $after = Assert-FixtureStable
    if ($run.harnessExitCode -ne 0 -or $run.mcpErrors -ne 0) { throw "The Claude Code harness failed ($($run.failure)). See ignored raw output." }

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
        if ($call.name -cne $qualifiedName -or $call.id -isnot [string] -or -not $call.id -or -not $ids.Add($call.id)) {
            throw 'Unexpected tool name, missing call ID or duplicate call ID.'
        }
        $expected = $Arguments[$index]
        Assert-ExactObject $call.input @($expected.Keys) 'Recorded request'
        foreach ($key in $expected.Keys) {
            if ($call.input[$key] -isnot $expected[$key].GetType() -or $call.input[$key] -cne $expected[$key]) {
                throw "Recorded argument $key differs from its expected value or type."
            }
        }
        $related = @($replies | Where-Object { $_.message.content.tool_use_id -ccontains $call.id })
        if ($related.Count -ne 1) { throw 'Missing or ambiguous result event for the tool call.' }
        $event = $related[0]
        $items = @($event.message.content | Where-Object { $_.type -ceq 'tool_result' })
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
    @{ run = $run; calls = @($matched); before = $before; after = $after }
}

function Assert-GroupHealth($Call, $ExpectedGroup, [int] $Limit = 25, [switch] $CountsOnly) {
    Assert-ExactObject $Call.result @('groupHealth') 'Success result'
    $health = $Call.result.groupHealth
    $fields = @('group', 'counts')
    if (-not $CountsOnly) { $fields += @('members', 'truncated') }
    Assert-ExactObject $health $fields 'Group health'
    Assert-ExactObject $health.group @('id', 'displayName') 'Group identity'
    foreach ($key in $health.group.Keys) {
        if ($health.group[$key] -isnot [string] -or $health.group[$key] -cne $ExpectedGroup[$key]) { throw "Group identity differs at $key." }
    }

    $members = @($ExpectedGroup.members)
    $counts = @{
        total = $members.Count
        success = @($members | Where-Object state -CEQ 'Success').Count
        warning = @($members | Where-Object state -CEQ 'Warning').Count
        error = @($members | Where-Object state -CEQ 'Error').Count
        uninitialized = @($members | Where-Object state -CEQ 'Uninitialized').Count
        available = @($members | Where-Object isAvailable -EQ $true).Count
        notAvailable = @($members | Where-Object isAvailable -EQ $false).Count
        inMaintenance = @($members | Where-Object inMaintenance -EQ $true).Count
    }
    Assert-ExactObject $health.counts @($counts.Keys) 'Counts'
    foreach ($key in $counts.Keys) {
        if ($health.counts[$key] -isnot [long] -or $health.counts[$key] -ne $counts[$key]) { throw "Count $key differs from the independent fixture." }
    }
    if ($CountsOnly) { return }

    $list = [System.Collections.Generic.List[object]]::new()
    foreach ($member in $members) {
        if ($member.state -cnotin 'Success', 'Uninitialized') { $list.Add($member) }
    }
    $rank = @{ Error = 0; Warning = 1 }
    $list.Sort([Comparison[object]]{
        param($Left, $Right)
        $leftRank = $rank[$Left.state] ?? 2
        $rightRank = $rank[$Right.state] ?? 2
        $byState = $leftRank.CompareTo($rightRank)
        if ($byState -ne 0) { return $byState }
        $byName = [StringComparer]::OrdinalIgnoreCase.Compare($Left.displayName, $Right.displayName)
        if ($byName -ne 0) { return $byName }
        [StringComparer]::Ordinal.Compare($Left.id, $Right.id)
    })
    $returned = [Math]::Min($Limit, $list.Count)
    if ($health.members -isnot [System.Collections.IList] -or $health.members.Count -ne $returned -or
        $health.truncated -isnot [bool] -or $health.truncated -ne ($list.Count -gt $Limit)) {
        throw 'Member array size or truncation differs from the independently sorted fixture.'
    }
    for ($i = 0; $i -lt $returned; $i++) {
        $expected = $list[$i]
        $actual = $health.members[$i]
        Assert-ExactObject $actual @($expected.Keys) "Member row $i"
        foreach ($key in $expected.Keys) {
            if ($actual[$key] -isnot $expected[$key].GetType() -or $actual[$key] -cne $expected[$key]) {
                throw "Member row $i differs at $key."
            }
        }
    }
}

function Save-GroupHealthCheck($Trace, [string] $Test, [string[]] $Assertions) {
    $Trace.run.results = $Trace.calls
    $notes = @{
        managementGroup = $fixture.group
        identity = $fixture.identity
        recordedAtUtc = $fixture.recordedAtUtc
        checkedBeforeUtc = $Trace.before
        checkedAfterUtc = $Trace.after
        hostSha256 = (Get-FileHash -LiteralPath $command).Hash
        revision = (git -C $root rev-parse HEAD)
    }
    $outputPath = if ($ResultPath) { $ResultPath } else { "$PSScriptRoot/results/$Test.json" }
    & "$root/tests/Save-McpTestResult.ps1" -Summary $Trace.run -ProfilePath $profilePath -Test $Test -ResultPath $outputPath -Assertions $Assertions -Notes $notes
}
