#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $HostExecutable,
    [Parameter(Mandatory)][ValidatePattern('^[a-fA-F0-9]{64}$')][string] $ExpectedSha256,
    [Parameter(Mandatory)][string] $ManagementServer,
    [Parameter(Mandatory)][string] $ExpectedManagementGroup,
    [Parameter(Mandatory)][ValidateSet('Allowed', 'Denied')][string] $WarehouseAccess,
    [string] $ExpectedScomIdentity,
    [string] $WarehouseCounterName,
    [string] $WarehouseObjectName,
    [string] $WarehouseInstanceName,
    [string] $WarehouseEntity,
    [ValidateRange(1, 87600)][int] $WarehouseRawLookbackHours = 24,
    [ValidateRange(1, 87600)][int] $WarehouseHourlyLookbackHours = 168,
    [ValidateRange(1, 87600)][int] $WarehouseDailyLookbackHours = 720,
    [switch] $CompareNativeWarehouse,
    [string] $NativeWarehouseServer,
    [string] $NativeWarehouseDatabase,
    [guid] $SdkPerformanceObjectId = [guid]::Empty,
    [string] $SdkCounterFilter,
    [ValidateSet('object', 'computer')][string] $SdkPerformanceScope = 'object',
    [ValidateRange(5, 600)][int] $RequestTimeoutSeconds = 120
)

$ErrorActionPreference = 'Stop'
$protocol = @{
    'io.modelcontextprotocol/protocolVersion' = '2026-07-28'
    'io.modelcontextprotocol/clientInfo' = @{ name = 'scom-lab-candidate-test'; version = '1.0.0' }
    'io.modelcontextprotocol/clientCapabilities' = @{}
}
$writeTools = @('scom_update_alert', 'scom_execute_action')
$warehouseTool = 'scom_get_performance_series'
$nativeWarehouseConnection = $null
$script:requestId = 0

function Confirm-Check([bool] $Condition, [string] $Check) {
    if (-not $Condition) {
        $failure = [InvalidOperationException]::new('The candidate did not pass an acceptance check.')
        $failure.Data['check'] = $Check
        throw $failure
    }
}

function Get-FailureCheck([Exception] $Exception) {
    if ($Exception.Data.Contains('check')) { return $Exception.Data['check'] }
    'candidate_runtime'
}

function New-Request([string] $Method, [hashtable] $Parameters = @{}) {
    $Parameters['_meta'] = $protocol
    @{ jsonrpc = '2.0'; id = ++$script:requestId; method = $Method; params = $Parameters }
}

function Invoke-RequestBatch($Session, [hashtable[]] $Requests) {
    $deadline = [Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds($RequestTimeoutSeconds))
    $pending = @{}
    $replies = @{}
    try {
        foreach ($request in $Requests) {
            $pending[$request.id] = $true
            $line = ConvertTo-Json -InputObject $request -Depth 24 -Compress
            [void] $Session.StandardInput.WriteLineAsync($line).WaitAsync($deadline.Token).GetAwaiter().GetResult()
        }

        while ($pending.Count -gt 0) {
            $line = $Session.StandardOutput.ReadLineAsync().WaitAsync($deadline.Token).GetAwaiter().GetResult()
            Confirm-Check ($null -ne $line) 'mcp_unexpected_exit'
            $reply = ConvertFrom-Json -InputObject $line -AsHashtable -Depth 64
            Confirm-Check ($reply.jsonrpc -ceq '2.0') 'mcp_unexpected_stdout'
            if ($null -eq $reply.id) { continue }
            $id = [int] $reply.id
            Confirm-Check ($pending.ContainsKey($id)) 'mcp_unexpected_response'
            $pending.Remove($id)
            $replies[$id] = $reply
        }

        foreach ($request in $Requests) { $replies[$request.id] }
    } catch [OperationCanceledException] {
        Confirm-Check $false 'mcp_request_timeout'
    } finally {
        $deadline.Dispose()
    }
}

function Invoke-Tool($Session, [string] $Tool, [hashtable] $Arguments = @{}) {
    Invoke-RequestBatch $Session @((New-Request 'tools/call' @{ name = $Tool; arguments = $Arguments }))
}

function Get-StructuredResult($Reply, [string] $Check) {
    $result = $Reply.result
    Confirm-Check ($null -eq $Reply.error -and $null -ne $result.structuredContent -and
        $result.isError -ne $true -and $null -eq $result.structuredContent.error) $Check
    $result.structuredContent
}

