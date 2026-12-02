#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $HostExecutable,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-fA-F]{64}$')][string] $ExpectedSha256,
    [string] $LabSettingsPath = $env:SCOM_LAB_SETTINGS,
    [string] $SdkPath = $env:SCOM_SDK_PATH,
    [string] $OutputPath
)

$ErrorActionPreference = 'Stop'
$exe = (Resolve-Path -LiteralPath $HostExecutable).Path
$sha = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
if ($sha -ine $ExpectedSha256) { throw 'The executable does not match the supplied candidate hash.' }
$setup = Get-Content -LiteralPath $LabSettingsPath -Raw | ConvertFrom-Json -AsHashtable
if (-not $setup.managementServer -or -not $SdkPath) { throw 'Provide the lab management server and SDK directory.' }
if ($setup.runAsUser -and -not $env:SCOM_MG_PASSWORD) { throw 'The configured lab account requires SCOM_MG_PASSWORD.' }
$checks = [Collections.Generic.List[object]]::new()
$requestId = 0
$protocol = @{
    'io.modelcontextprotocol/protocolVersion' = '2026-07-28'
    'io.modelcontextprotocol/clientInfo' = @{ name = 'cookdown-scomlab-operator-read-test'; version = '1.0.0' }
    'io.modelcontextprotocol/clientCapabilities' = @{}
}

function New-Launcher([string] $FileName) {
    $start = [Diagnostics.ProcessStartInfo]::new($FileName)
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    foreach ($key in 'SCOM_Scom__ManagementServer','SCOM_USERNAME','SCOM_PASSWORD','SCOM_CREDENTIAL_TARGET') {
        [void] $start.Environment.Remove($key)
    }
    $start.Environment['SCOM_SERVER'] = $setup.managementServer
    $start.Environment['SCOM_SDK_PATH'] = $SdkPath
    if ($setup.runAsUser) {
        $start.Environment['SCOM_USERNAME'] = $setup.runAsUser
        $start.Environment['SCOM_PASSWORD'] = $env:SCOM_MG_PASSWORD
    }
    [void] $start.Environment.Remove('SCOM_MG_PASSWORD')
    return $start
}

function Assert-That([bool] $Condition, [string] $Message) {
    if (-not $Condition) { throw $Message }
}

function Record-Check([string] $Name, [scriptblock] $Assertion) {
    try {
        $status = & $Assertion
        $checks.Add(@{ check = $Name; status = $(if ($status -eq 'gap') { 'fixture gap' } else { 'passed' }) })
    } catch {
        # Error messages from native tools stay in memory. Keep only our own static failure text.
        $reason = if ($_.Exception.Message -match '^(Check|MCP) [a-zA-Z0-9 _.:-]+[.]$') { $_.Exception.Message } else { 'Check failed an unexpected assertion.' }
        $checks.Add(@{ check = $Name; status = 'failed'; reason = $reason })
    }
}

function Invoke-LabTool([string] $Name, [hashtable] $Arguments = @{}, [string] $ErrorCode) {
    $id = ++$script:requestId
    $call = @{ jsonrpc = '2.0'; id = $id; method = 'tools/call'; params = @{ name = $Name; arguments = $Arguments; _meta = $protocol } }
    $deadline = [Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds(45))
    try {
        $line = $call | ConvertTo-Json -Compress -Depth 16
        [void] $process.StandardInput.WriteLineAsync($line).WaitAsync($deadline.Token).GetAwaiter().GetResult()
        do {
            $line = $process.StandardOutput.ReadLineAsync().WaitAsync($deadline.Token).GetAwaiter().GetResult()
            Assert-That ($null -ne $line) 'MCP host closed stdout before replying.'
            $response = $line | ConvertFrom-Json -AsHashtable
        } until ($response.id -eq $id)
    } finally {
        $deadline.Dispose()
    }
    Assert-That (-not $response.error -and $response.result.structuredContent) "MCP $Name returned no structured content."
    $payload = $response.result.structuredContent
    if ($ErrorCode) {
        Assert-That ($response.result.isError -and $payload.code -ceq $ErrorCode) "MCP $Name returned the wrong error code."
    } else {
        Assert-That (-not $response.result.isError -and -not $payload.error) "MCP $Name returned an operational error."
    }
    return $payload
}

