#Requires -Version 7.4
<#
.SYNOPSIS
Compare representative imported read tools with independent SCOM SDK observations.
.DESCRIPTION
Runs the hash-pinned executable in read-only mode with warehouse disabled. Reads the protected lab settings path from SCOM_LAB_SETTINGS and the optional credential from SCOM_MG_PASSWORD. The native SDK helper uses Windows PowerShell. Output is a JSON summary without raw SDK data, object IDs, lab names or credentials. A missing representative fixture is labeled separately from a failed assertion.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $HostExecutable,
    [Parameter(Mandatory)][ValidatePattern('^[a-fA-F0-9]{64}$')][string] $ExpectedSha256,
    [string] $LabSettingsPath = $env:SCOM_LAB_SETTINGS,
    [string] $SdkPath = $env:SCOM_SDK_PATH
)

$ErrorActionPreference = 'Stop'
$report = [ordered]@{ schemaVersion = 1; candidateSha256 = $ExpectedSha256.ToUpperInvariant(); candidateHashVerified = $false; passed = $false; checks = @() }
$checks = [Collections.Generic.List[object]]::new()
$script:requestId = 0
$protocol = @{
    'io.modelcontextprotocol/protocolVersion' = '2026-07-28'
    'io.modelcontextprotocol/clientInfo' = @{ name = 'cookdown-lab-source-read-test'; version = '1.0.0' }
    'io.modelcontextprotocol/clientCapabilities' = @{}
}

function Assert-Check([bool] $Condition, [string] $Code) {
    if (-not $Condition) {
        $failure = [InvalidOperationException]::new('Source read assertion failed.')
        $failure.Data['check'] = $Code
        throw $failure
    }
}

function Get-FailureCode([Exception] $Exception) {
    if ($Exception.Data.Contains('check')) { return $Exception.Data['check'] }
    'unexpected_runtime_failure'
}

function Test-Case([string] $Name, [scriptblock] $Read) {
    try {
        $status = & $Read
        $checks.Add(@{ check = $Name; status = $(if ($status -eq 'gap') { 'fixture gap' } else { 'passed' }) })
    } catch {
        $checks.Add(@{ check = $Name; status = 'failed'; reason = Get-FailureCode $_.Exception })
    }
}

function New-LabProcess([string] $FileName) {
    $launch = [Diagnostics.ProcessStartInfo]::new($FileName)
    $launch.UseShellExecute = $false
    $launch.CreateNoWindow = $true
    $launch.RedirectStandardInput = $true
    $launch.RedirectStandardOutput = $true
    $launch.RedirectStandardError = $true
    $launch.StandardInputEncoding = [Text.UTF8Encoding]::new($false)
    $launch.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
    $launch.StandardErrorEncoding = [Text.UTF8Encoding]::new($false)
    foreach ($key in 'SCOM_Scom__ManagementServer', 'SCOM_USERNAME', 'SCOM_PASSWORD', 'SCOM_CREDENTIAL_TARGET',
            'SCOM_MG_PASSWORD', 'SCOM_LAB_SCOPED_PASSWORD', 'SCOM_LAB_FIXTURE_KEY') {
        [void] $launch.Environment.Remove($key)
    }
    $launch.Environment['SCOM_SERVER'] = $settings.managementServer
    $launch.Environment['SCOM_SDK_PATH'] = $SdkPath
    if ($settings.runAsUser) {
        $launch.Environment['SCOM_USERNAME'] = $settings.runAsUser
        $launch.Environment['SCOM_PASSWORD'] = $env:SCOM_MG_PASSWORD
    }
    $launch
}

function Read-Native([switch] $OverviewOnly) {
    $launch = New-LabProcess (Get-Command powershell.exe).Source
    [void] $launch.Environment.Remove('PSModulePath')
    foreach ($arg in '-NoProfile', '-NonInteractive', '-File', (Join-Path $PSScriptRoot 'fixtures/lab/scripts/Get-SourceReadFixtures.ps1')) {
        $launch.ArgumentList.Add($arg)
    }
    if ($OverviewOnly) { $launch.ArgumentList.Add('-OverviewOnly') }
    $native = [Diagnostics.Process]::Start($launch)
    $output = $native.StandardOutput.ReadToEndAsync()
    $errorText = $native.StandardError.ReadToEndAsync()
    try {
        $native.StandardInput.Close()
        if (-not $native.WaitForExit(120000)) {
            $native.Kill($true)
            [void] $native.WaitForExit(5000)
            Assert-Check $false 'native_read_timeout'
        }
        if ($native.ExitCode -ne 0) {
            $label = $errorText.GetAwaiter().GetResult().Trim()
            if ($label -notmatch '^native_[a-z_]+ [A-Za-z]+ line \d+$') { $label = 'native_read_failed' }
            Assert-Check $false $label
        }
        ConvertFrom-Json -InputObject $output.GetAwaiter().GetResult() -AsHashtable -Depth 64
    } finally {
        $native.Dispose()
    }
}