function Test-Catalogue($Session, [bool] $Warehouse, [bool] $Writes) {
    $discovery = (Invoke-RequestBatch $Session @((New-Request 'server/discover'))).result
    Confirm-Check ($discovery._meta['io.modelcontextprotocol/serverInfo'].name -ceq 'cookdown-scom-mcp') 'mcp_server_identity'
    $tools = (Invoke-RequestBatch $Session @((New-Request 'tools/list'))).result.tools
    $names = @($tools.name | Sort-Object -CaseSensitive)
    foreach ($required in @('scom_get_help', 'scom_test_connection', 'scom_list_recent_alerts',
            'scom_list_performance_counters', 'scom_get_performance_data', 'scom_get_alert_actions')) {
        Confirm-Check ($required -cin $names) 'required_sdk_tools'
    }

    $catalogue = Get-StructuredResult (Invoke-Tool $Session 'scom_get_help') 'catalogue_help'
    Confirm-Check (($catalogue.tools.name -join ',') -ceq ($names -join ',')) 'catalogue_matches_help'
    $unknown = Invoke-Tool $Session 'scom_lab_acceptance_missing_tool'
    Confirm-Check ($null -ne $unknown.error.code) 'unknown_tool_protocol_error'

    foreach ($optional in $writeTools + $warehouseTool) {
        $expected = if ($optional -ceq $warehouseTool) { $Warehouse } else { $Writes }
        $help = (Invoke-Tool $Session 'scom_get_help' @{ toolName = $optional }).result
        Confirm-Check (($optional -cin $names) -eq $expected -and
            ([string] $discovery.instructions).Contains($optional) -eq $expected) 'optional_tool_visibility'
        if ($expected) {
            $readOnly = $optional -ceq $warehouseTool
            $entry = $tools | Where-Object name -CEQ $optional
            Confirm-Check ($entry.annotations.readOnlyHint -eq $readOnly -and $help.isError -ne $true -and
                $help.structuredContent.changesScom -eq (-not $readOnly) -and
                $help.structuredContent.name -ceq $optional -and $null -ne $help.structuredContent.guide) 'optional_tool_annotations_and_help'
        } else {
            # Use arguments with no valid write target even if this check exposes a regression.
            $argsForHidden = if ($optional -ceq $warehouseTool) { @{ counterName = 'lab-acceptance-hidden-counter' } } else { @{} }
            $direct = Invoke-Tool $Session $optional $argsForHidden
            Confirm-Check ($direct.error.code -eq $unknown.error.code -and $help.isError -eq $true -and
                $help.structuredContent.requestedName -ceq $optional -and $null -eq $help.structuredContent.guide) 'hidden_tool_dispatch_and_help'
        }
    }

    $actionHelp = Get-StructuredResult (Invoke-Tool $Session 'scom_get_help' @{ toolName = 'scom_get_alert_actions' }) 'action_discovery_help'
    $route = if ($Writes) { 'scom_execute_action' } else { 'Operations console' }
    Confirm-Check (([string] $actionHelp.guide.nextStep).Contains($route)) 'action_discovery_route'
    $names.Count
}

function Test-SdkRead($Session) {
    # Recent alerts performs a fresh SDK read when invoked again after warehouse work.
    $result = Get-StructuredResult (Invoke-Tool $Session 'scom_list_recent_alerts' @{ limit = 1 }) 'sdk_recent_alerts'
    Confirm-Check ($result.limit -eq 1 -and $null -ne $result.alerts -and $result.alerts.Count -le 1) 'sdk_recent_alert_shape'
}

function Test-SdkPerformance($Session) {
    $arguments = @{ objectId = $SdkPerformanceObjectId.ToString('D'); scope = $SdkPerformanceScope; limit = 20 }
    if (-not [string]::IsNullOrWhiteSpace($SdkCounterFilter)) { $arguments.nameFilter = $SdkCounterFilter }
    $result = Get-StructuredResult (Invoke-Tool $Session 'scom_list_performance_counters' $arguments) 'sdk_performance_counters'
    $selected = foreach ($owner in $result.counters.objects) {
        foreach ($counter in $owner.counters) {
            if ($counter.samples24h -gt 0) { @{ objectId = $owner.id; seriesId = $counter.seriesId } }
        }
    }
    $series = $selected | Select-Object -First 1
    Confirm-Check ($null -ne $series) 'sdk_performance_fixture_samples'
    $result = Get-StructuredResult (Invoke-Tool $Session 'scom_get_performance_data' $series) 'sdk_performance_data'
    Confirm-Check ($result.data.source -ceq 'operationalDatabase' -and $result.data.state -ceq 'samplesPresent' -and
        $result.data.summary.samples -gt $result.data.summary.nullSamples) 'sdk_performance_operational_samples'
}

