#Requires -Version 7.4
<#
.SYNOPSIS
Verifies MCP warehouse cancellation using a loopback listener that never completes SQL pre-login.
.DESCRIPTION
On Windows, supply the extracted candidate executable and its verified SHA-256. The script uses
only loopback SQL connections and reports queued and in-flight cancellation, a replacement request,
and offline help in the same server process.
.EXAMPLE
./tests/Test-SignedWarehouseCancellation.ps1 -HostExecutable $candidateExecutable -ExpectedSha256 $verifiedExecutableHash
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $HostExecutable,
    [Parameter(Mandatory)][ValidatePattern('^[a-fA-F0-9]{64}$')][string] $ExpectedSha256
)

$ErrorActionPreference = 'Stop'
$report = [ordered]@{ passed = $false; candidateHashVerified = $false; firstPrelogin = $false;
    queuedAtGate = $false; queuedCancellationVerified = $false; inFlightCancellationVerified = $false;
    replacementReadReachedSql = $false; replacementReadFinished = $false; postCancelHelp = $false }
$protocol = @{
    'io.modelcontextprotocol/protocolVersion' = '2026-07-28'
    'io.modelcontextprotocol/clientInfo' = @{ name = 'warehouse-cancellation-test'; version = '1.0.0' }
    'io.modelcontextprotocol/clientCapabilities' = @{}
}
$listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
$process = $null
$blockedSql = $null
$replacementSql = $null
$replies = @{}

function Send-McpTool([int] $Id, [string] $Name, [hashtable] $Arguments) {
    $message = @{ jsonrpc = '2.0'; id = $Id; method = 'tools/call';
        params = @{ name = $Name; arguments = $Arguments; _meta = $protocol } }
    $process.StandardInput.WriteLine((ConvertTo-Json -InputObject $message -Compress -Depth 16))
}

function Send-McpCancellation([int] $Id) {
    $message = @{ jsonrpc = '2.0'; method = 'notifications/cancelled';
        params = @{ requestId = $Id; reason = 'Controlled loopback cancellation'; _meta = $protocol } }
    $process.StandardInput.WriteLine((ConvertTo-Json -InputObject $message -Compress -Depth 16))
}

function Receive-McpReply([int] $Id) {
    $deadline = [Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds(12))
    try {
        while (-not $replies.ContainsKey($Id)) {
            $line = $process.StandardOutput.ReadLineAsync().WaitAsync($deadline.Token).GetAwaiter().GetResult()
            if ($null -eq $line) { throw 'The candidate closed stdout before responding.' }
            $message = ConvertFrom-Json -InputObject $line -AsHashtable
            if ($null -ne $message.id) { $replies[[int] $message.id] = $message }
        }
        $replies[$Id]
    } finally { $deadline.Dispose() }
}

function Assert-SqlPrelogin([Net.Sockets.TcpClient] $Socket) {
    $buffer = [byte[]]::new(64)
    $read = $Socket.GetStream().ReadAsync($buffer, 0, $buffer.Length).WaitAsync([TimeSpan]::FromSeconds(8)).GetAwaiter().GetResult()
    if ($read -lt 1 -or $buffer[0] -ne 0x12) { throw 'The loopback connection did not start with SQL pre-login.' }
}

