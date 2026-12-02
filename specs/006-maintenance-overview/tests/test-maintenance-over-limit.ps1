#Requires -Version 7
# Story 006 named-failure test: one scom_list_maintenance call through Claude Code with limit 2,
# fewer than the objects in maintenance.
# Contracts: specs/002-mcp-test-harness/contracts/test-scripts.md, specs/006-maintenance-overview/contracts/test-scripts.md
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $Profile
)

$ErrorActionPreference = 'Stop'

# ConvertFrom-Json -DateKind String exists only from PowerShell 7.5.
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

# --- Configuration (contract: Shared rules). The fixture must still be up.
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
foreach ($section in @('recursive', 'oneLevel')) {
    if ($fixture[$section] -isnot [hashtable] -or [string]::IsNullOrEmpty([string]$fixture[$section]['id'])) {
        "FAIL configuration: $section.id is missing. $rerun"
        exit 1
    }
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

# --- Run.
$out = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool scom_list_maintenance `
    -Prompt 'Call the scom_list_maintenance tool once with limit set to 2, then report its result.'
$harnessExit = $LASTEXITCODE
$json = $out -join "`n"
try {
    $summary = $json | ConvertFrom-Json -Depth 50 -DateKind String
}
catch {
    'FAIL harness: the harness output is not JSON'
    exit 1
}
$summary | ConvertTo-Json -Depth 20

if ($harnessExit -ne 0) {
    "FAIL harness: $(Get-Field $summary 'failure')"
    exit 1
}

# --- Assertions (contract: Over limit), from the structured result only.
$results = Get-Field $summary 'results'
$result = if ($null -eq $results) { $null } else { @($results)[0] }
$objectsValue = Get-Field $result 'objects'
$rows = @(if ($null -ne $objectsValue) { @($objectsValue) | Where-Object { $null -ne $_ } })
$lines = @()

$toolCalls = Get-Field $summary 'toolCalls'
$lines += if ($toolCalls -eq 1) { 'PASS exactly 1 call' }
          else { "FAIL exactly 1 call: toolCalls is $toolCalls" }

$mcpErrors = Get-Field $summary 'mcpErrors'
$lines += if ($null -ne $mcpErrors -and $mcpErrors -eq 0) { 'PASS no MCP errors' }
          else { "FAIL no MCP errors: mcpErrors is $mcpErrors" }

$lines += if ($null -eq $result) { 'FAIL no error in the result: the call returned no result' }
          elseif (-not [string]::IsNullOrEmpty([string](Get-Field $result 'error'))) { "FAIL no error in the result: $(Get-Field $result 'error')" }
          else { 'PASS no error in the result' }

$limit = Get-Field $result 'limit'
$lines += if (($limit -is [int] -or $limit -is [long]) -and $limit -eq 2) { 'PASS limit is 2' }
          else { "FAIL limit is 2: limit is '$limit'" }

$lines += if ($null -eq $objectsValue) { 'FAIL exactly 2 objects: objects is missing' }
          elseif ($rows.Count -eq 2) { 'PASS exactly 2 objects' }
          else { "FAIL exactly 2 objects: $($rows.Count) objects" }

$truncated = Get-Field $result 'truncated'
$lines += if ($truncated -is [bool] -and $truncated) { 'PASS truncated is true' }
          else { "FAIL truncated is true: truncated is '$truncated'" }

$total = Get-Field $result 'total'
$lines += if (($total -is [int] -or $total -is [long]) -and $total -ge 3) { "PASS total is at least 3 ($total)" }
          else { "FAIL total is at least 3: total is '$total'" }

$label = "the 2 rows' maintenanceLastModified are present and do not increase"
if ($rows.Count -lt 2) {
    $lines += "FAIL ${label}: fewer than 2 rows"
}
else {
    $first = ConvertTo-Time (Get-Field $rows[0] 'maintenanceLastModified')
    $second = ConvertTo-Time (Get-Field $rows[1] 'maintenanceLastModified')
    $lines += if ($null -eq $first -or $null -eq $second) { "FAIL ${label}: a value is missing or does not parse" }
              elseif ($first -ge $second) { "PASS $label" }
              else { "FAIL ${label}: the first is $(Get-Field $rows[0] 'maintenanceLastModified'), the second $(Get-Field $rows[1] 'maintenanceLastModified')" }
}

$lines

if ($lines -like 'FAIL *') { exit 1 }

# --- Save. Window reads equal the rows returned (FR-005).
& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath $profilePath `
    -ResultPath "$root/specs/006-maintenance-overview/tests/results/test-maintenance-over-limit.json" `
    -Test test-maintenance-over-limit -Assertions $lines `
    -Notes @{ windowReads = $rows.Count; total = $total }
exit $LASTEXITCODE