function Get-WarehouseArguments {
    $counter = if ($WarehouseCounterName) { $WarehouseCounterName } else { 'lab-acceptance-denied-counter' }
    $arguments = @{ counterName = $counter; limit = 7 }
    if ($WarehouseObjectName) { $arguments.objectName = $WarehouseObjectName }
    if ($WarehouseInstanceName) { $arguments.instanceName = $WarehouseInstanceName }
    if ($WarehouseEntity) { $arguments.entity = $WarehouseEntity }
    $arguments
}

function Test-WarehouseAllowed($Session) {
    $arguments = Get-WarehouseArguments
    $levels = @(
        @{ name = 'Raw'; aggregate = $null; hours = $WarehouseRawLookbackHours }
        @{ name = 'Hourly'; aggregate = 'Minimum'; hours = $WarehouseHourlyLookbackHours }
        @{ name = 'Daily'; aggregate = 'Maximum'; hours = $WarehouseDailyLookbackHours }
    )
    foreach ($level in $levels) {
        $arguments.resolution = $level.name
        $arguments.lookbackHours = $level.hours
        if ($level.aggregate) { $arguments.summaryValueType = $level.aggregate }
        $history = Get-StructuredResult (Invoke-Tool $Session $warehouseTool $arguments) "warehouse_$($level.name)_read"
        Confirm-Check ($history.resolution -ceq $level.name -and $history.summaryValueType -ceq $level.aggregate -and
            $history.sampleCount -gt 0 -and $history.sampleCount -le $arguments.limit -and
            [DateTimeOffset] $history.fromUtc -lt [DateTimeOffset] $history.toUtc) "warehouse_$($level.name)_shape"
        $samples = 0
        foreach ($series in $history.series) {
            Confirm-Check ($series.counterName -ieq $WarehouseCounterName -and
                (-not $WarehouseObjectName -or $series.objectName -ieq $WarehouseObjectName) -and
                (-not $WarehouseInstanceName -or $series.instanceName -ieq $WarehouseInstanceName) -and
                (-not $WarehouseEntity -or $series.entity -ieq $WarehouseEntity -or $series.entityPath -ieq $WarehouseEntity)) 'warehouse_counter_filters'
            $samples += $series.samples.Count
        }
        Confirm-Check ($samples -eq $history.sampleCount) 'warehouse_sample_count'
        if ($CompareNativeWarehouse) {
            try {
                $nativeMatch = Test-ScomLabNativeWarehouse $nativeWarehouseConnection $history $arguments
            } catch {
                Confirm-Check $false "warehouse_$($level.name)_native_read"
            }
            Confirm-Check $nativeMatch "warehouse_$($level.name)_native_samples"
        }
        $level.name
    }
}

function Test-WarehouseEmpty($Session) {
    $arguments = @{ counterName = ('lab-acceptance-missing-' + [guid]::NewGuid().ToString('N')); resolution = 'Raw'; lookbackHours = 1; limit = 1 }
    $empty = Get-StructuredResult (Invoke-Tool $Session $warehouseTool $arguments) 'warehouse_empty_read'
    Confirm-Check ($null -ne $empty.series -and $empty.series.Count -eq 0 -and
        $empty.sampleCount -eq 0 -and $empty.truncated -eq $false) 'warehouse_empty_result'
}

function Test-WarehouseDenied($Session) {
    $arguments = Get-WarehouseArguments
    $requests = foreach ($attempt in 1..3) {
        New-Request 'tools/call' @{ name = $warehouseTool; arguments = $arguments }
    }
    $replies = @(Invoke-RequestBatch $Session $requests)
    $prior = $null
    foreach ($reply in $replies) {
        $text = $reply.result.content[0].text
        Confirm-Check ($reply.result.isError -eq $true -and $text -match 'OpsMgrReader' -and
            $text -match 'after five minutes' -and ($null -eq $prior -or $text -ceq $prior)) 'warehouse_denial_message'
        $prior = $text
    }
    Confirm-Check ($replies.Count -eq 3) 'warehouse_denial_requests'
    $replies.Count
}

