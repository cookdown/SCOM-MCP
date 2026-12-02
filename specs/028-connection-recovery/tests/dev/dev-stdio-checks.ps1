#Requires -Version 7.5
# Story 028 development checks over direct stdio against one server process on the assigned lab:
#  1. A healthy sweep (run it alone with -SweepOnly for its stderr) of every read tool leaves reconnects at 0 and writes no failure line to stderr
#     (no spurious recovery, review S13).
#  2. With OMSDK stopped: scom_execute_action in preview and confirm modes returns the connection's
#     recovery error (confirm adds "Nothing was run."), and Find Alerts, inventory and management pack
#     cursor resumes return their errors without rows (review M1, S8).
#  3. After OMSDK starts, scom_test_connection in the same process reports a full reconnect.
# The confirm call carries a token that can't verify, so even a live connection could run nothing.
# Not a retained check. Writes a JSON record that passes the profile leak check.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]+$')][string] $Profile,
    [Parameter(Mandatory)][string] $ResultPath,
    [string] $HostExecutable,
    [string] $ExpectedSha256,
    [switch] $EnableWrites,
    [switch] $DisableDataWarehouse,
    [switch] $SweepOnly
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/../ConnectionRecoveryLab.ps1"
$lab = Get-ConnectionRecoveryLab $Profile
$start = New-ScomMcpLabProcessStartInfo $Profile $HostExecutable $ExpectedSha256 `
    -EnableWrites:$EnableWrites -DisableDataWarehouse:$DisableDataWarehouse
if (-not $SweepOnly -and -not (Test-ScomMcpLabWritesEnabled @($start.ArgumentList))) {
    throw 'The service-stop write-path check requires explicit write opt-in. Use -SweepOnly for the read-only checks.'
}
$start.RedirectStandardInput = $true; $start.RedirectStandardOutput = $true; $start.RedirectStandardError = $true
$process = [Diagnostics.Process]::Start($start)
$stderr = $process.StandardError.ReadToEndAsync()
$script:id = 0
$calls = [Collections.Generic.List[object]]::new()

function Send($Message) { $process.StandardInput.WriteLine(($Message | ConvertTo-Json -Compress -Depth 20)); $process.StandardInput.Flush() }
function Receive([int] $Id) {
    while ($true) {
        $line = $process.StandardOutput.ReadLine()
        if ($null -eq $line) { throw 'The server closed stdout.' }
        $message = $line | ConvertFrom-Json -AsHashtable -Depth 80 -DateKind String
        if ($message.id -eq $Id) { return $message }
    }
}
function Call([string] $Tool, [hashtable] $Arguments = @{}, [string] $Phase) {
    $script:id++
    $clock = [Diagnostics.Stopwatch]::StartNew()
    Send @{ jsonrpc = '2.0'; id = $script:id; method = 'tools/call'; params = @{ name = $Tool; arguments = $Arguments } }
    $reply = Receive $script:id
    $result = $reply.result.structuredContent
    $error = if ($result -is [Collections.IDictionary] -and $result.Contains('error')) { [string]$result.error }
        elseif ($result -is [Collections.IDictionary] -and $result.Contains('isConnected') -and !$result.isConnected) { [string]$result.error } else { $null }
    $record = [ordered]@{ phase = $Phase; tool = $Tool; arguments = $Arguments; ms = $clock.ElapsedMilliseconds
        isError = [bool]$reply.result.isError; error = $error
        reconnects = if ($result -is [Collections.IDictionary] -and $result.Contains('reconnects')) { $result.reconnects } else { $null }
        lastReconnect = if ($result -is [Collections.IDictionary]) { $result.lastReconnect } else { $null } }
    $calls.Add($record)
    '{0,-6} {1,-38} {2,6} ms  {3}' -f $Phase, $Tool, $record.ms, $(if ($error) { 'error: ' + $error.Substring(0, [Math]::Min(150, $error.Length)) } else { 'ok' }) | Write-Host
    $result
}
function Find-Key($Value, [string] $Name) {
    if ($Value -is [Collections.IDictionary]) {
        if ($Value.Contains($Name)) { return $Value[$Name] }
        foreach ($key in $Value.Keys) { $found = Find-Key $Value[$key] $Name; if ($null -ne $found) { return $found } }
    } elseif ($Value -is [Collections.IEnumerable] -and $Value -isnot [string]) {
        foreach ($item in $Value) { $found = Find-Key $item $Name; if ($null -ne $found) { return $found } }
    }
    $null
}
function Find-Named($Value, [string] $DisplayName) {
    if ($Value -is [Collections.IDictionary]) {
        if ($Value.Contains('displayName') -and $Value['displayName'] -ceq $DisplayName -and $Value.Contains('id')) { return [string]$Value['id'] }
        foreach ($key in $Value.Keys) { $found = Find-Named $Value[$key] $DisplayName; if ($found) { return $found } }
    } elseif ($Value -is [Collections.IEnumerable] -and $Value -isnot [string]) {
        foreach ($item in $Value) { $found = Find-Named $item $DisplayName; if ($found) { return $found } }
    }
    $null
}
function First-Guid($Value, [string] $Name) {
    if ($Value -is [Collections.IDictionary]) {
        foreach ($key in $Value.Keys) {
            $parsed = [guid]::Empty
            if ($key -ceq $Name -and [guid]::TryParse([string]$Value[$key], [ref]$parsed)) { return [string]$Value[$key] }
        }
        foreach ($key in $Value.Keys) { $found = First-Guid $Value[$key] $Name; if ($found) { return $found } }
    } elseif ($Value -is [Collections.IEnumerable] -and $Value -isnot [string]) {
        foreach ($item in $Value) { $found = First-Guid $item $Name; if ($found) { return $found } }
    }
    $null
}

$stopped = $false
try {
    Send @{ jsonrpc = '2.0'; id = 0; method = 'initialize'; params = @{ protocolVersion = '2025-06-18'; capabilities = @{}; clientInfo = @{ name = 'story-028-dev-check'; version = '1' } } }
    [void](Receive 0)
    Send @{ jsonrpc = '2.0'; method = 'notifications/initialized' }

    # 1. Healthy sweep of the SDK stories, with IDs found along the way.
    $p = 'sweep'
    [void](Call scom_test_connection @{} $p)
    [void](Call scom_list_resolution_states @{} $p)
    $recent = Call scom_list_recent_alerts @{ limit = 5 } $p
    $alerts = Call scom_find_alerts @{ limit = 1 } $p
    $alertId = First-Guid $recent 'id'
    $alert = Call scom_get_alert @{ id = $alertId } $p
    $objectId = First-Guid (Find-Key $alert 'source') 'id'
    $workflowId = First-Guid (Find-Key $alert 'raisedBy') 'id'
    [void](Call scom_get_alert_actions @{ alertId = $alertId; limit = 5 } $p)
    [void](Call scom_get_timeline @{ alertId = $alertId; children = 'none'; include = @('alerts', 'stateChanges') } $p)
    [void](Call scom_list_maintenance @{ limit = 5 } $p)
    [void](Call scom_get_object @{ objectId = $objectId; historyLimit = 5 } $p)
    [void](Call scom_get_object_health_tree @{ objectId = $objectId } $p)
    [void](Call scom_get_object_effective_monitoring @{ objectId = $objectId } $p)
    if ($workflowId) { [void](Call scom_get_workflow @{ workflowId = $workflowId } $p) }
    $counters = Call scom_list_performance_counters @{ objectId = $objectId; scope = 'computer' } $p
    $owner = @(Find-Key $counters 'objects') | Where-Object { @($_.counters).Count -gt 0 } | Select-Object -First 1
    $seriesId = if ($owner) { First-Guid @($owner.counters)[0] 'seriesId' } else { $null }
    $seriesObject = if ($owner) { [string]$owner.id } else { $null }
    if ($seriesId) { [void](Call scom_get_performance_data @{ objectId = $(if ($seriesObject) { $seriesObject } else { $objectId }); seriesId = $seriesId; bucket = 'auto' } $p) }
    $inventory = Call scom_find_monitoring_inventory @{ query = 'Windows'; limit = 1 } $p
    $groups = Call scom_find_monitoring_inventory @{ query = 'All Windows Computers' } $p
    $groupId = Find-Named $groups 'All Windows Computers'
    if ($groupId) { [void](Call scom_get_group_health @{ objectId = $groupId; countsOnly = $true } $p) }
    $packs = Call scom_find_management_packs @{} $p
    [void](Call scom_get_overview @{} $p)
    [void](Call scom_get_management_group_status @{} $p)
    [void](Call scom_get_help @{ toolName = 'scom_test_connection' } $p)
    $afterSweep = Call scom_test_connection @{} $p

    if (!$SweepOnly) {
        # 2. A failed recovery, met by the write tool and by three cursor resumes.
        $p = 'down'
        Invoke-LabService $lab Stop; $stopped = $true
        # The first resume meets the held, lost connection and its failed recovery; the rest meet no
        # connection, so they start no connect and return their unavailable-cursor errors at once.
        [void](Call scom_find_alerts @{ limit = 1; cursor = [string]$alerts.nextCursor } $p)
        $action = @{ actionKind = 'task'; actionId = [guid]::NewGuid().ToString('D'); objectId = [guid]::NewGuid().ToString('D') }
        [void](Call scom_execute_action $action $p)
        [void](Call scom_execute_action ($action + @{ confirm = $true; previewToken = 'AAAAAAAAAAA=' }) $p)
        [void](Call scom_find_monitoring_inventory @{ query = 'Windows'; limit = 1; cursor = [string]$inventory.inventory.nextCursor } $p)
        [void](Call scom_find_management_packs @{ cursor = [string]$packs.managementPacks.nextCursor } $p)
    }
}
finally {
    if ($stopped) {
        Invoke-LabService $lab Start
        $canary = Wait-LabCanary $lab
        [void](Call scom_test_connection @{} 'after')
    }
    $process.StandardInput.Close()
    if (!$process.WaitForExit(15000)) { $process.Kill() }
}

$lines = @($stderr.Result -split "`r?`n" | Where-Object { $_ -like 'cookdown-scom-mcp: *' })
$record = [ordered]@{
    check = 'story 028 development checks over direct stdio'; profile = $Profile; identity = $lab.Identity
    revision = (git -C $root rev-parse HEAD); srcDirty = [bool](git -C $root status --porcelain -- src)
    adapterSha256 = (Get-FileHash -LiteralPath (Join-Path (Split-Path -Parent $start.FileName) 'CookdownCommunity.Scom.Mcp.Adapter.dll')).Hash
    sweep = [ordered]@{ tools = @($calls | Where-Object phase -eq 'sweep' | ForEach-Object tool | Sort-Object -Unique)
        errors = @($calls | Where-Object { $_.phase -eq 'sweep' -and $_.error } | ForEach-Object { "$($_.tool): $($_.error)" })
        reconnectsAfter = $afterSweep.reconnects
        # Only a sweep-only run's stderr belongs to the sweep alone.
        failureLines = if ($SweepOnly) { ,@($lines | Where-Object { $_ -match 'connection failure found|reconnect|discarded|lost' }) } else { $null } }
    canary = $canary; calls = $calls; serverStderr = $lines
}
$json = $record | ConvertTo-Json -Depth 12
if ($json.Contains($lab.Password)) { throw 'The record contains the profile password; not saved.' }
[IO.File]::WriteAllText($ResultPath, $json)
"saved $ResultPath"