$stage = 'candidate_hash'
try {
    $path = (Resolve-Path -LiteralPath $HostExecutable).Path
    if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ine $ExpectedSha256) { throw 'Candidate hash mismatch.' }
    $report.candidateHashVerified = $true

    $stage = 'loopback_listener'
    $listener.Start()
    $port = $listener.LocalEndpoint.Port
    $start = [Diagnostics.ProcessStartInfo]::new($path)
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.RedirectStandardInput = $true
    $start.StandardInputEncoding = [Text.UTF8Encoding]::new($false)
    $start.Environment['SCOM_DISABLE_DATA_WAREHOUSE'] = 'false'
    $start.Environment['SCOM_DW_CONNECTION_STRING'] = "Data Source=tcp:127.0.0.1,$port;Initial Catalog=LoopbackOnly;Integrated Security=true;Encrypt=false;Connect Timeout=45;ConnectRetryCount=0;Pooling=false"
    $start.Environment['SCOM_DW_TIMEOUT'] = '00:00:10'
    $start.Environment['SCOM_RAW_RETENTION'] = '10.00:00:00'
    $start.Environment['SCOM_HOURLY_RETENTION'] = '400.00:00:00'
    $start.Environment['Logging__LogLevel__CookdownCommunity.Scom.Mcp.Adapter.Operations.Warehouse'] = 'Debug'
    # The legacy category keeps diagnostics available for previously signed candidates.
    $start.Environment['Logging__LogLevel__Cookdown.Scom.Mcp.Adapter.Operations.Warehouse'] = 'Debug'
    $process = [Diagnostics.Process]::Start($start)
    $stderr = $process.StandardError.ReadToEndAsync()

    $stage = 'first_prelogin'
    $warehouse = @{ counterName = 'Loopback test counter'; lookbackHours = 1; limit = 1 }
    $help = @{ toolName = 'scom_get_performance_series' }
    Send-McpTool 1 'scom_get_performance_series' $warehouse
    $blockedSql = $listener.AcceptTcpClientAsync().WaitAsync([TimeSpan]::FromSeconds(12)).GetAwaiter().GetResult()
    Assert-SqlPrelogin $blockedSql
    $report.firstPrelogin = $true

    $stage = 'queued_at_gate'
    Send-McpTool 2 'scom_get_performance_series' $warehouse
    Send-McpTool 3 'scom_get_help' $help
    if ((Receive-McpReply 3).result.structuredContent.name -cne $help.toolName -or $listener.Pending()) {
        throw 'The second warehouse request was not held behind the first.'
    }
    $report.queuedAtGate = $true

    $stage = 'queued_cancellation'
    Send-McpCancellation 2
    Send-McpTool 4 'scom_get_help' $help
    if ((Receive-McpReply 4).result.structuredContent.name -cne $help.toolName) { throw 'Help stopped responding.' }

    $stage = 'in_flight_cancellation'
    $timer = [Diagnostics.Stopwatch]::StartNew()
    Send-McpCancellation 1
    Send-McpTool 5 'scom_get_performance_series' $warehouse
    $replacementSql = $listener.AcceptTcpClientAsync().WaitAsync([TimeSpan]::FromSeconds(10)).GetAwaiter().GetResult()
    # The original socket stays open on the listener side until the final cleanup. The replacement
    # pre-login must start well before the original connect timeout or the cancellation did not help.
    Assert-SqlPrelogin $replacementSql
    $report.replacementOpenMilliseconds = $timer.ElapsedMilliseconds
    $report.inFlightCancellationVerified = $true
    $report.replacementReadReachedSql = $true

    $stage = 'replacement_result'
    $listener.Stop()
    $replacementSql.Dispose()
    $replacementSql = $null
    $result = Receive-McpReply 5
    $report.replacementReadFinished = $result.result.isError -eq $true
    Send-McpTool 6 'scom_get_help' $help
    $report.postCancelHelp = (Receive-McpReply 6).result.structuredContent.name -ceq $help.toolName
} catch {
    $report.failureStage = $stage
    $report.failureType = $_.Exception.GetBaseException().GetType().Name
} finally {
    if ($blockedSql) { $blockedSql.Dispose() }
    if ($replacementSql) { $replacementSql.Dispose() }
    $listener.Stop()
    if ($process) {
        $process.StandardInput.Close()
        if (-not $process.WaitForExit(8000)) { $process.Kill($true); $process.WaitForExit() }
        $diagnostics = $stderr.GetAwaiter().GetResult()
        $report.warehouseSqlOpens = [regex]::Matches($diagnostics, 'Opening a SQL connection for warehouse performance history').Count
        $report.warehouseCommands = [regex]::Matches($diagnostics, 'Executing a SQL command for warehouse performance history').Count
        $report.hostExitCode = $process.ExitCode
        $process.Dispose()
    }
}
$report.queuedCancellationVerified = $report.queuedAtGate -and $report.replacementReadFinished -and $report.warehouseSqlOpens -eq 2
$report.passed = -not $report.failureStage -and $report.queuedCancellationVerified -and $report.inFlightCancellationVerified -and
    $report.postCancelHelp -and $report.warehouseCommands -eq 0 -and $report.hostExitCode -eq 0
ConvertTo-Json -InputObject $report
if (-not $report.passed) { exit 1 }
