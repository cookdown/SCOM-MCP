#Requires -Version 7
# Story 011 happy-path test: one scom_get_alert_actions call through Claude Code on the fixture monitor alert,
# which returns every kind: update, reset, recalculate, the diagnostic, both recoveries and the task.
# Contracts: specs/002-mcp-test-harness/contracts/test-scripts.md, specs/011-alert-actions/contracts/test-scripts.md
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $Profile,
    [string] $HostExecutable,
    [string] $ExpectedSha256,
    [string] $WinRmDeployment,
    [switch] $EnableWrites,
    [switch] $DisableDataWarehouse
)

$ErrorActionPreference = 'Stop'

# ConvertFrom-Json -DateKind String exists only from PowerShell 7.5.
if ($PSVersionTable.PSVersion -lt [version]'7.5') {
    "FAIL configuration: PowerShell 7.5 or later is required (ConvertFrom-Json -DateKind); this is $($PSVersionTable.PSVersion)"
    exit 1
}

$root = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
$profilePath = Join-Path $root ".claude/scom-$Profile.json"
$fixturePath = Join-Path $root 'tests/fixtures/local/expected-alert-actions.json'

$hiddenTasks = @('System.Health.GetMonitorState', 'System.Health.ResetState', 'System.Health.TriggerState')
$expectedFields = @('comment', 'resolutionState', 'owner', 'ticketId') + @(1..10 | ForEach-Object { "customField$_" }) + @('clear')

