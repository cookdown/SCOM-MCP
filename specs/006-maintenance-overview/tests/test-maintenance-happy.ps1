#Requires -Version 7
# Story 006 happy-path test: one scom_list_maintenance call through Claude Code, limit 200.
# Contracts: specs/002-mcp-test-harness/contracts/test-scripts.md, specs/006-maintenance-overview/contracts/test-scripts.md
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $Profile
)

$ErrorActionPreference = 'Stop'

# ConvertFrom-Json -DateKind String (used below so times stay strings) exists only from PowerShell 7.5.
if ($PSVersionTable.PSVersion -lt [version]'7.5') {
    "FAIL configuration: PowerShell 7.5 or later is required (ConvertFrom-Json -DateKind); this is $($PSVersionTable.PSVersion)"
    exit 1
}

$root = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
$profilePath = Join-Path $root ".claude/scom-$Profile.json"
$fixturePath = Join-Path $root 'tests/fixtures/local/expected-maintenance.json'
$rerun = 'End the fixture (quickstart step 4, -End), then set it up again (step 0).'

# Property read that never throws: $null when the object or the property is missing.
function Get-Field([object] $Object, [string] $Name) {
    if ($null -eq $Object -or $Object -isnot [System.Management.Automation.PSCustomObject]) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

function ConvertTo-Time([object] $Value) {
    if ($Value -isnot [string] -or [string]::IsNullOrWhiteSpace($Value)) { return $null }
    try { return [DateTimeOffset]::Parse($Value, [Globalization.CultureInfo]::InvariantCulture) }
    catch { return $null }
}

function ConvertTo-Guid([object] $Value) {
    $parsed = [guid]::Empty
    if ($Value -is [string] -and [guid]::TryParse($Value, [ref]$parsed)) { return $parsed }
    return $null
}

# --- Configuration (contract: Shared rules). Written only by the fixture script.
if (-not (Test-Path -LiteralPath $fixturePath -PathType Leaf)) {
    "FAIL configuration: tests/fixtures/local/expected-maintenance.json does not exist. $rerun"
    exit 1
}
try {
    $fixture = Get-Content -Raw -LiteralPath $fixturePath | ConvertFrom-Json -AsHashtable -DateKind String
}
catch {
    'FAIL configuration: tests/fixtures/local/expected-maintenance.json is not valid JSON'
    exit 1
}
if ($null -eq $fixture -or $fixture -isnot [hashtable]) {
    'FAIL configuration: tests/fixtures/local/expected-maintenance.json is not a JSON object'
    exit 1
}
$windowsEnd = ConvertTo-Time $fixture['windowsEndUtc']
if ($null -eq $windowsEnd) {
    "FAIL configuration: windowsEndUtc is missing or not a time. $rerun"
    exit 1
}
if ($windowsEnd -lt [DateTimeOffset]::UtcNow.AddMinutes(15)) {
    "FAIL configuration: the fixture windows end at $($fixture['windowsEndUtc']), less than 15 minutes from now. $rerun"
    exit 1
}
$ids = @{}
foreach ($key in @('recursive.id', 'recursive.hostedObjectId', 'oneLevel.id', 'oneLevel.clearObjectId')) {
    $section, $name = $key.Split('.')
    $entry = $fixture[$section]
    $value = if ($entry -is [hashtable]) { ConvertTo-Guid $entry[$name] } else { $null }
    if ($null -eq $value) {
        "FAIL configuration: $key is missing or not a GUID. $rerun"
        exit 1
    }
    $ids[$key] = $value
}
$expectedComments = $fixture['oneLevel']['comments']
if ($expectedComments -isnot [string] -or $expectedComments.Length -eq 0) {
    "FAIL configuration: oneLevel.comments is missing or empty. $rerun"
    exit 1
}
$expectedEnd = ConvertTo-Time $fixture['oneLevel']['scheduledEndTime']
if ($null -eq $expectedEnd) {
    "FAIL configuration: oneLevel.scheduledEndTime is missing or not a time. $rerun"
    exit 1
}

# --- Run.
$out = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool scom_list_maintenance `
    -Prompt 'Call the scom_list_maintenance tool once with limit set to 200, then report its result.'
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
$objectsProp = if ($result -is [System.Management.Automation.PSCustomObject]) { $result.PSObject.Properties['objects'] } else { $null }
$rows = @(if ($null -ne $objectsProp -and $null -ne $objectsProp.Value) { @($objectsProp.Value) | Where-Object { $null -ne $_ } })

function Find-Rows([guid] $Id) {
    return @($rows | Where-Object { (ConvertTo-Guid (Get-Field $_ 'id')) -eq $Id })
}

$lines = @()

# Exactly one tool call, no MCP error, no error.
$toolCalls = Get-Field $summary 'toolCalls'
$lines += if ($toolCalls -eq 1) { 'PASS exactly 1 call' }
          else { "FAIL exactly 1 call: toolCalls is $toolCalls" }

$mcpErrors = Get-Field $summary 'mcpErrors'
$lines += if ($null -ne $mcpErrors -and $mcpErrors -eq 0) { 'PASS no MCP errors' }
          else { "FAIL no MCP errors: mcpErrors is $mcpErrors" }

$lines += if ($null -eq $result) { 'FAIL no error in the result: the call returned no result' }
          elseif (-not [string]::IsNullOrEmpty([string](Get-Field $result 'error'))) { "FAIL no error in the result: $(Get-Field $result 'error')" }
          elseif ($null -eq $objectsProp) { 'FAIL no error in the result: objects is missing' }
          else { 'PASS no error in the result' }

# truncated false, total equals the row count.
$truncated = Get-Field $result 'truncated'
$lines += if ($truncated -is [bool] -and -not $truncated) { 'PASS truncated is false' }
          else { "FAIL truncated is false: truncated is '$truncated'" }

$total = Get-Field $result 'total'
$lines += if (($total -is [int] -or $total -is [long]) -and $total -eq $rows.Count) { "PASS total equals the number of objects ($($rows.Count))" }
          else { "FAIL total equals the number of objects: total is '$total', objects $($rows.Count)" }

# Every row has an id and either a window or windowFound false.
$bad = @()
for ($i = 0; $i -lt $rows.Count; $i++) {
    $row = $rows[$i]
    $found = Get-Field $row 'windowFound'
    $window = Get-Field $row 'window'
    if ($null -eq (ConvertTo-Guid (Get-Field $row 'id'))) { $bad += "row $($i + 1) has no id" }
    elseif ($found -is [bool] -and $found -and $null -ne $window) { }
    elseif ($found -is [bool] -and -not $found -and $null -eq $window) { }
    else { $bad += "row $($i + 1) has windowFound '$found' and window $(if ($null -eq $window) { 'absent' } else { 'present' })" }
}
$label = 'every row has an id and either a window or windowFound false'
$lines += if ($rows.Count -eq 0) { "FAIL ${label}: no rows" }
          elseif ($bad.Count -gt 0) { "FAIL ${label}: $($bad -join '; ')" }
          else { "PASS $label" }

# The OneLevel computer's window.
$label = 'OneLevel computer has its window with the recorded comment and scheduled end'
$match = Find-Rows $ids['oneLevel.id']
if ($match.Count -ne 1) {
    $lines += "FAIL ${label}: it is in the list $($match.Count) times"
}
else {
    $window = Get-Field $match[0] 'window'
    $comments = Get-Field $window 'comments'
    $end = ConvertTo-Time (Get-Field $window 'scheduledEndTime')
    $lines += if ((Get-Field $match[0] 'windowFound') -ne $true -or $null -eq $window) { "FAIL ${label}: no window" }
              elseif ($comments -cne $expectedComments) { "FAIL ${label}: comments are '$comments'" }
              elseif ($null -eq $end) { "FAIL ${label}: scheduledEndTime is missing or does not parse" }
              elseif ([Math]::Abs(($end - $expectedEnd).TotalSeconds) -gt 1) { "FAIL ${label}: scheduledEndTime is $(Get-Field $window 'scheduledEndTime')" }
              else { "PASS $label" }
}

# The Recursive computer and its hosted object.
foreach ($pair in @(@('recursive.id', 'Recursive computer present'), @('recursive.hostedObjectId', "Recursive computer's hosted object present"))) {
    $count = (Find-Rows $ids[$pair[0]]).Count
    $lines += if ($count -eq 1) { "PASS $($pair[1])" }
              else { "FAIL $($pair[1]): it is in the list $count times" }
}

# The clear object.
$count = (Find-Rows $ids['oneLevel.clearObjectId']).Count
$lines += if ($count -eq 0) { "PASS OneLevel computer's hosted object absent" }
          else { "FAIL OneLevel computer's hosted object absent: it is in the list" }

$lines

if ($lines -like 'FAIL *') { exit 1 }

# --- Save. Window reads equal the rows returned (FR-005).
& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath $profilePath `
    -ResultPath "$root/specs/006-maintenance-overview/tests/results/test-maintenance-happy.json" `
    -Test test-maintenance-happy -Assertions $lines `
    -Notes @{ windowReads = $rows.Count; fixtureFlaggedTotal = $fixture['flaggedTotal'] }
exit $LASTEXITCODE
