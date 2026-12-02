#Requires -Version 7.4
[CmdletBinding()]
param([Parameter(Mandatory)][string] $HostExecutable)

$ErrorActionPreference = 'Stop'
$executable = (Resolve-Path -LiteralPath $HostExecutable).Path
$protocol = @{
    'io.modelcontextprotocol/protocolVersion' = '2026-07-28'
    'io.modelcontextprotocol/clientInfo' = @{ name = 'scom-host-mode-test'; version = '1.0.0' }
    'io.modelcontextprotocol/clientCapabilities' = @{}
}
$writeTools = @('scom_update_alert', 'scom_execute_action')
$warehouseTool = 'scom_get_performance_series'
$commonTools = @('scom_get_help', 'scom_test_connection', 'scom_get_alert_actions', 'scom_list_resolution_states',
    'scom_list_performance_counters', 'scom_get_performance_data')

function New-Launcher([string[]] $LaunchArguments, [string] $PackagedDisable = 'false') {
    $launcher = [Diagnostics.ProcessStartInfo]::new($executable)
    $launcher.UseShellExecute = $false
    $launcher.CreateNoWindow = $true
    $launcher.RedirectStandardInput = $true
    $launcher.RedirectStandardOutput = $true
    $launcher.RedirectStandardError = $true
    $launcher.StandardInputEncoding = [Text.UTF8Encoding]::new($false)
    $launcher.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
    $launcher.StandardErrorEncoding = [Text.UTF8Encoding]::new($false)
    foreach ($key in @('SCOM_Scom__ManagementServer', 'SCOM_PASSWORD', 'SCOM_CREDENTIAL_TARGET', 'SCOM_DW_TIMEOUT')) {
        [void] $launcher.Environment.Remove($key)
    }
    foreach ($argument in $LaunchArguments) { [void] $launcher.ArgumentList.Add($argument) }
    # A partial synthetic credential makes SDK reads fail validation before any network access.
    $launcher.Environment['SCOM_SERVER'] = '127.0.0.1'
    $launcher.Environment['SCOM_USERNAME'] = 'TEST\offline'
    $launcher.Environment['SCOM_ENABLE_WRITES'] = 'true'
    $launcher.Environment['SCOM_DISABLE_DATA_WAREHOUSE'] = $PackagedDisable
    $launcher.Environment['Logging__LogLevel__Default'] = 'Debug'
    $launcher.Environment['SCOM_DW_CONNECTION_STRING'] = 'Server=tcp:127.0.0.1,1;Initial Catalog=UnusedWarehouse;Integrated Security=true;Connect Timeout=1;Pooling=false'
    $launcher
}

function Invoke-Request([Diagnostics.Process] $Process, [string] $Method, [hashtable] $Params = @{}) {
    $id = ++$script:requestId
    $Params['_meta'] = $protocol
    $message = @{ jsonrpc = '2.0'; id = $id; method = $Method; params = $Params }
    $json = ConvertTo-Json -InputObject $message -Compress -Depth 20
    $deadline = [Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds(20))
    try {
        [void] $Process.StandardInput.WriteLineAsync($json).WaitAsync($deadline.Token).GetAwaiter().GetResult()
        do {
            $line = $Process.StandardOutput.ReadLineAsync().WaitAsync($deadline.Token).GetAwaiter().GetResult()
            if ($null -eq $line) { throw "The host stopped before replying to $Method." }
            $response = ConvertFrom-Json -InputObject $line -AsHashtable
            if ($response.jsonrpc -cne '2.0') { throw "Unexpected stdout while waiting for $Method." }
        } until ($response.id -eq $id)
        $response
    } finally {
        $deadline.Dispose()
    }
}

function Invoke-Tool([Diagnostics.Process] $Process, [string] $Name, [hashtable] $Arguments = @{}) {
    Invoke-Request $Process 'tools/call' @{ name = $Name; arguments = $Arguments }
}

