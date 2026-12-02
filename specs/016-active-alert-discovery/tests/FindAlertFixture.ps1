# Shared fixture validation and trace matching for the two retained checks.
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
. "$root/tests/ScomMcpLabProfile.ps1"
$tool = 'scom_find_alerts'
$profilePath = "$root/.claude/scom-$Profile.json"
$config = Get-ScomMcpLabProfile $Profile
$build = New-ScomMcpLabProcessStartInfo $Profile
Push-Location -LiteralPath $root
try { $command = (Resolve-Path -LiteralPath $config.command).Path }
finally { Pop-Location }
if ($command -ine $build.FileName) { throw 'The profile must launch the Release host in this worktree.' }

$fixture = Get-Content -Raw -LiteralPath $FixturePath | ConvertFrom-Json -AsHashtable -DateKind String
if ($fixture.profile -cne $Profile -or $fixture.managementServer -cne $config.env['SCOM_Scom__ManagementServer'] -or
    -not $fixture.managementGroup -or -not $fixture.identity -or -not $fixture.observedEndUtc -or
    $fixture.limit -isnot [long] -or $fixture.limit -ne 1) {
    throw 'The independent fixture is incomplete or belongs to a different profile.'
}
$active = @($fixture.reads | Where-Object predicate -EQ 'ResolutionState <> 255')
$closed = @($fixture.reads | Where-Object predicate -EQ 'ResolutionState = 255')
if ($active.Count -ne 1 -or $closed.Count -ne 1 -or -not $active[0].matches -or -not $closed[0].matches -or
    $closed[0].closedNewerThanDns -le 200 -or $active[0].activeRows.Count -lt 3 -or
    $fixture.oldAlertId -notin $active[0].activeRows.id -or
    -not @($active[0].activeRows | Where-Object { $_.resolutionState -gt 0 -and $_.resolutionState -lt 255 }).Count) {
    throw 'The independent fixture does not satisfy the story criteria.'
}
$expectedActive = @($active[0].activeRows |
    Sort-Object @{ Expression = { [datetimeoffset]$_.timeRaised }; Descending = $true }, @{ Expression = { [guid]$_.id } })
$expectedClosed = $closed[0].closedIds
$notes = @{
    evidence = @{
        managementGroup = $fixture.managementGroup
        managementServer = $fixture.managementServer
        identity = $fixture.identity
        observedStartUtc = $fixture.observedStartUtc
        observedEndUtc = $fixture.observedEndUtc
        activeRows = $expectedActive
        closedTotal = $expectedClosed.Count
        closedNewerThanOldAlert = $closed[0].closedNewerThanDns
    }
    buildVersion = (Get-Item -LiteralPath $command).VersionInfo.ProductVersion
    hostSha256 = (Get-FileHash -LiteralPath $command).Hash
}

function Invoke-FindAlertsCheck([string]$Prompt) {
    $run = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool $tool -Prompt $Prompt |
        Out-String | ConvertFrom-Json -DateKind String
    if ($run.harnessExitCode -ne 0) { throw "Claude Code harness failed ($($run.failure)). See ignored raw output." }
    $events = Get-Content -LiteralPath (Join-Path $root $run.rawOutput) | ForEach-Object {
        ConvertFrom-Json -InputObject $_ -AsHashtable -Depth 70 -DateKind String
    }
    $calls = @($events | Where-Object type -eq 'assistant' | ForEach-Object { $_.message.content } | Where-Object type -eq 'tool_use')
    $name = "mcp__$($run.server.key)__$tool"
    if (@($calls | Where-Object name -CNE $name).Count -gt 0) { throw 'Claude invoked another tool.' }
    $replies = @($events | Where-Object type -eq 'user')
    $matched = foreach ($call in $calls) {
        $eventsForCall = @($replies | Where-Object { $_.message.content.tool_use_id -ccontains $call.id })
        if ($eventsForCall.Count -ne 1) { throw 'The tool result is missing or ambiguous.' }
        $event = $eventsForCall[0]
        $item = $event.message.content | Where-Object tool_use_id -CEQ $call.id
        $result = $event.tool_use_result.structuredContent
        if ($null -eq $result) {
            $text = if ($item.content -is [string]) { $item.content } else { $item.content.text -join '' }
            $result = $text | ConvertFrom-Json -AsHashtable -DateKind String
        }
        @{ input = $call.input; isError = $item.is_error -eq $true; result = $result }
    }
    @{ run = $run; matched = @($matched) }
}

function Assert-FindAlertPage($Call, [int]$Total, [string]$Predicate, $StateCode) {
    $result = $Call.result
    if ($Call.isError -or $result.managementGroup -cne $fixture.managementGroup -or
        $result.predicate -cne $Predicate -or $result.resolutionState -ne $StateCode -or $result.saved -ne $true -or
        $result.limit -ne $fixture.limit -or $result.returned -ne 1 -or @($result.alerts).Count -ne 1 -or $result.total -ne $Total) {
        throw 'The page failed the fixture, applied predicate or count checks.'
    }
    $start = [datetimeoffset]$result.captureStartedAtUtc
    $finish = [datetimeoffset]$result.captureCompletedAtUtc
    $expiry = [datetimeoffset]$result.expiresAtUtc
    if ($finish -lt $start -or $expiry -le $finish -or $expiry - $start -ne [timespan]::FromMinutes(5)) {
        throw 'The capture or expiry timestamps do not satisfy the contract.'
    }
}

function Save-FindAlertsCheck($Run, [string]$Test, [string[]]$Assertions) {
    foreach ($page in $Run.results) {
        if ($page.nextCursor) { $page.nextCursor = '<redacted>' }
    }
    $save = @{
        Summary = $Run
        ProfilePath = $profilePath
        ResultPath = "$PSScriptRoot/results/$Test.json"
        Test = $Test
        Assertions = $Assertions
        Notes = $notes
    }
    & "$root/tests/Save-McpTestResult.ps1" @save
}

function Assert-FindAlertInput($InputObject, $Cursor, $StateCode) {
    $keys = @('limit')
    if ($null -ne $Cursor) { $keys += 'cursor' }
    if ($null -ne $StateCode) { $keys += 'resolutionState' }
    if ((($InputObject.Keys | Sort-Object) -join ',') -cne (($keys | Sort-Object) -join ',') -or
        $InputObject.limit -isnot [long] -or $InputObject.limit -ne $fixture.limit -or
        $InputObject.cursor -cne $Cursor -or $InputObject.resolutionState -ne $StateCode -or
        ($null -ne $StateCode -and $InputObject.resolutionState -isnot [long])) {
        throw 'The recorded request did not use the expected arguments.'
    }
}
