#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $HostExecutable,
    [Parameter(Mandatory)][datetimeoffset] $Since,
    [ValidateRange(1, 50)][int] $WarmSamples = 5,
    [ValidateRange(1, 200)][int] $MaintenanceLimit = 5,
    [ValidateRange(1, 87600)][int] $EndingWithinHours = 24,
    [guid] $FirstAlertId,
    [string] $LabSettingsPath = $env:SCOM_LAB_SETTINGS,
    [switch] $SourceHost
)

# Repeat with the same cutoff, profile and SDK for both executables. Only read operations.
$ErrorActionPreference = 'Stop'
$exe = (Resolve-Path -LiteralPath $HostExecutable).Path
$setup = Get-Content -LiteralPath $LabSettingsPath -Raw | ConvertFrom-Json -AsHashtable
if (-not $setup.managementServer -or ($setup.runAsUser -and -not $env:SCOM_MG_PASSWORD)) {
    throw 'Provide the lab profile and its configured credential.'
}
$start = [Diagnostics.ProcessStartInfo]::new($exe)
$start.WorkingDirectory = Split-Path -Parent $exe
$start.UseShellExecute = $false
$start.CreateNoWindow = $true
$start.RedirectStandardInput = $start.RedirectStandardOutput = $start.RedirectStandardError = $true
foreach ($key in 'SCOM_Scom__ManagementServer','SCOM_USERNAME','SCOM_PASSWORD','SCOM_CREDENTIAL_TARGET','SCOM_MG_PASSWORD') {
    [void] $start.Environment.Remove($key)
}
$start.Environment['SCOM_SERVER'] = $setup.managementServer
$start.Environment['SCOM_Scom__ManagementServer'] = $setup.managementServer
if ($setup.runAsUser) {
    $start.Environment['SCOM_USERNAME'] = $setup.runAsUser
    $start.Environment['SCOM_PASSWORD'] = $env:SCOM_MG_PASSWORD
}
if (-not $SourceHost) { $start.ArgumentList.Add('--disable-data-warehouse') }
$meta = @{
    'io.modelcontextprotocol/protocolVersion' = '2026-07-28'
    'io.modelcontextprotocol/clientCapabilities' = @{}
    'io.modelcontextprotocol/clientInfo' = @{name = 'scom-latency'; version = '1'}
}
$samples = [Collections.Generic.List[object]]::new()
$requestId = 0
function Invoke-Sample([string] $Name, [string] $Method, [hashtable] $Parameters, [int] $Iteration) {
    $id = ++$script:requestId
    $Parameters._meta = $meta
    $message = @{jsonrpc = '2.0'; id = $id; method = $Method; params = $Parameters} | ConvertTo-Json -Depth 8 -Compress
    $deadline = [Threading.CancellationTokenSource]::new([TimeSpan]::FromSeconds(90))
    try {
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $process.StandardInput.WriteLine($message)
        do {
            $line = $process.StandardOutput.ReadLineAsync().WaitAsync($deadline.Token).GetAwaiter().GetResult()
            if ($null -eq $line) { throw "Host exited during $Name." }
            $elapsed = $timer.Elapsed.TotalMilliseconds
            $reply = $line | ConvertFrom-Json -AsHashtable -Depth 100
        } until ($reply.id -eq $id)
        $value = $reply.result.structuredContent
        if ($reply.error -or $reply.result.isError -or $value.error -or
            ($Name -eq 'connection' -and -not $value.isConnected)) { throw "Lab request failed during $Name." }
        if ($Name -in 'alert-detail','first-detail' -and $value.alert.id -ne $Parameters.arguments.id) {
            throw "Lab request returned a different alert during $Name."
        }
        $ids = switch ($Name) {
            { $_ -like 'recent-*' } { foreach ($alert in $value.alerts) { $alert.id } }
            { $_ -in 'alert-detail','first-detail' } { $value.alert.id }
            { $_ -in 'maintenance','ending-soon' } { foreach ($item in $value.objects) { $item.id } }
        }
        $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes(($ids -join ','))))
        $sample = [ordered]@{operation = $Name; iteration = $Iteration; ms = [math]::Round($elapsed, 2);
            alerts = $value.alerts.Count; objects = $value.objects.Count; truncated = $value.truncated; orderedIdsSha256 = $digest}
        if ($Name -in 'maintenance','ending-soon') {
            $sample.total = $value.total
            $sample.distinctClasses = @($value.objects | ForEach-Object { $_.class.id } | Sort-Object -Unique).Count
            $details = ConvertTo-Json -InputObject $value.objects -Depth 10 -Compress
            $sample.objectsSha256 = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($details)))
        }
        $samples.Add($sample)
        return $value
    } finally { $deadline.Dispose() }
}

$process = [Diagnostics.Process]::Start($start)
$stderr = $process.StandardError.ReadToEndAsync()
try {
    $cutoff = $Since.UtcDateTime.ToString('o')
    $alertId = $null
    foreach ($iteration in 0..$WarmSamples) {
        $null = Invoke-Sample 'discover' 'server/discover' @{} $iteration
        $null = Invoke-Sample 'tools/list' 'tools/list' @{} $iteration
        $null = Invoke-Sample 'connection' 'tools/call' @{name = 'scom_test_connection'; arguments = @{}} $iteration
        if ($FirstAlertId) {
            $null = Invoke-Sample 'first-detail' 'tools/call' @{name = 'scom_get_alert'; arguments = @{id = $FirstAlertId.ToString('D')}} $iteration
        }
        foreach ($limit in 1, 25, 200) {
            $alerts = Invoke-Sample "recent-$limit" 'tools/call' @{name = 'scom_list_recent_alerts'; arguments = @{since = $cutoff; limit = $limit}} $iteration
            if (-not $alertId -and $alerts.alerts.Count) { $alertId = $alerts.alerts[0].id }
        }
        if ($alertId) {
            $null = Invoke-Sample 'alert-detail' 'tools/call' @{name = 'scom_get_alert'; arguments = @{id = $alertId}} $iteration
        }
        $null = Invoke-Sample 'maintenance' 'tools/call' @{name = 'scom_list_maintenance'; arguments = @{limit = $MaintenanceLimit}} $iteration
        if (-not $SourceHost) {
            $null = Invoke-Sample 'ending-soon' 'tools/call' @{name = 'scom_list_maintenance'; arguments = @{limit = $MaintenanceLimit; endingWithinHours = $EndingWithinHours}} $iteration
        }
    }
    [ordered]@{sha256 = (Get-FileHash -LiteralPath $exe).Hash; since = $cutoff; maintenanceLimit = $MaintenanceLimit;
        endingWithinHours = $EndingWithinHours; samples = $samples} | ConvertTo-Json -Depth 5
} finally {
    $process.StandardInput.Close()
    if (-not $process.WaitForExit(5000)) { $process.Kill($true) }
    $null = $stderr.GetAwaiter().GetResult()
    $process.Dispose()
}