function Invoke-Tool([string] $Name, [hashtable] $Arguments = @{}, [switch] $ExpectError) {
    $id = ++$script:requestId
    $payload = @{ jsonrpc = '2.0'; id = $id; method = 'tools/call'; params = @{ name = $Name; arguments = $Arguments; _meta = $protocol } }
    $deadline = [Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds(110))
    try {
        [void] $process.StandardInput.WriteLineAsync((ConvertTo-Json -InputObject $payload -Depth 24 -Compress)).WaitAsync($deadline.Token).GetAwaiter().GetResult()
        do {
            $line = $process.StandardOutput.ReadLineAsync().WaitAsync($deadline.Token).GetAwaiter().GetResult()
            Assert-Check ($null -ne $line) 'mcp_unexpected_exit'
            $response = ConvertFrom-Json -InputObject $line -AsHashtable -Depth 64
        } until ($response.id -eq $id)
    } catch [OperationCanceledException] {
        Assert-Check $false 'mcp_read_timeout'
    } finally {
        $deadline.Dispose()
    }
    $result = $response.result.structuredContent
    Assert-Check ($null -eq $response.error -and $null -ne $result) "${Name}_structured_result"
    if (-not $ExpectError) {
        Assert-Check ($response.result.isError -ne $true -and -not $result.error) "${Name}_read"
    }
    $result
}

function Assert-Pack($Actual, $Expected) {
    Assert-Check ($Actual.name -ceq $Expected.name -and $Actual.version -ceq $Expected.version -and $Actual.sealed -eq $Expected.sealed) 'pack_native_metadata'
}

function Get-OverviewCounts($Record, [datetimeoffset] $Since) {
    @($Record.open.Count, @($Record.open | Where-Object { [datetimeoffset] $_.raised -ge $Since }).Count,
        @($Record.open | Where-Object severity -EQ 2).Count) -join ','
}

function Get-ObjectHealthLabel([string] $State) {
    switch ($State) {
        'Success' { 'Healthy' }
        'Error' { 'Critical' }
        'Uninitialized' { 'Not monitored' }
        default { $State }
    }
}