function Test-CandidateMode($Mode, [string] $Executable) {
    $test = [ordered]@{ mode = $Mode.name; passed = $false; warehouseEnabled = $Mode.warehouse; writesEnabled = $Mode.writes }
    $process = $null
    $diagnostics = ''
    try {
        $launch = [Diagnostics.ProcessStartInfo]::new($Executable)
        $launch.UseShellExecute = $false
        $launch.CreateNoWindow = $true
        $launch.RedirectStandardInput = $true
        $launch.RedirectStandardOutput = $true
        $launch.RedirectStandardError = $true
        $launch.StandardInputEncoding = [Text.UTF8Encoding]::new($false)
        $launch.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
        $launch.StandardErrorEncoding = [Text.UTF8Encoding]::new($false)
        $launch.ArgumentList.Add("--Scom:ManagementServer=$ManagementServer")
        if (-not $Mode.warehouse) {
            $launch.ArgumentList.Add('--disable-data-warehouse')
            if ([string]::IsNullOrWhiteSpace($launch.Environment['SCOM_DW_CONNECTION_STRING'])) {
                # A valid but inert override must still be ignored by the disabled host.
                $launch.Environment['SCOM_DW_CONNECTION_STRING'] =
                    'Server=tcp:127.0.0.1,1;Initial Catalog=UnusedWarehouse;Integrated Security=true;Connect Timeout=1;Pooling=false'
            }
        }
        if ($Mode.writes) { $launch.ArgumentList.Add('--enable-writes') }
        $launch.Environment['SCOM_DISABLE_DATA_WAREHOUSE'] = 'false'
        $launch.Environment['Logging__LogLevel__Default'] = 'Warning'
        $launch.Environment['Logging__LogLevel__CookdownCommunity.Scom.Mcp.Adapter.Operations.Warehouse'] = 'Debug'
        # The legacy category keeps diagnostics available for previously signed candidates.
        $launch.Environment['Logging__LogLevel__Cookdown.Scom.Mcp.Adapter.Operations.Warehouse'] = 'Debug'
        $process = [Diagnostics.Process]::Start($launch)
        $stderrRead = $process.StandardError.ReadToEndAsync()

        $test.toolCount = Test-Catalogue $process $Mode.warehouse $Mode.writes
        $connection = Get-StructuredResult (Invoke-Tool $process 'scom_test_connection') 'sdk_connection'
        Confirm-Check ($connection.isConnected -eq $true -and $connection.managementGroup -ieq $ExpectedManagementGroup -and
            $connection.managementServer -ieq $ManagementServer -and -not [string]::IsNullOrWhiteSpace($connection.identity)) 'sdk_management_group'
        if ($ExpectedScomIdentity) { Confirm-Check ($connection.identity -ieq $ExpectedScomIdentity) 'sdk_expected_identity' }
        $test.sdkConnection = $true
        Test-SdkRead $process
        $test.sdkRead = $true
        if ($SdkPerformanceObjectId -ne [guid]::Empty) {
            Test-SdkPerformance $process
            $test.sdkPerformance = $true
        }

        if ($Mode.warehouse) {
            if ($WarehouseAccess -eq 'Allowed') {
                $test.warehouseResolutions = @(Test-WarehouseAllowed $process)
                if ($CompareNativeWarehouse) { $test.nativeWarehouseResolutions = $test.warehouseResolutions }
                Test-WarehouseEmpty $process
                $test.warehouseEmptyResult = $true
            } else {
                $test.warehouseDenialReplies = Test-WarehouseDenied $process
            }

            Test-SdkRead $process
            $test.sdkReadAfterWarehouse = $true
        }
    } catch {
        $test.failure = Get-FailureCheck $_.Exception
    } finally {
        if ($process) {
            try {
                $process.StandardInput.Close()
                if (-not $process.WaitForExit(8000)) {
                    $process.Kill($true)
                    $process.WaitForExit()
                    Confirm-Check $false 'host_shutdown_timeout'
                }

                $diagnostics = $stderrRead.GetAwaiter().GetResult()
                Confirm-Check ($process.ExitCode -eq 0) 'host_exit_code'
            } catch {
                if (-not $test.failure) { $test.failure = Get-FailureCheck $_.Exception }
            } finally {
                $process.Dispose()
            }
        }
    }

    $test.warehouseDiscoveries = [regex]::Matches($diagnostics, 'Discovering the SCOM data warehouse through the management group\.').Count
    $test.warehouseSqlOpens = [regex]::Matches($diagnostics, 'Opening a SQL connection for warehouse performance history\.').Count
    $test.warehouseCommands = [regex]::Matches($diagnostics, 'Executing a SQL command for warehouse performance history\.').Count
    if (-not $test.failure) {
        try {
            if (-not $Mode.warehouse) {
                Confirm-Check ($test.warehouseDiscoveries -eq 0 -and $test.warehouseSqlOpens -eq 0 -and
                    $test.warehouseCommands -eq 0) 'warehouse_disabled_zero_attempts'
            } else {
                $expectedDiscovery = [int] [string]::IsNullOrWhiteSpace($launch.Environment['SCOM_DW_CONNECTION_STRING'])
                Confirm-Check ($test.warehouseDiscoveries -eq $expectedDiscovery) 'warehouse_discovery_attempts'
                if ($WarehouseAccess -eq 'Allowed') {
                    Confirm-Check ($test.warehouseSqlOpens -eq 4 -and $test.warehouseCommands -eq 4) 'warehouse_allowed_attempts'
                } else {
                    Confirm-Check ($test.warehouseSqlOpens -eq 1 -and $test.warehouseCommands -le 1) 'warehouse_denial_bounded_attempts'
                }
            }
        } catch {
            $test.failure = Get-FailureCheck $_.Exception
        }
    }

    $test.passed = -not $test.failure
    $test
}

