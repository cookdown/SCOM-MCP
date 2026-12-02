#Requires -Version 7
# Story 010 happy-path test: one scom_update_alert call through Claude Code that closes the fixture rule alert
# with a comment, an owner, a ticket ID and custom field 1, all unique to the run.
# Contracts: specs/002-mcp-test-harness/contracts/test-scripts.md, specs/010-update-alert/contracts/test-scripts.md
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
$fixturePath = Join-Path $root 'tests/fixtures/local/expected-update-alert.json'

# The run ID: the time the script starts, in UTC.
$runId = [DateTime]::UtcNow.ToString('yyyyMMddHHmmss', [Globalization.CultureInfo]::InvariantCulture)
$closedCode = 255
$comment = "Cookdown update-alert test $runId"
$owner = "Cookdown test $runId"
$ticketId = "UA-$runId"
$customField1 = $runId
$expectedChanged = @('resolutionState', 'owner', 'ticketId', 'customField1')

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

# A UTC instant parsed from text; $null when the text is not a time.
function ConvertTo-UtcTime([object] $Text) {
    if ($Text -isnot [string] -or [string]::IsNullOrWhiteSpace($Text)) { return $null }
    try {
        return [DateTime]::Parse($Text, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal)
    }
    catch {
        return $null
    }
}

# A GUID from text; $null when the text is not one.
function ConvertTo-Guid([object] $Text) {
    $g = [guid]::Empty
    if ($Text -isnot [string] -or -not [guid]::TryParse($Text, [ref]$g)) { return $null }
    return $g
}

# UTC text ending in Z that parses.
function Test-UtcTime([object] $Text) {
    return $Text -is [string] -and $Text.EndsWith('Z', [StringComparison]::Ordinal) -and $null -ne (ConvertTo-UtcTime $Text)
}

function Test-Integer([object] $Value) {
    return $Value -is [int] -or $Value -is [long] -or $Value -is [System.Numerics.BigInteger]
}

# --- Configuration (contract: Configuration), all before starting Claude Code.
if (-not (Test-Path -LiteralPath $fixturePath -PathType Leaf)) {
    'FAIL configuration: tests/fixtures/local/expected-update-alert.json does not exist. See tests/fixtures/README.md#alert-update.'
    exit 1
}
try {
    $fixture = Get-Content -Raw -LiteralPath $fixturePath | ConvertFrom-Json -AsHashtable -DateKind String
}
catch {
    'FAIL configuration: tests/fixtures/local/expected-update-alert.json is not valid JSON'
    exit 1
}
if ($null -eq $fixture -or $fixture -isnot [hashtable]) {
    'FAIL configuration: tests/fixtures/local/expected-update-alert.json is not a JSON object'
    exit 1
}
$alertGuid = ConvertTo-Guid $fixture['ruleAlertId']
if ($null -eq $alertGuid) {
    'FAIL configuration: ruleAlertId is missing or not a GUID'
    exit 1
}
$closedStateName = $fixture['closedStateName']
if ($closedStateName -isnot [string] -or [string]::IsNullOrWhiteSpace($closedStateName)) {
    'FAIL configuration: closedStateName is missing or empty'
    exit 1
}

# The expected identity, from the profile, as story 001's connection test reads it.
if (-not (Test-Path -LiteralPath $profilePath -PathType Leaf)) {
    "FAIL configuration: .claude/scom-$Profile.json does not exist"
    exit 1
}
try {
    $profileJson = Get-Content -Raw -LiteralPath $profilePath | ConvertFrom-Json -AsHashtable
    $server = @($profileJson.mcpServers.Values)[0]
    $username = $server.env.SCOM_USERNAME
}
catch {
    $username = $null
}
if ($username -isnot [string] -or [string]::IsNullOrWhiteSpace($username)) {
    "FAIL configuration: SCOM_USERNAME is missing from .claude/scom-$Profile.json"
    exit 1
}

# --- Run.
$alertId = $alertGuid.ToString('D')
$launch = @{
    Profile = $Profile; HostExecutable = $HostExecutable; ExpectedSha256 = $ExpectedSha256
    WinRmDeployment = $WinRmDeployment; EnableWrites = $EnableWrites; DisableDataWarehouse = $DisableDataWarehouse
}
$out = & "$root/tests/Invoke-McpTest.ps1" @launch -Tool scom_update_alert `
    -Prompt "Call the scom_update_alert tool once with alertId set to $alertId, resolutionState $closedCode, comment `"$comment`", owner `"$owner`", ticketId `"$ticketId`" and customField1 `"$customField1`", then report its result. The user has approved the comment text exactly as given."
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
$alert = Get-Field $result 'alert'
$state = Get-Field $alert 'resolutionState'
$historyEntry = Get-Field $result 'historyEntry'
$changed = @(Get-Field $result 'changed' | Where-Object { $null -ne $_ })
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
$errorText = Get-Field $result 'error'
$label = 'no error and no confirmationNeeded'
$lines += if ($null -eq $result) { "FAIL ${label}: the call returned no result" }
          elseif (-not [string]::IsNullOrEmpty([string]$errorText)) { "FAIL ${label}: error is '$errorText'" }
          elseif (Test-Has $result 'confirmationNeeded') { "FAIL ${label}: confirmationNeeded is present: $(Get-Field (Get-Field $result 'confirmationNeeded') 'message')" }
          elseif ($null -eq $alert) { "FAIL ${label}: alert is missing" }
          else { "PASS $label" }

