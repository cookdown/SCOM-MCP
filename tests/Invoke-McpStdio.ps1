#Requires -Version 7.4
[CmdletBinding(DefaultParameterSetName = 'Smoke')]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[a-zA-Z0-9_-]+$')]
    [string] $Profile,

    [string] $WinRmDeployment,
    [string] $HostExecutable,
    [string] $ExpectedSha256,
    [switch] $EnableWrites,
    [switch] $DisableDataWarehouse,

    # A story may supply its published local host's launcher (for example a network-isolated child).
    [Diagnostics.ProcessStartInfo] $LocalLauncher,

    [Parameter(ParameterSetName = 'Smoke')]
    [string] $ExpectedManagementGroup,

    [Parameter(Mandatory, ParameterSetName = 'List')]
    [switch] $ListTools,

    [Parameter(Mandatory, ParameterSetName = 'Call')]
    [string] $Tool,

    [Parameter(ParameterSetName = 'Call')]
    [hashtable] $Arguments = @{},

    [ValidateRange(1, 600)]
    [int] $TimeoutSeconds = 30
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/ScomMcpLabProfile.ps1"
if ($LocalLauncher -and ($WinRmDeployment -or $HostExecutable -or $ExpectedSha256 -or $EnableWrites -or $DisableDataWarehouse)) {
    throw 'Set the executable and mode arguments on the supplied -LocalLauncher.'
}
$launchOptions = @{
    HostExecutable = $HostExecutable; ExpectedSha256 = $ExpectedSha256
    EnableWrites = $EnableWrites; DisableDataWarehouse = $DisableDataWarehouse
}
$start = if ($LocalLauncher) {
    $LocalLauncher
} elseif ($WinRmDeployment) {
    New-ScomMcpLabLauncherStartInfo $Profile $WinRmDeployment $TimeoutSeconds @launchOptions
} else {
    New-ScomMcpLabProcessStartInfo $Profile @launchOptions
}
$start.RedirectStandardInput = $true
$start.RedirectStandardOutput = $true
$start.RedirectStandardError = $true
$start.StandardInputEncoding = [System.Text.UTF8Encoding]::new($false)
$start.StandardOutputEncoding = [System.Text.UTF8Encoding]::new($false)
$start.StandardErrorEncoding = [System.Text.UTF8Encoding]::new($false)

$requestParams = @{
    _meta = @{
        'io.modelcontextprotocol/protocolVersion' = '2026-07-28'
        'io.modelcontextprotocol/clientInfo' = @{ name = 'cookdown-scom-stdio-test'; version = '1.0.0' }
        'io.modelcontextprotocol/clientCapabilities' = @{}
    }
}
if ($ListTools) {
    $method = 'tools/list'
} else {
    $method = 'tools/call'
    $requestParams.name = if ($Tool) { $Tool } else { 'scom_test_connection' }
    $requestParams.arguments = $Arguments
}
$request = @{ jsonrpc = '2.0'; id = 1; method = $method; params = $requestParams }
$requestJson = $request | ConvertTo-Json -Compress -Depth 50

# Keep the last stderr text so a failed launch can say why. It never enters the protocol output.
function Get-HostDiagnostics {
    [void] $stderrRead.Wait(5000)
    if (-not $stderrRead.IsCompletedSuccessfully) { return '' }
    $text = $stderrRead.Result.Trim()
    if (-not $text) { return '' }
    if ($text.Length -gt 2000) { $text = '...' + $text.Substring($text.Length - 2000) }
    "`nHost stderr:`n$text"
}

# The WinRM launcher closes the remote host and session after stdin closes, so give it time.
$exitWaitMs = if ($WinRmDeployment) { 20000 } else { 2000 }
$process = [System.Diagnostics.Process]::Start($start)
$stderrRead = $process.StandardError.ReadToEndAsync()
try {
    # Over WinRM, allow time to open the session and launch, so the relay's own timeout error can arrive.
    $clientSeconds = if ($WinRmDeployment) { $TimeoutSeconds + 30 } else { $TimeoutSeconds }
    $deadline = [System.Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds($clientSeconds))
    try {
        [void] $process.StandardInput.WriteLineAsync($requestJson).WaitAsync($deadline.Token).GetAwaiter().GetResult()
        do {
            $line = $process.StandardOutput.ReadLineAsync().WaitAsync($deadline.Token).GetAwaiter().GetResult()
            if ($null -eq $line) {
                [void] $process.WaitForExit($exitWaitMs)
                throw "The MCP host closed stdout before returning a response.$(Get-HostDiagnostics)"
            }
            try {
                $response = ConvertFrom-Json -InputObject $line -AsHashtable
            } catch {
                throw 'The MCP host returned a line on stdout that was not valid JSON.'
            }
            if ($response.jsonrpc -cne '2.0') { throw 'The MCP host returned an invalid JSON-RPC message.' }
        } until ($response.id -eq $request.id)
    } catch [System.OperationCanceledException] {
        throw "MCP request '$method' timed out after $clientSeconds seconds."
    } finally {
        $deadline.Dispose()
    }
} finally {
    try {
        $process.StandardInput.Close()
        if (-not $process.WaitForExit($exitWaitMs)) {
            $process.Kill($true)
            $process.WaitForExit()
        }
    } finally {
        $process.Dispose()
    }
}

if ($response.error) {
    throw "MCP request '$method' failed ($($response.error.code)). $($response.error.message)"
}
$result = $response.result
if ($null -eq $result) { throw "MCP request '$method' returned no result." }

if ($PSCmdlet.ParameterSetName -eq 'Smoke') {
    $connection = $result.structuredContent
    if ($result.isError -or $connection.isConnected -isnot [bool] -or -not $connection.isConnected) {
        throw "SCOM connection check failed. $($connection.error)"
    }
    if (-not $connection.managementGroup) { throw 'SCOM returned no management group name.' }
    if ($ExpectedManagementGroup -and $connection.managementGroup -cne $ExpectedManagementGroup) {
        throw "Expected SCOM management group '$ExpectedManagementGroup', received '$($connection.managementGroup)'."
    }
    $connection | Select-Object isConnected, managementGroup, managementServer | ConvertTo-Json
} else {
    $result | ConvertTo-Json -Depth 50
    if ($result.isError) { exit 1 }
}