$report = [ordered]@{
    schemaVersion = 1
    passed = $false
    candidateSha256 = $ExpectedSha256.ToUpperInvariant()
    candidateHashVerified = $false
    warehouseAccess = $WarehouseAccess.ToLowerInvariant()
    nativeWarehouseComparison = [bool] $CompareNativeWarehouse
    modes = @()
}
try {
    Confirm-Check ([IO.Path]::IsPathFullyQualified($HostExecutable) -and (Test-Path -LiteralPath $HostExecutable -PathType Leaf)) 'candidate_absolute_path'
    $executable = (Resolve-Path -LiteralPath $HostExecutable).Path
    Confirm-Check ((Get-FileHash -LiteralPath $executable -Algorithm SHA256).Hash -ieq $ExpectedSha256) 'candidate_hash'
    $report.candidateHashVerified = $true
    Confirm-Check ($WarehouseAccess -eq 'Denied' -or -not [string]::IsNullOrWhiteSpace($WarehouseCounterName)) 'warehouse_counter_required'
    Confirm-Check (-not $SdkCounterFilter -or $SdkPerformanceObjectId -ne [guid]::Empty) 'sdk_counter_object_required'
    Confirm-Check ($CompareNativeWarehouse -or -not ($NativeWarehouseServer -or $NativeWarehouseDatabase)) 'native_warehouse_opt_in_required'
    if ($CompareNativeWarehouse) {
        Confirm-Check ($WarehouseAccess -eq 'Allowed') 'native_warehouse_requires_allowed'
        . "$PSScriptRoot/ScomLabNativeWarehouse.ps1"
        try {
            $nativeWarehouseConnection = New-ScomLabNativeWarehouseConnectionString $NativeWarehouseServer $NativeWarehouseDatabase $env:SCOM_DW_CONNECTION_STRING
        } catch {
            Confirm-Check $false 'native_warehouse_integrated_target_required'
        }
    }

    $modes = @(
        @{ name = 'default'; warehouse = $true; writes = $false }
        @{ name = 'warehouse-off'; warehouse = $false; writes = $false }
        @{ name = 'writes-enabled'; warehouse = $true; writes = $true }
        @{ name = 'writes-enabled-warehouse-off'; warehouse = $false; writes = $true }
    )
    foreach ($mode in $modes) { $report.modes += Test-CandidateMode $mode $executable }
    $report.passed = @($report.modes | Where-Object { -not $_.passed }).Count -eq 0
} catch {
    $report.failure = Get-FailureCheck $_.Exception
}

ConvertTo-Json -InputObject $report -Depth 8
if (-not $report.passed) { exit 1 }
