$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
$tool = 'scom_get_overview'
$profilePath = Join-Path $root ".claude/scom-$Profile.json"

function Assert-OverviewKeys($Value, [string[]] $Keys, [string] $Label) {
    if ($Value -isnot [System.Collections.IDictionary] -or $Value.Count -ne $Keys.Count -or
        @($Keys | Where-Object { $Value.Keys -cnotcontains $_ }).Count -ne 0) {
        throw "$Label has an unexpected JSON shape."
    }
}

function Test-OverviewInteger($Value) {
    $Value -is [int] -or $Value -is [long]
}

function Read-OverviewRecord([string] $Path) {
    $recorder = Join-Path $root 'tests/fixtures/lab/scripts/Get-ScomOverviewFixture.ps1'
    $command = [scriptblock]::Create("& '$($recorder.Replace("'", "''"))' -Profile '$Profile' -ExpectedGroup '$($ExpectedGroup.Replace("'", "''"))'")
    $json = & "$root/tools/scom/Invoke-ScomPowerShell.ps1" $command | Out-String
    if ($LASTEXITCODE -ne 0) { throw 'Independent SDK alert recording failed.' }
    $record = ConvertFrom-Json -InputObject $json -AsHashtable -DateKind String
    if ($record.profile -cne $Profile -or $record.managementGroup -cne $ExpectedGroup -or
        [string]::IsNullOrWhiteSpace($record.identity) -or $record.alerts -isnot [System.Collections.IList]) {
        throw 'Independent SDK alert recording did not confirm the assigned lab.'
    }
    $destination = Join-Path $root "tests/fixtures/local/$Path"
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination) | Out-Null
    Set-Content -LiteralPath $destination -Value $json -Encoding utf8
    $record
}