# 4
$actual = Get-Field $alert 'id'
$label = 'alert.id equals the recorded ruleAlertId'
$lines += if ($null -ne (ConvertTo-Guid $actual) -and (ConvertTo-Guid $actual) -eq $alertGuid) { "PASS $label" }
          else { "FAIL ${label}: it is '$actual'" }

# 5: any order, each exactly once.
$label = "changed holds exactly $($expectedChanged -join ', ')"
$missing = @($expectedChanged | Where-Object { $n = $_; @($changed | Where-Object { $_ -ceq $n }).Count -ne 1 })
$lines += if (-not (Test-Has $result 'changed')) { "FAIL ${label}: changed is missing" }
          elseif ($changed.Count -ne $expectedChanged.Count -or $missing.Count -gt 0) { "FAIL ${label}: it is [$($changed -join ', ')]. If an earlier run passed on this alert, raise a fresh rule alert first." }
          else { "PASS $label" }

# 6
$code = Get-Field $state 'code'
$stateName = Get-Field $state 'name'
$label = "alert.resolutionState is $closedCode '$closedStateName'"
$lines += if (-not (Test-Integer $code) -or $code -ne $closedCode) { "FAIL ${label}: code is '$code'" }
          elseif ($stateName -cne $closedStateName) { "FAIL ${label}: name is '$stateName'" }
          else { "PASS $label" }

# 7: one line per field sent.
foreach ($f in @(
        @{ name = 'owner'; value = $owner },
        @{ name = 'ticketId'; value = $ticketId },
        @{ name = 'customField1'; value = $customField1 }
    )) {
    $actual = Get-Field $alert $f.name
    $label = "alert.$($f.name) equals '$($f.value)'"
    $lines += if ($actual -is [string] -and $actual -ceq $f.value) { "PASS $label" }
              else { "FAIL ${label}: it is '$actual'" }
}

# 8: form only, since SCOM's clock and this machine's may differ.
$actual = Get-Field $alert 'timeResolved'
$label = 'alert.timeResolved is a UTC time ending in Z'
$lines += if (Test-UtcTime $actual) { "PASS $label" }
          elseif ($null -eq $actual) { "FAIL ${label}: timeResolved is missing" }
          else { "FAIL ${label}: it is '$actual'" }

# 9
$actual = Get-Field $historyEntry 'comments'
$label = 'historyEntry.comments equals the comment sent'
$lines += if ($null -eq $historyEntry) { "FAIL ${label}: historyEntry is missing" }
          elseif ($actual -is [string] -and $actual -ceq $comment) { "PASS $label" }
          else { "FAIL ${label}: it is '$actual'" }

# 10: one line per identity field, ignoring case.
foreach ($f in @(
        @{ label = 'alert.lastModifiedBy'; value = (Get-Field $alert 'lastModifiedBy') },
        @{ label = 'alert.resolvedBy'; value = (Get-Field $alert 'resolvedBy') },
        @{ label = 'historyEntry.modifiedBy'; value = (Get-Field $historyEntry 'modifiedBy') }
    )) {
    $label = "$($f.label) matches SCOM_USERNAME ignoring case"
    $lines += if ($f.value -is [string] -and [string]::Equals($f.value, $username, [StringComparison]::OrdinalIgnoreCase)) { "PASS $label" }
              elseif ([string]::IsNullOrEmpty([string]$f.value)) { "FAIL ${label}: it is missing or empty" }
              else { "FAIL ${label}: $($f.value) does not match $username" }
}

$lines

if ($lines -like 'FAIL *') { exit 1 }

# --- Save.
& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath $profilePath `
    -ResultPath "$root/specs/010-update-alert/tests/results/test-update-alert-happy.json" `
    -Test test-update-alert-happy -Assertions $lines `
    -Notes @{
        runId            = $runId
        changed          = $changed
        lastModified     = Get-Field $alert 'lastModified'
        historyEntryTime = Get-Field $historyEntry 'timeModified'
    }
exit $LASTEXITCODE