$nativeStart = New-Launcher (Get-Command powershell.exe).Source
# Let Windows PowerShell find its modules instead of inheriting PowerShell 7's module path.
[void] $nativeStart.Environment.Remove('PSModulePath')
foreach ($arg in '-NoProfile', '-NonInteractive', '-File', (Join-Path $PSScriptRoot 'fixtures/lab/scripts/Get-ReconciledOperatorReadFixtures.ps1')) {
    [void] $nativeStart.ArgumentList.Add($arg)
}
$native = [Diagnostics.Process]::Start($nativeStart)
try {
    $native.StandardInput.Close()
    $nativeOutput = $native.StandardOutput.ReadToEndAsync()
    $nativeDiagnostics = $native.StandardError.ReadToEndAsync()
    if (-not $native.WaitForExit(90000)) {
        $native.Kill($true)
        throw 'The native SDK fixture probe timed out.'
    }
    if ($native.ExitCode -ne 0) {
        $diagnostic = $nativeDiagnostics.GetAwaiter().GetResult() -split '\r?\n' | Where-Object { $_ -match '^((native|SDK) [a-zA-Z ]+ failed \([a-zA-Z]+, line [0-9]+\)\.)$' } | Select-Object -Last 1
        throw "The native SDK fixture probe failed. $diagnostic"
    }
    $fixture = $nativeOutput.GetAwaiter().GetResult() | ConvertFrom-Json -AsHashtable
} finally {
    $native.Dispose()
}