function Get-OverviewUtc([string] $Value) {
    [datetime]::Parse($Value, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
}

function Get-OverviewEventUtc($Value) {
    if ($Value -isnot [string] -or $Value -cnotmatch '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$') {
        throw 'The Claude Code event does not have a millisecond UTC timestamp.'
    }
    Get-OverviewUtc $Value
}

function Find-OverviewCrossing($Record) {
    $reference = Get-OverviewUtc $Record.observedEndUtc
    $open = @($Record.alerts | Where-Object resolutionState -ne 255)
    $closed = @($Record.alerts | Where-Object resolutionState -eq 255)
    foreach ($row in $open) {
        $age = $reference - (Get-OverviewUtc $row.timeRaised)
        $shorter = [int][math]::Floor($age.TotalHours)
        $longer = $shorter + 1
        if ($shorter -lt 1 -or $longer -gt 168 -or ($age.TotalMinutes - $shorter * 60) -le 5 -or
            ($longer * 60 - $age.TotalMinutes) -le 5) { continue }
        $shortCutoff = $reference.AddHours(-$shorter)
        if ((Get-OverviewUtc $row.lastModified) -lt $shortCutoff -or
            !@($closed | Where-Object { (Get-OverviewUtc $_.timeRaised) -gt $shortCutoff }).Count) { continue }
        $oldEdge = $reference.AddHours(-$longer)
        $youngEdge = $shortCutoff.AddMinutes(5)
        $neighbors = @($open | Where-Object {
            $raised = Get-OverviewUtc $_.timeRaised
            $_.id -cne $row.id -and $raised -ge $oldEdge -and $raised -le $youngEdge
        })
        if ($neighbors.Count -eq 0) { return @{ id = $row.id; shorter = $shorter; longer = $longer } }
    }
    throw 'No current open alert satisfies the crossing fixture predicate.'
}

function Invoke-OverviewCalls([System.Collections.IDictionary[]] $Arguments) {
    $requests = ($Arguments | ForEach-Object { $_ | ConvertTo-Json -Compress }) -join [Environment]::NewLine
    $prompt = @"
Call $tool exactly once for each JSON argument object below, in order as separate tool calls. Send only the keys and exact JSON values shown. Stop after the final tool result.
$requests
"@
    $started = [datetime]::UtcNow
    $summary = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool $tool -Prompt $prompt |
        Out-String | ConvertFrom-Json -Depth 70 -DateKind String
    $ended = [datetime]::UtcNow
    if ($LASTEXITCODE -ne 0 -or $summary.harnessExitCode -ne 0 -or $summary.mcpErrors -ne 0 -or
        $summary.toolCalls -ne $Arguments.Count -or $summary.results.Count -ne $Arguments.Count) {
        throw 'Claude Code did not return the expected number of successful MCP results. See ignored raw output.'
    }
    $events = Get-Content -LiteralPath (Join-Path $root $summary.rawOutput) | ForEach-Object {
        ConvertFrom-Json -InputObject $_ -AsHashtable -Depth 70 -DateKind String
    }
    $calls = @($events | Where-Object type -CEQ 'assistant' | ForEach-Object {
        $event = $_
        foreach ($item in $event.message.content) {
            if ($item.type -ceq 'tool_use') { @{ item = $item; timestamp = $event.timestamp } }
        }
    })
    if ($calls.Count -ne $Arguments.Count) { throw 'Unanticipated tool call in the recorded session.' }
    $toolName = "mcp__$($summary.server.key)__$tool"
    $ids = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $summary.results = @(for ($i = 0; $i -lt $calls.Count; $i++) {
        $call = $calls[$i].item
        $expected = $Arguments[$i]
        if ($call.name -cne $toolName -or $call.id -isnot [string] -or !$call.id -or !$ids.Add($call.id)) {
            throw 'Recorded call has the wrong name or an invalid call ID.'
        }
        Assert-OverviewKeys $call.input @($expected.Keys) 'Recorded request'
        if ($expected.Contains('hours') -and (!(Test-OverviewInteger $call.input.hours) -or
            $call.input.hours -ne $expected.hours)) { throw 'Recorded hours differ from the requested JSON integer.' }

        $response = @($events | Where-Object type -CEQ 'user' | ForEach-Object {
            $event = $_
            $items = @($event.message.content | Where-Object type -CEQ 'tool_result')
            foreach ($item in $items) {
                if ($item.tool_use_id -cne $call.id) { continue }
                if ($item.is_error -eq $true) { throw 'The matched response was an MCP error.' }
                $payload = if ($items.Count -eq 1 -and $null -ne $event.tool_use_result.structuredContent) {
                    $event.tool_use_result.structuredContent
                } else {
                    $content = $item.content
                    $json = if ($content -is [string]) { $content } else { ($content | Where-Object type -CEQ 'text').text -join '' }
                    ConvertFrom-Json -InputObject $json -AsHashtable -DateKind String
                }
                @{ payload = $payload; timestamp = $event.timestamp }
            }
        })
        if ($response.Count -ne 1) { throw 'Missing or duplicate result for the recorded call ID.' }
        $requestUtc = Get-OverviewEventUtc $calls[$i].timestamp
        $resultUtc = Get-OverviewEventUtc $response[0].timestamp
        if ($requestUtc -lt $started.AddMilliseconds(-1) -or $resultUtc -gt $ended.AddMilliseconds(1) -or
            $resultUtc -lt $requestUtc) { throw 'The matched event times are out of order or outside the harness run.' }
        @{ callId = $call.id; input = $call.input; result = $response[0].payload
            requestUtc = $calls[$i].timestamp; resultUtc = $response[0].timestamp }
    })
    @{ summary = $summary; started = $started; ended = $ended }
}

function Get-OverviewFacts($Record, [datetime] $Since) {
    $open = @($Record.alerts | Where-Object resolutionState -ne 255)
    $raised = @($open | Where-Object { (Get-OverviewUtc $_.timeRaised) -ge $Since })
    $errors = @($open | Where-Object severity -eq 2)
    @{
        open = @($open | ForEach-Object id | Sort-Object)
        openRaisedSince = @($raised | ForEach-Object id | Sort-Object)
        openError = @($errors | ForEach-Object id | Sort-Object)
    }
}

function Assert-OverviewSuccess($Call, $Trace, [int] $Hours, $Before, $After) {
    if ($Before.managementGroup -cne $After.managementGroup -or $Before.identity -ine $After.identity) {
        throw 'Independent records do not identify the same effective connection.'
    }
    Assert-OverviewKeys $Call.result @('scomOverview') 'Success result'
    $value = $Call.result.scomOverview
    Assert-OverviewKeys $value @('managementGroup','hours','since','counts') 'Overview'
    if ($value.managementGroup -isnot [string] -or $value.managementGroup -cne $Before.managementGroup -or
        !(Test-OverviewInteger $value.hours) -or $value.hours -ne $Hours) { throw 'Incorrect management group or applied hours.' }
    $requestUtc = Get-OverviewEventUtc $Call.requestUtc
    $resultUtc = Get-OverviewEventUtc $Call.resultUtc
    # Allow one millisecond for event timestamp precision and less than four for SQL upward rounding.
    $since = [datetime]::MinValue
    if ($value.since -isnot [string] -or $value.since -cnotmatch '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,7})?Z$' -or
        ![datetime]::TryParse($value.since, [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::RoundtripKind, [ref] $since) -or $since.Kind -ne [DateTimeKind]::Utc -or
        [Data.SqlTypes.SqlDateTime]::new($since).Value.Ticks -ne $since.Ticks -or
        $since -lt $Trace.started.AddHours(-$Hours) -or $since -ge $Trace.ended.AddHours(-$Hours).AddMilliseconds(4) -or
        $since -lt $requestUtc.AddHours(-$Hours).AddMilliseconds(-1) -or
        $since -ge $resultUtc.AddHours(-$Hours).AddMilliseconds(5)) {
        throw 'The echoed cutoff is outside its UTC request bounds or off the SQL datetime grid.'
    }
    $prior = Get-OverviewFacts $Before $since
    $following = Get-OverviewFacts $After $since
    foreach ($part in 'open','openRaisedSince','openError') {
        if (($prior[$part] -join ',') -cne ($following[$part] -join ',')) {
            throw "OVERVIEW_RECORD_DRIFT: the independent $part rows changed."
        }
    }
    Assert-OverviewKeys $value.counts @('open','openRaisedSince','openError') 'Counts'
    foreach ($part in 'open','openRaisedSince','openError') {
        if (!(Test-OverviewInteger $value.counts[$part]) -or $value.counts[$part] -ne $prior[$part].Count) {
            throw "Overview count $part does not match the stable independent record."
        }
    }
    @{ since = $since; facts = $prior; counts = $value.counts }
}

function Save-OverviewCheck($Trace, [string] $Test, [string[]] $Assertions, [hashtable] $Notes) {
    $path = if ($ResultPath) { $ResultPath } else { Join-Path $PSScriptRoot "results/$Test.json" }
    $Notes['revision'] = git -C $root rev-parse HEAD
    & "$root/tests/Save-McpTestResult.ps1" -Summary $Trace.summary -ProfilePath $profilePath -Test $Test -ResultPath $path -Assertions $Assertions -Notes $Notes
}