try {
    Assert-Check ([IO.Path]::IsPathFullyQualified($HostExecutable) -and (Test-Path -LiteralPath $HostExecutable -PathType Leaf)) 'candidate_absolute_path'
    $path = (Resolve-Path -LiteralPath $HostExecutable).Path
    Assert-Check ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ieq $ExpectedSha256) 'candidate_hash'
    $report.candidateHashVerified = $true
    Assert-Check ($LabSettingsPath -and $SdkPath) 'lab_settings_required'
    $settings = Get-Content -LiteralPath $LabSettingsPath -Raw | ConvertFrom-Json -AsHashtable
    Assert-Check ($settings.managementServer -and (-not $settings.runAsUser -or $env:SCOM_MG_PASSWORD)) 'lab_credentials_required'
    $fixture = Read-Native
    $launch = New-LabProcess $path
    $launch.ArgumentList.Add('--disable-data-warehouse')
    $process = [Diagnostics.Process]::Start($launch)
    $stderr = $process.StandardError.ReadToEndAsync()
    try {
        $connection = Invoke-Tool 'scom_test_connection'
        Assert-Check ($connection.isConnected -and $connection.managementGroup -ceq $fixture.group -and $connection.identity -ieq $fixture.identity) 'native_management_group_and_identity'
        $checks.Add(@{check = 'candidate_connection_identity'; status = 'passed'})

        Test-Case 'management_group_status' {
            $status = (Invoke-Tool 'scom_get_management_group_status').managementGroupStatus
            Assert-Check ($status.managementServers.Count -eq $fixture.servers.Count -and $status.agents.total -eq $fixture.agents) 'native_servers_and_agent_count'
            foreach ($expected in $fixture.servers) {
                $actual = $status.managementServers | Where-Object computerId -CEQ $expected.id
                Assert-Check ($actual.healthServiceId -ceq $expected.healthId -and $actual.reportedVersion -ceq $expected.version -and
                    $actual.state -ceq $expected.state -and $actual.isAvailable -eq $expected.available) 'native_management_server_fields'
            }
        }

        Test-Case 'overview_native_counts' {
            $overview = (Invoke-Tool 'scom_get_overview' @{ hours = 1 }).scomOverview
            $following = Read-Native -OverviewOnly
            Assert-Check ($overview.managementGroup -ceq $fixture.group -and $overview.hours -eq 1 -and $following.group -ceq $fixture.group) 'overview_scope'
            $expected = Get-OverviewCounts $fixture $overview.since
            if ((Get-OverviewCounts $following $overview.since) -cne $expected) { return 'gap' }
            Assert-Check ((@($overview.counts.open, $overview.counts.openRaisedSince, $overview.counts.openError) -join ',') -ceq $expected) 'native_overview_counts'
        }

        Test-Case 'management_pack_exact_and_id' {
            $pack = $fixture.packs | Where-Object name -CEQ 'System.Library' | Select-Object -First 1
            if (-not $pack) { return 'gap' }
            foreach ($query in @{ text = $pack.name; mode = 'exact' }, @{ text = $pack.id; mode = 'id' }) {
                $page = (Invoke-Tool 'scom_find_management_packs' @{ query = $query.text }).managementPacks
                Assert-Check ($page.match -ceq $query.mode -and $page.total -eq 1) 'pack_query_match'
                Assert-Pack $page.packs[0] $pack
            }
        }

        Test-Case 'management_pack_paging' {
            if ($fixture.packs.Count -lt 4) { return 'gap' }
            $page = (Invoke-Tool 'scom_find_management_packs' @{ limit = 2 }).managementPacks
            Assert-Check ($page.total -eq $fixture.packs.Count -and $page.nextCursor -and $page.packs.Count -eq 2) 'pack_first_page'
            $next = (Invoke-Tool 'scom_find_management_packs' @{ limit = 2; cursor = $page.nextCursor }).managementPacks
            Assert-Check ($next.total -eq $page.total -and $next.packs.Count -eq 2 -and @($page.packs + $next.packs | ForEach-Object name | Sort-Object -Unique).Count -eq 4) 'pack_cursor_advances'
            $mismatch = Invoke-Tool 'scom_find_management_packs' @{ limit = 2; query = 'System.Library'; cursor = $page.nextCursor } -ExpectError
            Assert-Check ($mismatch.error -match 'query') 'pack_cursor_scope'
            foreach ($row in $page.packs + $next.packs) { Assert-Pack $row ($fixture.packs | Where-Object name -CEQ $row.name) }
        }

        Test-Case 'server_inventory_native_object' {
            if (-not $fixture.computer) { return 'gap' }
            $inventory = (Invoke-Tool 'scom_find_monitoring_inventory' @{ query = $fixture.computer.name; type = 'server'; match = 'exact' }).inventory
            $row = $inventory.groups.rows | Where-Object id -CEQ $fixture.computer.id
            Assert-Check ($inventory.scope -ceq 'estate') 'inventory_estate_scope'
            Assert-Check ($null -ne $row) 'native_inventory_server_present'
            Assert-Check ($row.health -ceq (Get-ObjectHealthLabel $fixture.computer.state)) 'native_inventory_server_health'
            Assert-Check ($row.displayName -ceq $fixture.computer.display) 'native_inventory_server_name'
        }

        Test-Case 'object_detail_native_fields' {
            $computer = $fixture.computer
            if (-not $computer) { return 'gap' }
            $object = (Invoke-Tool 'scom_get_object' @{ objectId = $computer.id; historyLimit = 5 }).object
            Assert-Check ($object.id -ceq $computer.id -and $object.displayName -ceq $computer.display) 'native_object_identity'
            Assert-Check ($object.health.state -ceq (Get-ObjectHealthLabel $computer.state)) 'native_object_health'
            Assert-Check ($object.isAvailable -eq $computer.available) 'native_object_availability'
            Assert-Check ($object.maintenance.inMaintenance -eq $computer.maintenance) 'native_object_maintenance'
            Assert-Check ($object.history.changes.Count -le 5) 'object_history_limit'
        }

        Test-Case 'group_health_direct_members' {
            $memberGroup = $fixture.memberGroup
            if (-not $memberGroup) { return 'gap' }
            $health = (Invoke-Tool 'scom_get_group_health' @{ objectId = $memberGroup.id; limit = 50 }).groupHealth
            Assert-Check ($health.group.id -ceq $memberGroup.id -and $health.counts.total -eq $memberGroup.members.Count) 'native_group_membership'
            $available = @($memberGroup.members | Where-Object available).Count
            $unhealthy = @($memberGroup.members | Where-Object { $_.state -in 'Warning', 'Error' })
            Assert-Check ($health.counts.available -eq $available -and $health.counts.inMaintenance -eq @($memberGroup.members | Where-Object maintenance).Count) 'native_group_availability'
            if ($unhealthy.Count -le 50) {
                Assert-Check (($health.members.id | Sort-Object) -join ',' -ceq (($unhealthy.id | Sort-Object) -join ',')) 'native_unhealthy_members'
            }
            $counts = (Invoke-Tool 'scom_get_group_health' @{ objectId = $memberGroup.id; countsOnly = $true }).groupHealth
            Assert-Check ($counts.counts.total -eq $health.counts.total -and -not $counts.Contains('members') -and -not $counts.Contains('truncated')) 'group_counts_only'
        }

        Test-Case 'resultant_enabled_against_sdk' {
            if (-not $fixture.effective.workflows.Count) { return 'gap' }
            $effective = (Invoke-Tool 'scom_get_object_effective_monitoring' @{ objectId = $fixture.effective.id; limit = 20 }).effectiveMonitoring
            Assert-Check ($effective.object.id -ceq $fixture.effective.id -and $effective.settingsEstablished -eq $true -and
                $effective.workflows.Count -gt 0 -and $effective.counts.workflows -eq $fixture.effective.workflows.Count) 'native_effective_population'
            foreach ($actual in $effective.workflows) {
                $expected = $fixture.effective.workflows | Where-Object id -CEQ $actual.id
                Assert-Check ($actual.name -ceq $expected.name -and $actual.kind -ceq $expected.kind -and $actual.effectiveValue -ieq $expected.value) 'native_effective_enabled'
            }
        }

        foreach ($kind in 'monitor', 'rule') {
            Test-Case "workflow_${kind}_against_sdk" {
                $alert = $fixture.alerts | Where-Object kind -CEQ $kind
                if (-not $alert) { return 'gap' }
                $workflow = (Invoke-Tool 'scom_get_workflow' @{ workflowId = $alert.workflowId }).workflow
                Assert-Check ($workflow.id -ceq $alert.workflowId -and $workflow.kind -ceq $alert.kind -and $workflow.name -ceq $alert.workflowName -and
                    $workflow.managementPack.name -ceq $alert.workflowPack) 'native_workflow_identity'
            }
        }

        Test-Case 'timeline_native_alert_event' {
            $alert = $fixture.alerts | Sort-Object raised -Descending | Select-Object -First 1
            if (-not $alert) { return 'gap' }
            $timeline = (Invoke-Tool 'scom_get_timeline' @{ alertId = $alert.id; include = @('alerts'); hours = 2; children = 'none'; limit = 200 }).timeline
            $entry = $timeline.entries | Where-Object { $_.kind -ceq 'alertRaised' -and $_.alertId -ceq $alert.id }
            Assert-Check ($timeline.target.alertId -ceq $alert.id -and $timeline.target.object.id -ceq $alert.objectId -and $timeline.sources.Count -eq 1 -and
                $timeline.sources[0].status -ceq 'complete' -and $entry -and [datetimeoffset] $entry.time -eq [datetimeoffset] $alert.raised) 'native_timeline_alert_raised'
        }

        Test-Case 'read_only_alert_action_discovery' {
            if (-not $fixture.alerts.Count) { return 'gap' }
            foreach ($alert in $fixture.alerts) {
                $actions = (Invoke-Tool 'scom_get_alert_actions' @{ alertId = $alert.id; limit = 2 }).actions
                Assert-Check ($actions.alert.id -ceq $alert.id -and $actions.alert.source.id -ceq $alert.objectId -and
                    $actions.alert.raisedBy.id -ceq $alert.workflowId -and $actions.update.runWith -ceq 'console') 'native_action_target_console_route'
                foreach ($item in 'reset', 'recalculate', 'tasks', 'diagnostics', 'recoveries') {
                    if ($actions[$item]) { Assert-Check ($actions[$item].runWith -ceq 'console') 'read_only_action_route' }
                }
            }
        }
    } finally {
        try {
            $process.StandardInput.Close()
            if (-not $process.WaitForExit(7000)) {
                $process.Kill($true)
                [void] $process.WaitForExit(3000)
                Assert-Check $false 'mcp_shutdown_timeout'
            }
            [void] $stderr.GetAwaiter().GetResult()
            Assert-Check ($process.ExitCode -eq 0) 'mcp_process_exit'
        } finally {
            $process.Dispose()
        }
    }
    $report.passed = @($checks | Where-Object status -EQ 'failed').Count -eq 0
} catch {
    $report.failure = Get-FailureCode $_.Exception
} finally {
    $report.checks = $checks.ToArray()
}

ConvertTo-Json -InputObject $report -Depth 5
if (-not $report.passed) { exit 1 }