$candidate = New-Launcher $exe
[void] $candidate.ArgumentList.Add('--disable-data-warehouse')
$process = [Diagnostics.Process]::Start($candidate)
$stderrRead = $process.StandardError.ReadToEndAsync()
try {
    Record-Check 'candidate and native management group' {
        $actual = Invoke-LabTool 'scom_test_connection'
        Assert-That ($fixture.managementGroup -and $actual.isConnected -and $actual.managementGroup -ceq $fixture.managementGroup) 'Check candidate management group differs from native fixture group.'
    }

    Record-Check 'unbounded active and absolute recent alert results' {
        $active = Invoke-LabTool 'scom_find_alerts' @{ limit = 200 }
        $recent = Invoke-LabTool 'scom_list_recent_alerts' @{ since = ([datetimeoffset]$fixture.since).ToString('o'); limit = 200 }
        Assert-That ($active.predicate -ceq 'nonClosed' -and $active.total -eq $fixture.active.Count) 'Check active capture total differs from native visible alerts.'
        Assert-That (($active.alerts.id -join ',') -ceq (($fixture.active | Select-Object -First 200).id -join ',')) 'Check active IDs differ from native raised-time order.'
        Assert-That (($recent.alerts.id -join ',') -ceq (($fixture.recent | Select-Object -First 200).id -join ',')) 'Check recent IDs differ from native raised-time order.'
    }

    Record-Check 'old recently edited alert excluded from recent' {
        $old = $fixture.active | Where-Object { [datetimeoffset]$_.raised -lt [datetimeoffset]$fixture.since -and [datetimeoffset]$_.modified -ge [datetimeoffset]$fixture.since } | Select-Object -First 1
        if (-not $old) { return 'gap' }
        $recent = Invoke-LabTool 'scom_list_recent_alerts' @{ since = ([datetimeoffset]$fixture.since).ToString('o'); limit = 200 }
        $active = Invoke-LabTool 'scom_find_alerts' @{ limit = 200 }
        Assert-That ($old.id -cnotin $recent.alerts.id -and ($old.id -cin $active.alerts.id -or -not $active.complete)) 'Check raised-time search included an old alert or active search missed it.'
    }

    Record-Check 'recent Closed selected by raised window and state' {
        $closed = $fixture.recent | Where-Object state -EQ 255 | Select-Object -First 1
        $query = Invoke-LabTool 'scom_find_alerts' @{ resolutionState = 255; raisedWithinHours = 24; limit = 200 }
        Assert-That ($query.predicate -ceq 'exact' -and $query.resolutionState -eq 255 -and -not ($query.alerts | Where-Object { $_.resolutionState.code -ne 255 })) 'Check exact Closed discovery applied an incorrect state filter.'
        if (-not $closed) { return 'gap' }
        Assert-That ($closed.id -cin $query.alerts.id) 'Check recent Closed alert is absent from the exact-state raised window.'
    }

    Record-Check 'combined alert filters and saved cursor scope' {
        $groups = @($fixture.sampledAlerts | Where-Object { [datetimeoffset]$_.raised -ge [datetimeoffset]$fixture.since -and $_.source -and $_.name } |
            Group-Object source, name | Sort-Object @{ Expression = { @($_.Group.state | Sort-Object -Unique).Count }; Descending = $true }, @{ Expression = 'Count'; Descending = $true }, Name)
        if (-not $groups -or $groups[0].Count -lt 2) {
            $groups = @($fixture.sampledAlerts | Where-Object { $_.source -and $_.name -and [datetimeoffset]$_.raised -gt [datetimeoffset]::UtcNow.AddHours(-167) } |
                Group-Object source, name | Sort-Object @{ Expression = 'Count'; Descending = $true }, Name)
        }
        if (-not $groups) { return 'gap' }
        $chosen = $groups[0].Group[0]
        $codes = @($groups[0].Group.state | Sort-Object -Unique)
        if ($codes.Count -eq 1) { $codes += $fixture.configuredStates | Where-Object { $_ -ne $codes[0] } | Select-Object -First 1 }
        $hours = 168
        $args = @{ resolutionStates = $codes; severities = @($groups[0].Group.severity | Sort-Object -Unique); raisedWithinHours = $hours
            nameContains = $chosen.name; entityDisplayName = $chosen.source; limit = 1 }
        $page = Invoke-LabTool 'scom_find_alerts' $args
        $end = [datetimeoffset]$page.captureStartedAtUtc
        $begin = $end.AddHours(-$hours)
        $expected = @($fixture.sampledAlerts | Where-Object { $_.source -ieq $args.entityDisplayName -and $_.name.Contains($args.nameContains, [StringComparison]::OrdinalIgnoreCase) -and
            $_.state -in $args.resolutionStates -and $_.severity -in $args.severities -and [datetimeoffset]$_.raised -ge $begin -and [datetimeoffset]$_.raised -lt $end } |
            Sort-Object @{ Expression = { [datetimeoffset]$_.raised }; Descending = $true }, @{ Expression = { [guid]$_.id } })
        if ($page.total -ne $expected.Count) {
            foreach ($key in 'nameContains', 'entityDisplayName', 'raisedWithinHours', 'severities', 'resolutionStates') {
                $trial = $args.Clone()
                $trial.Remove($key)
                $trialPage = Invoke-LabTool 'scom_find_alerts' $trial
                Write-Host "Omitting $key yields $($trialPage.total) rows."
            }
            throw "Check combined filter capture returned $($page.total) rows with $($expected.Count) native matches."
        }
        Assert-That ($page.predicate -ceq 'selected' -and $page.alerts[0].id -ceq $expected[0].id) 'Check combined filter capture differs from native matching alerts.'
        if ($expected.Count -lt 2) { return 'gap' }
        $args.cursor = $page.nextCursor
        $next = Invoke-LabTool 'scom_find_alerts' $args
        Assert-That ($next.alerts[0].id -ceq $expected[1].id -and $next.captureStartedAtUtc -eq $page.captureStartedAtUtc) 'Check paging changed the original alert capture.'
        $args.raisedWithinHours = $hours - 1
        [void] (Invoke-LabTool 'scom_find_alerts' $args -ErrorCode 'cursor_scope_mismatch')
    }

    Record-Check 'alert details and requested SDK parts' {
        if (-not $fixture.details.Count) { return 'gap' }
        foreach ($expected in $fixture.details) {
            $bare = (Invoke-LabTool 'scom_get_alert' @{ id = $expected.id; includeContext = $false }).alert
            Assert-That ($bare.id -ceq $expected.id -and $bare.source.id -ceq $expected.sourceId -and
                $bare.raisedBy.id -ceq $expected.workflowId -and $bare.raisedBy.kind -ceq $expected.kind -and $bare.raisedBy.managementPack.name -ceq $expected.pack) 'Check alert detail source or workflow differs from native SDK.'
            Assert-That (-not ($bare.Contains('context') -or $bare.Contains('knowledge') -or $bare.Contains('history') -or $bare.Contains('customFields'))) 'Check unrequested alert sections appeared.'
            $enriched = (Invoke-LabTool 'scom_get_alert' @{ id = $expected.id; includeContext = $true; includeHistory = $true; includeKnowledge = $true; includeCustomFields = $true }).alert
            Assert-That ($enriched.context -and ([string]$expected.context).StartsWith([string]$enriched.context.data, [StringComparison]::Ordinal)) 'Check alert context differs from native captured trigger.'
            Assert-That ($enriched.customFields.Count -eq $expected.customFields.Count) 'Check populated custom field count differs from native SDK.'
            foreach ($key in $expected.customFields.Keys) {
                Assert-That ($enriched.customFields[$key] -ceq $expected.customFields[$key]) 'Check an alert custom field differs from native SDK.'
            }
            Assert-That ($enriched.history.Count -eq $expected.history.Count) 'Check audit row count differs from native SDK.'
            for ($index = 0; $index -lt $expected.history.Count; $index++) {
                $row = $enriched.history[$index]; $audit = $expected.history[$index]
                Assert-That ([datetimeoffset]$row.timeModified -eq [datetimeoffset]$audit.time -and [string]$row.modifiedBy -ceq [string]$audit.modifiedBy -and
                    $row.resolutionState.code -eq $audit.code -and [string]$row.comments -ceq [string]$audit.comments) 'Check an alert audit row differs from native SDK.'
            }
            if ($expected.knowledgeLanguage) {
                Assert-That ($enriched.knowledge.markdown -and $enriched.knowledge.languageCode -ceq $expected.knowledgeLanguage) 'Check rendered knowledge is absent or differs in language from native SDK.'
            }
        }
    }

    foreach ($coverage in @(
        @{ name = 'monitor and rule alert coverage'; present = @($fixture.details.kind | Sort-Object -Unique).Count -eq 2 }
        @{ name = 'alert populated custom field coverage'; present = [bool]($fixture.details | Where-Object { $_.customFields.Count }) }
        @{ name = 'alert rendered knowledge coverage'; present = [bool]($fixture.details | Where-Object knowledgeLanguage) }
    )) { Record-Check $coverage.name { if (-not $coverage.present) { return 'gap' } } }

    Record-Check 'estate ambiguity and detail by object ID' {
        if (-not $fixture.estate -or $fixture.estate.duplicates.Count -lt 2) { return 'gap' }
        $search = Invoke-LabTool 'scom_find_objects' @{ nameContains = $fixture.estate.computer.displayName; limit = 500 }
        $cut = Invoke-LabTool 'scom_find_objects' @{ nameContains = $fixture.estate.computer.displayName; limit = 1 }
        Assert-That ($cut.truncated -and $cut.count -eq 1) 'Check estate query failed to report truncation.'
        foreach ($expected in ($fixture.estate.duplicates | Select-Object -First 2)) {
            Assert-That ($expected.id -cin $search.objects.id) 'Check estate search omitted an independently known duplicate name.'
            $detail = (Invoke-LabTool 'scom_get_object' @{ objectId = $expected.id }).object
            Assert-That ($detail.id -ceq $expected.id) 'Check estate search ID did not open the expected object.'
        }
    }

    Record-Check 'estate class, derived, health and maintenance filtering' {
        if (-not $fixture.estate) { return 'gap' }
        $estate = $fixture.estate; $object = $estate.computer
        $health = @('Uninitialized', 'Success', 'Warning', 'Error').IndexOf($object.health)
        $args = @{ nameContains = $object.displayName; className = $estate.className; includeDerived = $true; healthStates = @($health); inMaintenanceMode = $object.maintenance }
        $derived = Invoke-LabTool 'scom_find_objects' $args
        Assert-That ($object.id -cin $derived.objects.id -and $estate.className -cin $derived.matchedClasses.name) 'Check estate query excluded a visible class member.'
        $args.includeDerived = $false
        $exact = Invoke-LabTool 'scom_find_objects' $args
        Assert-That (($object.id -cin $exact.objects.id) -eq $estate.classIsMostDerived) 'Check estate derived toggle differs from native most-derived class.'
        if ($estate.classIsMostDerived) { return 'gap' }
    }

    Record-Check 'local health and depth versus pruning' {
        if (-not $fixture.local) { return 'gap' }
        $local = $fixture.local
        $full = Invoke-LabTool 'scom_get_health' @{ entity = $local.id; includeHealthy = $true; maxDepth = 50; limit = 500 }
        Assert-That ($full.stateAvailable -and $full.nodes[0].monitorId -ceq $local.root) 'Check local hierarchy root differs from native SDK.'
        if ($local.unhealthy) {
            Assert-That ([bool]($full.nodes | Where-Object { $_.monitorId -ceq $local.unhealthy.id -and $_.healthState -ceq $local.unhealthy.health -and $_.depth -eq $local.unhealthy.depth })) 'Check local unhealthy monitor state differs from native SDK.'
        }
        if ($local.hasHealthy) {
            $pruned = Invoke-LabTool 'scom_get_health' @{ entity = $local.id; maxDepth = 50; limit = 500 }
            Assert-That ($pruned.prunedBranches -gt 0 -and -not ($pruned.nodes | Where-Object healthState -CEQ 'Success') -and [bool]($full.nodes | Where-Object healthState -CEQ 'Success')) 'Check healthy pruning differs from the requested local hierarchy.'
        }
        $depthCut = Invoke-LabTool 'scom_get_health' @{ entity = $local.id; includeHealthy = $true; maxDepth = 0 }
        $nodeCut = Invoke-LabTool 'scom_get_health' @{ entity = $local.id; includeHealthy = $true; limit = 1 }
        Assert-That ($depthCut.count -eq 1 -and $depthCut.depthLimitReached -and -not $depthCut.nodeLimitReached -and
            $nodeCut.count -eq 1 -and $nodeCut.nodeLimitReached) 'Check health hierarchy cutoffs did not report which budget was reached.'
    }

    Record-Check 'per-monitor transition order and event limit' {
        if (-not $fixture.transition) { return 'gap' }
        $expected = $fixture.transition
        $full = Invoke-LabTool 'scom_get_state_changes' @{ entity = $expected.objectId; monitorId = $expected.monitorId; withinHours = 168; limit = 500 }
        Assert-That ($full.monitorsExamined.Count -eq 1 -and $full.monitorsExamined[0].id -ceq $expected.monitorId) 'Check transition tool examined the wrong monitor.'
        $expectedEvents = @($expected.events | Where-Object { [datetimeoffset]$_.time -ge [datetimeoffset]$full.from } | Select-Object -First 500)
        Assert-That ($full.stateChanges.Count -eq $expectedEvents.Count) 'Check state transition count differs from native SDK.'
        for ($index = 0; $index -lt $expectedEvents.Count; $index++) {
            $actual = $full.stateChanges[$index]; $event = $expectedEvents[$index]
            Assert-That ($actual.id -ceq $event.id -and [datetimeoffset]$actual.timeGenerated -eq [datetimeoffset]$event.time -and
                $actual.oldHealthState -ceq $event.old -and $actual.newHealthState -ceq $event.new) 'Check a state transition differs from the SDK record or order.'
        }
        if ($expectedEvents.Count -lt 2) { return 'gap' }
        $cut = Invoke-LabTool 'scom_get_state_changes' @{ entity = $expected.objectId; monitorId = $expected.monitorId; withinHours = 168; limit = 1 }
        Assert-That ($cut.eventLimitReached -and -not $cut.monitorLimitReached -and $cut.stateChanges[0].id -ceq $expectedEvents[0].id) 'Check event limit omitted the latest transition or reported the wrong coverage.'
    }

    Record-Check 'maintenance ending window and details' {
        $before = [datetimeoffset]::UtcNow
        $ending = Invoke-LabTool 'scom_list_maintenance' @{ endingWithinHours = 1; limit = 200 }
        $after = [datetimeoffset]::UtcNow
        $expected = @($fixture.maintenance | Where-Object { [datetimeoffset]$_.end -ge $after -and [datetimeoffset]$_.end -le $before.AddHours(1) } |
            Sort-Object @{ Expression = { [datetimeoffset]$_.end } }, @{ Expression = 'name' }, @{ Expression = { [guid]$_.id } })
        Assert-That ($ending.total -eq $expected.Count) 'Check ending-soon maintenance count differs from native SDK.'
        if (-not $expected.Count) { return 'gap' }
        foreach ($record in ($expected | Select-Object -First 200)) {
            $actual = $ending.objects | Where-Object id -CEQ $record.id
            Assert-That ($actual.windowFound -and $actual.window.monitoringObjectId -ceq $record.windowObject -and $actual.window.reason -ceq $record.reason -and
                $actual.window.user -ceq $record.user -and [datetimeoffset]$actual.window.scheduledEndTime -eq [datetimeoffset]$record.end) 'Check current maintenance window differs from native SDK.'
        }
        $named = Invoke-LabTool 'scom_list_maintenance' @{ nameContains = $expected[0].name; endingWithinHours = 1; limit = 200 }
        Assert-That ($expected[0].id -cin $named.objects.id) 'Check name filter excluded the expected ending-soon maintenance window.'
    }
} finally {
    $process.StandardInput.Close()
    if (-not $process.WaitForExit(2000)) { $process.Kill($true); $process.WaitForExit() }
    $process.Dispose()
}

$summary = @{ testedAtUtc = [datetime]::UtcNow.ToString('o'); candidateSha256 = $sha; checks = $checks.ToArray() }
$json = $summary | ConvertTo-Json -Depth 5
if ($OutputPath) { Set-Content -LiteralPath $OutputPath -Value $json -Encoding utf8 }
$json
if ($checks.status -contains 'failed') { exit 1 }