function Invoke-Mode($Mode) {
    $launcher = New-Launcher $Mode.flags $Mode.packagedDisable
    if (-not $Mode.warehouse) { $launcher.Environment['SCOM_DW_TIMEOUT'] = 'offline-regression-sentinel' }
    if ($Mode.environment) {
        foreach ($entry in $Mode.environment.GetEnumerator()) {
            if ($null -eq $entry.Value) {
                [void] $launcher.Environment.Remove($entry.Key)
            } else {
                $launcher.Environment[$entry.Key] = $entry.Value
            }
        }
    }
    if ($Mode.probeWarehouse) {
        # Exercise the discovery counter. The partial credential stops before any SDK network access.
        [void] $launcher.Environment.Remove('SCOM_DW_CONNECTION_STRING')
    }
    $process = [Diagnostics.Process]::Start($launcher)
    $stderrRead = $process.StandardError.ReadToEndAsync()
    try {
        $discovery = (Invoke-Request $process 'server/discover').result
        $serverInfo = $discovery._meta['io.modelcontextprotocol/serverInfo']
        if ($serverInfo.name -cne 'cookdown-scom-mcp' -or -not $serverInfo.version) {
            throw 'The launch returned an unexpected MCP server identity.'
        }
        $expectedMetadata = if ($Mode.writes -and -not $Mode.warehouse) { '+writes.sdk-only' }
            elseif ($Mode.writes) { '+writes' } elseif (-not $Mode.warehouse) { '+sdk-only' } else { '' }
        $baseVersion = $serverInfo.version.Split('+')[0]
        if ($serverInfo.version -cne ($baseVersion + $expectedMetadata)) {
            throw 'The server identity does not distinguish this catalogue from other launch modes.'
        }
        $reply = Invoke-Request $process 'tools/list'
        $tools = @($reply.result.tools)
        $names = @($tools.name | Sort-Object -CaseSensitive)
        if ($reply.result.ttlMs -ne 1800000 -or $reply.result.cacheScope -cne 'private') {
            throw 'Expected the installed tool catalogue to advertise a private 30-minute cache.'
        }
        $expected = $commonTools + @($writeTools | Where-Object { $Mode.writes })
        if ($Mode.warehouse) { $expected += $warehouseTool }
        $optional = $writeTools + $warehouseTool
        $hidden = @($optional | Where-Object { $_ -cnotin $expected })
        $missing = @($expected | Where-Object { $_ -cnotin $names })
        if ($missing.Count) { throw "Required tools missing from discovery: $($missing -join ', ')." }

        $catalogueHelp = (Invoke-Tool $process 'scom_get_help').result.structuredContent
        $catalogue = $catalogueHelp.tools
        if ($catalogueHelp.serverVersion -cne $serverInfo.version -or ($catalogue.name -join ',') -cne ($names -join ',')) {
            throw 'Help and discovery disagree on the version or tool catalogue.'
        }
        $unknownCall = Invoke-Tool $process 'scom_offline_test_nonexistent'
        if (-not $unknownCall.error) { throw 'An unknown tool did not generate a protocol error.' }
        foreach ($name in $optional) {
            $inMode = $name -cin $expected
            if ($inMode -ne ($name -cin $names) -or $inMode -ne $discovery.instructions.Contains($name)) {
                throw "The mode, discovery and server instructions disagree for $name."
            }
            if (-not $inMode) {
                $argsForHidden = switch ($name) {
                    'scom_update_alert' { @{ alertId = '11111111-1111-4111-8111-111111111111'; comment = 'Offline check' } }
                    'scom_execute_action' { @{ actionKind = 'task'; actionId = '11111111-1111-4111-8111-111111111111'; objectId = '22222222-2222-4222-8222-222222222222' } }
                    default { @{ counterName = 'Processor Time' } }
                }
                $direct = Invoke-Tool $process $name $argsForHidden
                $help = (Invoke-Tool $process 'scom_get_help' @{ toolName = $name }).result
                if (-not $direct.error -or $direct.error.code -ne $unknownCall.error.code -or
                    -not $help.isError -or $help.structuredContent.requestedName -cne $name -or $help.structuredContent.guide) {
                    throw "A disabled tool remained reachable: $name."
                }
            }
        }

        foreach ($tool in $tools) {
            $help = (Invoke-Tool $process 'scom_get_help' @{ toolName = $tool.name }).result
            $detail = $help.structuredContent
            $row = $catalogue | Where-Object name -CEQ $tool.name
            $schema = ConvertTo-Json -InputObject $tool.inputSchema -Compress -Depth 40
            if ($help.isError -or $detail.name -cne $tool.name -or -not $detail.guide -or
                $tool.annotations.readOnlyHint -ne ($tool.name -cnotin $writeTools) -or
                $detail.changesScom -ne ($tool.name -cin $writeTools) -or $detail.changesScom -ne $row.changesScom -or
                $tool.inputSchema.additionalProperties -ne $false -or
                (ConvertTo-Json -InputObject $detail.inputSchema -Compress -Depth 40) -cne $schema -or
                -not (Test-Json -Json (ConvertTo-Json -InputObject $detail.guide.exampleArguments -Compress -Depth 20) -Schema $schema -ErrorAction SilentlyContinue)) {
                throw "The mode, annotations, help or closed schema disagree for $($tool.name)."
            }
            $publicText = $tool.description + (ConvertTo-Json -InputObject $detail.guide -Compress -Depth 20)
            foreach ($name in $hidden) {
                if ($publicText.Contains($name)) { throw "$($tool.name) recommends disabled tool $name." }
            }
            if ($tool.name -ceq 'scom_get_alert_actions') {
                $route = if ($Mode.writes) { 'scom_execute_action' } else { 'Operations console' }
                if (-not $detail.guide.nextStep.Contains($route)) { throw 'Action discovery help omitted the available route.' }
            }
        }

        $strict = (Invoke-Tool $process 'scom_get_help' @{ enableWrites = $true; disableDataWarehouse = $false }).result
        if (-not $strict.isError -or $strict.structuredContent.code -cne 'unknown_argument') {
            throw 'A tool call accepted arguments for changing the host mode.'
        }
        $connection = (Invoke-Tool $process 'scom_test_connection').result.structuredContent
        $credentialError = $Mode.connectionError ?? 'SCOM_USERNAME is set'
        if ($connection.isConnected -ne $false -or $connection.error -notmatch "$credentialError|SCOM SDK") {
            throw "The offline SDK connection test did not return its expected error: $($connection.error)"
        }
        if ($Mode.probeWarehouse) {
            $probe = Invoke-Tool $process $warehouseTool @{ counterName = 'Processor Time' }
            if (-not $probe.result.isError) { throw 'The offline warehouse discovery probe did not report an error.' }
        }
    } finally {
        $process.StandardInput.Close()
        if (-not $process.WaitForExit(5000)) { $process.Kill($true); $process.WaitForExit() }
        $diagnostics = $stderrRead.GetAwaiter().GetResult()
        $runExitCode = $process.ExitCode
        $process.Dispose()
        if ($runExitCode -ne 0) { throw "Host launch or shutdown failed ($runExitCode).`n$diagnostics" }
        $discoveries = [regex]::Matches($diagnostics, 'Discovering the SCOM data warehouse').Count
        $expectedDiscoveries = if ($Mode.probeWarehouse) { 1 } else { 0 }
        if ($discoveries -ne $expectedDiscoveries -or $diagnostics -match 'Opening a SQL connection for warehouse performance history|Executing a SQL command for warehouse performance history') {
            throw 'The host attempted warehouse discovery or SQL access during an offline check.'
        }
    }
    Write-Output "Passed $($Mode.name)."
}

