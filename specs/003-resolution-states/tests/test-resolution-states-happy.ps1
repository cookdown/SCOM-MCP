#Requires -Version 7
# Story 003 happy-path test: one scom_list_resolution_states call through Claude Code.
# Contracts: specs/002-mcp-test-harness/contracts/test-scripts.md, specs/003-resolution-states/contracts/test-scripts.md
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $Profile
)

$ErrorActionPreference = 'Stop'

$root = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
$profilePath = Join-Path $root ".claude/scom-$Profile.json"
$expectedPath = Join-Path $root 'tests/fixtures/local/expected-resolution-state.json'

$builtIns = [ordered]@{
    0   = 'New'
    247 = 'Awaiting Evidence'
    248 = 'Assigned To Engineering'
    249 = 'Acknowledged'
    250 = 'Scheduled'
    254 = 'Resolved'
    255 = 'Closed'
}

# Expected custom state, from local git-ignored configuration (FR-018), because it differs per lab.
if (-not (Test-Path -LiteralPath $expectedPath)) {
    'FAIL expected state: tests/fixtures/local/expected-resolution-state.json does not exist. See tests/fixtures/README.md for setup or migration from .claude/.'
    exit 1
}
try {
    $expected = Get-Content -Raw -LiteralPath $expectedPath | ConvertFrom-Json -AsHashtable
}
catch {
    'FAIL expected state: tests/fixtures/local/expected-resolution-state.json is not valid JSON'
    exit 1
}
if ($null -eq $expected -or $expected -isnot [hashtable]) {
    'FAIL expected state: tests/fixtures/local/expected-resolution-state.json is not a JSON object'
    exit 1
}
$customCode = $expected['code']
$customName = $expected['name']
if ($null -eq $customCode) {
    'FAIL expected state: code is missing'
    exit 1
}
if ($customCode -isnot [long] -and $customCode -isnot [int]) {
    'FAIL expected state: code is not an integer'
    exit 1
}
$customCode = [int]$customCode
if ($customCode -lt 1 -or $customCode -gt 254 -or $builtIns.Contains($customCode)) {
    "FAIL expected state: code $customCode is not a free custom code (1 to 254, not a built-in code)"
    exit 1
}
if ($customName -isnot [string] -or [string]::IsNullOrWhiteSpace($customName)) {
    'FAIL expected state: name is missing or empty'
    exit 1
}

$out = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool scom_list_resolution_states `
    -Prompt 'Call the scom_list_resolution_states tool once, then report its result.'
$harnessExit = $LASTEXITCODE
$json = $out -join "`n"
$summary = $json | ConvertFrom-Json -Depth 50

# Echo the summary as it is: lab names are not redacted (constitution, "Redaction").
$summary | ConvertTo-Json -Depth 20

if ($harnessExit -ne 0) {
    "FAIL harness: $($summary.failure)"
    exit 1
}

$result = if ($null -eq $summary.results) { $null } else { @($summary.results)[0] }
$rows = @()
if ($null -ne $result -and $null -ne $result.PSObject.Properties['resolutionStates'] -and $null -ne $result.resolutionStates) {
    $rows = @($result.resolutionStates)
}

$lines = @()

$lines += if ($summary.toolCalls -eq 1) { 'PASS exactly 1 call' }
          else { "FAIL exactly 1 call: toolCalls is $($summary.toolCalls)" }

$lines += if ($summary.mcpErrors -eq 0) { 'PASS no MCP errors' }
          else { "FAIL no MCP errors: mcpErrors is $($summary.mcpErrors)" }

$lines += if ($null -eq $result) { 'FAIL no error in the result: the first call returned no result' }
          elseif (-not [string]::IsNullOrEmpty([string]$result.error)) { 'FAIL no error in the result: error is present' }
          elseif ($rows.Count -eq 0) { 'FAIL no error in the result: resolutionStates is missing or empty' }
          else { 'PASS no error in the result' }

# GetEnumerator, not $builtIns[$code]: an int index on an ordered dictionary is a position, not a key.
foreach ($entry in $builtIns.GetEnumerator()) {
    $code = $entry.Key
    $name = $entry.Value
    $label = "built-in $code $name present with isSystem true"
    $match = @($rows | Where-Object { $_.code -eq $code })
    $lines += if ($match.Count -eq 0) { "FAIL ${label}: no row with code $code" }
              elseif ($match.Count -gt 1) { "FAIL ${label}: $($match.Count) rows with code $code" }
              elseif ($match[0].name -cne $name) { "FAIL ${label}: name is '$($match[0].name)'" }
              elseif ($match[0].isSystem -ne $true) { "FAIL ${label}: isSystem is $($match[0].isSystem)" }
              else { "PASS $label" }
}

$label = "custom $customCode present with the configured name and isSystem false"
$match = @($rows | Where-Object { $_.code -eq $customCode })
$lines += if ($match.Count -eq 0) { "FAIL ${label}: no row with code $customCode" }
          elseif ($match.Count -gt 1) { "FAIL ${label}: $($match.Count) rows with code $customCode" }
          elseif ($match[0].name -cne $customName) { "FAIL ${label}: name is '$($match[0].name)', expected '$customName'" }
          elseif ($match[0].isSystem -ne $false) { "FAIL ${label}: isSystem is $($match[0].isSystem)" }
          else { "PASS $label" }

$bad = @($rows | Where-Object { -not $builtIns.Contains([int]$_.code) -and $_.isSystem -ne $false } | ForEach-Object { $_.code })
$lines += if ($rows.Count -eq 0) { 'FAIL every non-built-in row has isSystem false: no rows' }
          elseif ($bad.Count -eq 0) { 'PASS every non-built-in row has isSystem false' }
          else { "FAIL every non-built-in row has isSystem false: codes $($bad -join ', ')" }

$ascending = $rows.Count -gt 0
for ($i = 1; $i -lt $rows.Count; $i++) {
    if (-not ($rows[$i].code -gt $rows[$i - 1].code)) { $ascending = $false; break }
}
$lines += if ($ascending) { 'PASS codes strictly ascending' }
          elseif ($rows.Count -eq 0) { 'FAIL codes strictly ascending: no rows' }
          else { "FAIL codes strictly ascending: code $($rows[$i].code) follows $($rows[$i - 1].code)" }

$lines

if ($lines -like 'FAIL *') { exit 1 }

& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath $profilePath `
    -ResultPath "$root/specs/003-resolution-states/tests/results/test-resolution-states-happy.json" `
    -Test test-resolution-states-happy -Assertions $lines `
    -Notes @{ customCode = $customCode; rowCount = $rows.Count }
exit $LASTEXITCODE