# Property read that never throws: $null when the object or the property is missing.
function Get-Field([object] $Object, [string] $Name) {
    if ($null -eq $Object -or $Object -isnot [System.Management.Automation.PSCustomObject]) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

function Test-Has([object] $Object, [string] $Name) {
    return $null -ne $Object -and $Object -is [System.Management.Automation.PSCustomObject] -and $null -ne $Object.PSObject.Properties[$Name]
}

# A GUID from text; $null when the text is not one.
function ConvertTo-Guid([object] $Text) {
    $g = [guid]::Empty
    if ($Text -isnot [string] -or -not [guid]::TryParse($Text, [ref]$g)) { return $null }
    return $g
}

# GUIDs compared without regard to case or format.
function Test-SameGuid([object] $Text, [guid] $Expected) {
    $g = ConvertTo-Guid $Text
    return $null -ne $g -and $g -eq $Expected
}

# UTC text ending in Z that parses.
function Test-UtcTime([object] $Text) {
    if ($Text -isnot [string] -or -not $Text.EndsWith('Z', [StringComparison]::Ordinal)) { return $false }
    $t = [DateTime]::MinValue
    return [DateTime]::TryParse($Text, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$t)
}

function Test-Integer([object] $Value) {
    return $Value -is [int] -or $Value -is [long] -or $Value -is [System.Numerics.BigInteger]
}

# The row of $Items whose id is $Id, or $null.
function Find-Row([object] $Items, [guid] $Id) {
    return @($Items | Where-Object { Test-SameGuid (Get-Field $_ 'id') $Id })[0]
}

# --- Configuration (contract: Configuration), all before starting Claude Code.
if (-not (Test-Path -LiteralPath $fixturePath -PathType Leaf)) {
    'FAIL configuration: tests/fixtures/local/expected-alert-actions.json does not exist. Run Set-AlertActionsFixture.ps1 -Phase Alert; see tests/fixtures/README.md#alert-actions.'
    exit 1
}
try {
    $fixture = Get-Content -Raw -LiteralPath $fixturePath | ConvertFrom-Json -AsHashtable -DateKind String
}
catch {
    'FAIL configuration: tests/fixtures/local/expected-alert-actions.json is not valid JSON'
    exit 1
}
if ($null -eq $fixture -or $fixture -isnot [hashtable]) {
    'FAIL configuration: tests/fixtures/local/expected-alert-actions.json is not a JSON object'
    exit 1
}
$ids = @{}
foreach ($key in 'alertId', 'diagnosticId', 'resettingRecoveryId', 'chainedRecoveryId', 'taskId') {
    $ids[$key] = ConvertTo-Guid $fixture[$key]
    if ($null -eq $ids[$key]) {
        "FAIL configuration: $key is missing or not a GUID"
        exit 1
    }
}
foreach ($key in 'monitorName', 'monitorState') {
    if ($fixture[$key] -isnot [string] -or [string]::IsNullOrWhiteSpace($fixture[$key])) {
        "FAIL configuration: $key is missing or empty"
        exit 1
    }
}
foreach ($key in 'diagnosticEnabled', 'resettingRecoveryEnabled', 'chainedRecoveryEnabled') {
    if ($fixture[$key] -isnot [bool]) {
        "FAIL configuration: $key is missing or not true or false"
        exit 1
    }
}
$monitorName = $fixture['monitorName']
$monitorState = $fixture['monitorState']

# --- Run.
$alertId = $ids['alertId'].ToString('D')
$launch = @{
    Profile = $Profile; HostExecutable = $HostExecutable; ExpectedSha256 = $ExpectedSha256
    WinRmDeployment = $WinRmDeployment; EnableWrites = $EnableWrites; DisableDataWarehouse = $DisableDataWarehouse
}
$out = & "$root/tests/Invoke-McpTest.ps1" @launch -Tool scom_get_alert_actions `
    -Prompt "Call scom_get_alert_actions once with alertId set to $alertId, then report its result."
$harnessExit = $LASTEXITCODE
$json = $out -join "`n"
try {
    $summary = $json | ConvertFrom-Json -Depth 50 -DateKind String
}
catch {
    'FAIL harness: the harness output is not JSON'
    exit 1
}
# Lab values are not sensitive (constitution, Redaction), so the summary is printed as it is.
$summary | ConvertTo-Json -Depth 20

if ($harnessExit -ne 0) {
    "FAIL harness: $(Get-Field $summary 'failure')"
    exit 1
}

# --- Assertions (contract: Happy path), from the structured result only.
$results = Get-Field $summary 'results'
$result = if ($null -eq $results) { $null } else { @($results)[0] }
$actions = Get-Field $result 'actions'
$alert = Get-Field $actions 'alert'
$raisedBy = Get-Field $alert 'raisedBy'
$update = Get-Field $actions 'update'
$reset = Get-Field $actions 'reset'
$recalculate = Get-Field $actions 'recalculate'
$diagnostics = Get-Field $actions 'diagnostics'
$recoveries = Get-Field $actions 'recoveries'
$tasks = Get-Field $actions 'tasks'
$lines = @()

# 1
$toolCalls = Get-Field $summary 'toolCalls'
$lines += if ($toolCalls -eq 1) { 'PASS exactly 1 call' }
          else { "FAIL exactly 1 call: toolCalls is $toolCalls" }

# 2
$mcpErrors = Get-Field $summary 'mcpErrors'
$lines += if ($null -ne $mcpErrors -and $mcpErrors -eq 0) { 'PASS no MCP errors' }
          else { "FAIL no MCP errors: mcpErrors is $mcpErrors" }

# 3
$lines += if ($null -eq $result) { 'FAIL no error and no unavailable: the call returned no result' }
          elseif (Test-Has $result 'error') { "FAIL no error and no unavailable: error is '$(Get-Field $result 'error')'" }
          elseif ($null -eq $actions) { 'FAIL no error and no unavailable: actions is missing' }
          elseif (Test-Has $actions 'unavailable') { "FAIL no error and no unavailable: unavailable is $(Get-Field $actions 'unavailable' | ConvertTo-Json -Compress -Depth 5)" }
          else { 'PASS no error and no unavailable' }

# 4
$label = "alert.id is $alertId"
$lines += if (Test-SameGuid (Get-Field $alert 'id') $ids['alertId']) { "PASS $label" }
          else { "FAIL ${label}: it is '$(Get-Field $alert 'id')'" }
$actual = Get-Field $raisedBy 'kind'
$lines += if ($actual -ceq 'monitor') { 'PASS alert.raisedBy.kind is monitor' }
          else { "FAIL alert.raisedBy.kind is monitor: it is '$actual'" }
$actual = Get-Field $raisedBy 'name'
$label = "alert.raisedBy.name is $monitorName"
$lines += if ($actual -ceq $monitorName) { "PASS $label" }
          else { "FAIL ${label}: it is '$actual'" }

# 5
. "$root/tests/ScomMcpLabProfile.ps1"
$profileServer = Get-ScomMcpLabProfile $Profile
$hostArguments = @(Get-ScomMcpLabHostArguments $profileServer -EnableWrites:$EnableWrites)
$expectedRoute = if (Test-ScomMcpLabWritesEnabled $hostArguments) { 'scom_update_alert' } else { 'console' }
$actual = Get-Field $update 'runWith'
$lines += if ($actual -ceq $expectedRoute) { "PASS update.runWith is $expectedRoute" }
          else { "FAIL update.runWith should be ${expectedRoute}: it is '$actual'" }
if ($expectedRoute -ceq 'console') {
    $lines += if ((Get-Field $update 'consoleHint') -match 'Operations console') { 'PASS update has console guidance' }
              else { 'FAIL update has no console guidance' }
}
$fields = @(Get-Field $update 'fields' | Where-Object { $null -ne $_ })
$label = "update.fields is exactly the $($expectedFields.Count) change inputs, in order"
$lines += if ($fields.Count -eq $expectedFields.Count -and -not (Compare-Object $fields $expectedFields -SyncWindow 0 -CaseSensitive)) { "PASS $label" }
          else { "FAIL ${label}: it is [$($fields -join ', ')]" }

# 6
foreach ($kind in @(
        @{ name = 'reset'; value = $reset },
        @{ name = 'recalculate'; value = $recalculate },
        @{ name = 'diagnostics'; value = $diagnostics },
        @{ name = 'recoveries'; value = $recoveries },
        @{ name = 'tasks'; value = $tasks }
    )) {
    $label = "$($kind.name) has runWith console and a non-empty consoleHint"
    $runWith = Get-Field $kind.value 'runWith'
    $hint = Get-Field $kind.value 'consoleHint'
    $lines += if ($null -eq $kind.value) { "FAIL ${label}: $($kind.name) is missing" }
              elseif ($runWith -cne 'console') { "FAIL ${label}: runWith is '$runWith'" }
              elseif ($hint -isnot [string] -or [string]::IsNullOrWhiteSpace($hint)) { "FAIL ${label}: consoleHint is missing or empty" }
              else { "PASS $label" }
}

# 7
$resetMonitor = Get-Field $reset 'monitor'
$lines += if ((Get-Field $reset 'available') -eq $true) { 'PASS reset.available is true' }
          else { "FAIL reset.available is true: it is '$(Get-Field $reset 'available')'" }
$actual = Get-Field $reset 'currentState'
$label = "reset.currentState is $monitorState"
$lines += if ($actual -ceq $monitorState) { "PASS $label" }
          else { "FAIL ${label}: it is '$actual'" }
$actual = Get-Field $resetMonitor 'name'
$label = "reset.monitor.name is $monitorName"
$lines += if ($actual -ceq $monitorName) { "PASS $label" }
          else { "FAIL ${label}: it is '$actual'" }
$actual = Get-Field $resetMonitor 'kind'
$lines += if ($actual -ceq 'unit') { 'PASS reset.monitor.kind is unit' }
          else { "FAIL reset.monitor.kind is unit: it is '$actual'" }
$lines += if ((Get-Field $reset 'autoResolve') -eq $true) { 'PASS reset.autoResolve is true' }
          else { "FAIL reset.autoResolve is true: it is '$(Get-Field $reset 'autoResolve')'" }
$stateLastModified = Get-Field $reset 'stateLastModified'
$label = 'reset.stateLastModified is a UTC time ending in Z'
$lines += if (Test-UtcTime $stateLastModified) { "PASS $label" }
          else { "FAIL ${label}: it is '$stateLastModified'" }

# 8
$lines += if ((Get-Field $recalculate 'available') -eq $true) { 'PASS recalculate.available is true' }
          else { "FAIL recalculate.available is true: it is '$(Get-Field $recalculate 'available')'" }

# 9
$row = Find-Row (Get-Field $diagnostics 'items') $ids['diagnosticId']
$label = "diagnostics.items holds $($ids['diagnosticId']) with executeOnState Critical and enabled $($fixture['diagnosticEnabled'])"
$lines += if ($null -eq $row) { "FAIL ${label}: no such row" }
          elseif ((Get-Field $row 'executeOnState') -cne 'Critical') { "FAIL ${label}: executeOnState is '$(Get-Field $row 'executeOnState')'" }
          elseif ((Get-Field $row 'enabled') -isnot [bool] -or (Get-Field $row 'enabled') -ne $fixture['diagnosticEnabled']) { "FAIL ${label}: enabled is '$(Get-Field $row 'enabled')'" }
          else { "PASS $label" }

# 10
$recoveryItems = Get-Field $recoveries 'items'
$row = Find-Row $recoveryItems $ids['resettingRecoveryId']
$label = "recoveries.items holds $($ids['resettingRecoveryId']) with resetsMonitor true, executeOnState Critical and enabled $($fixture['resettingRecoveryEnabled'])"
$lines += if ($null -eq $row) { "FAIL ${label}: no such row" }
          elseif ((Get-Field $row 'resetsMonitor') -ne $true) { "FAIL ${label}: resetsMonitor is '$(Get-Field $row 'resetsMonitor')'" }
          elseif ((Get-Field $row 'executeOnState') -cne 'Critical') { "FAIL ${label}: executeOnState is '$(Get-Field $row 'executeOnState')'" }
          elseif ((Get-Field $row 'enabled') -isnot [bool] -or (Get-Field $row 'enabled') -ne $fixture['resettingRecoveryEnabled']) { "FAIL ${label}: enabled is '$(Get-Field $row 'enabled')'" }
          else { "PASS $label" }
$row = Find-Row $recoveryItems $ids['chainedRecoveryId']
$label = "recoveries.items holds $($ids['chainedRecoveryId']) with afterDiagnostic $($ids['diagnosticId']), no executeOnState and enabled $($fixture['chainedRecoveryEnabled'])"
$lines += if ($null -eq $row) { "FAIL ${label}: no such row" }
          elseif (-not (Test-SameGuid (Get-Field $row 'afterDiagnostic') $ids['diagnosticId'])) { "FAIL ${label}: afterDiagnostic is '$(Get-Field $row 'afterDiagnostic')'" }
          elseif (Test-Has $row 'executeOnState') { "FAIL ${label}: executeOnState is '$(Get-Field $row 'executeOnState')'" }
          elseif ((Get-Field $row 'enabled') -isnot [bool] -or (Get-Field $row 'enabled') -ne $fixture['chainedRecoveryEnabled']) { "FAIL ${label}: enabled is '$(Get-Field $row 'enabled')'" }
          else { "PASS $label" }

# 11
$taskItems = @(Get-Field $tasks 'items' | Where-Object { $null -ne $_ })
$row = Find-Row $taskItems $ids['taskId']
$label = "tasks.items holds $($ids['taskId'])"
$lines += if ($null -eq $row) { "FAIL ${label}: no such row" } else { "PASS $label" }
$hidden = @($taskItems | Where-Object { $hiddenTasks -ccontains (Get-Field $_ 'name') } | ForEach-Object { Get-Field $_ 'name' })
$label = 'tasks.items holds none of the three hidden System.Health tasks'
$lines += if ($hidden.Count -eq 0) { "PASS $label" } else { "FAIL ${label}: it holds $($hidden -join ', ')" }

# 12
foreach ($list in @(
        @{ name = 'diagnostics'; value = $diagnostics },
        @{ name = 'recoveries'; value = $recoveries },
        @{ name = 'tasks'; value = $tasks }
    )) {
    $items = @(Get-Field $list.value 'items' | Where-Object { $null -ne $_ })
    $total = Get-Field $list.value 'total'
    $truncated = Get-Field $list.value 'truncated'
    $label = "$($list.name).truncated is false and its total equals its $($items.Count) items"
    $lines += if ($null -eq $list.value) { "FAIL ${label}: $($list.name) is missing" }
              elseif ($truncated -isnot [bool] -or $truncated) { "FAIL ${label}: truncated is '$truncated'" }
              elseif (-not (Test-Integer $total) -or $total -ne $items.Count) { "FAIL ${label}: total is '$total'" }
              else { "PASS $label" }
}

$lines

if ($lines -like 'FAIL *') { exit 1 }

# --- Save.
& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath $profilePath `
    -ResultPath "$root/specs/011-alert-actions/tests/results/test-alert-actions-happy.json" `
    -Test test-alert-actions-happy -Assertions $lines `
    -Notes @{
        taskTotal         = Get-Field $tasks 'total'
        diagnosticTotal   = Get-Field $diagnostics 'total'
        recoveryTotal     = Get-Field $recoveries 'total'
        stateLastModified = $stateLastModified
    }
exit $LASTEXITCODE