$script:requestId = 0
$modes = @(
    @{ name = 'default'; flags = @(); packagedDisable = 'false'; writes = $false; warehouse = $true; probeWarehouse = $true }
    @{ name = 'warehouse off'; flags = @('--disable-data-warehouse'); packagedDisable = 'invalid-but-overridden'; writes = $false; warehouse = $false
        environment = @{ SCOM_USERNAME = $null; SCOM_PASSWORD = 'offline-placeholder' }; connectionError = 'SCOM_PASSWORD is set' }
    @{ name = 'writes enabled'; flags = @('--enable-writes'); packagedDisable = 'false'; writes = $true; warehouse = $true
        environment = @{ SCOM_Scom__ManagementServer = ' ' }; connectionError = 'The SCOM management server is not set' }
    @{ name = 'writes enabled, warehouse off'; flags = @('--enable-writes', '--disable-data-warehouse', '--Scom:ManagementServer=127.0.0.1'); packagedDisable = 'false'; writes = $true; warehouse = $false
        environment = @{ SCOM_Scom__ManagementServer = ' ' } }
    @{ name = 'MCPB defaults'; flags = @('--enable-writes=false', '--disable-data-warehouse=false'); packagedDisable = 'false'; writes = $false; warehouse = $true }
    @{ name = 'MCPB both switches'; flags = @('--enable-writes=TRUE', '--disable-data-warehouse=TRUE'); packagedDisable = 'false'; writes = $true; warehouse = $false }
    @{ name = 'MCPB warehouse default preserves environment opt-out'; flags = @('--enable-writes=false', '--disable-data-warehouse=false'); packagedDisable = 'true'; writes = $false; warehouse = $false }
    @{ name = 'standalone warehouse opt-out wins over explicit false'; flags = @('--disable-data-warehouse', '--disable-data-warehouse=false'); packagedDisable = 'false'; writes = $false; warehouse = $false }
)
foreach ($mode in $modes) { Invoke-Mode $mode }

foreach ($option in '--enable-writes', '--disable-data-warehouse') {
    $invalid = [Diagnostics.Process]::Start((New-Launcher @("$option=invalid")))
    try {
        $invalid.StandardInput.Close()
        if (-not $invalid.WaitForExit(5000)) { $invalid.Kill($true); $invalid.WaitForExit() }
        if ($invalid.ExitCode -eq 0 -or $invalid.StandardError.ReadToEnd() -notmatch ([regex]::Escape($option) + ' must be true or false')) {
            throw "The launcher accepted an invalid $option value."
        }
    } finally {
        $invalid.Dispose()
    }
}
