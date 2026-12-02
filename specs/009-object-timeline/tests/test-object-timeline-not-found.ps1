#Requires -Version 7
# Story 009 named-failure test: one scom_get_timeline call through Claude Code with story 005's monitor alert ID
# as objectId, which is an alert and not an object.
# Contracts: specs/002-mcp-test-harness/contracts/test-scripts.md, specs/009-object-timeline/contracts/test-scripts.md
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
$fixturePath = Join-Path $root 'tests/fixtures/local/expected-object-timeline.json'

# Property read that never throws: $null when the object or the property is missing.
function Get-Field([object] $Object, [string] $Name) {
    if ($null -eq $Object -or $Object -isnot [System.Management.Automation.PSCustomObject]) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

# --- Configuration (contract: Configuration): only notFoundAlertId is needed.
if (-not (Test-Path -LiteralPath $fixturePath -PathType Leaf)) {
    'FAIL configuration: tests/fixtures/local/expected-object-timeline.json does not exist. See tests/fixtures/README.md#object-timeline.'
    exit 1
}
try {
    $fixture = Get-Content -Raw -LiteralPath $fixturePath | ConvertFrom-Json -AsHashtable -DateKind String
}
catch {
    'FAIL configuration: tests/fixtures/local/expected-object-timeline.json is not valid JSON'
    exit 1
}
$alertGuid = [guid]::Empty
if ($null -eq $fixture -or $fixture -isnot [hashtable] -or $fixture['notFoundAlertId'] -isnot [string] -or -not [guid]::TryParse($fixture['notFoundAlertId'], [ref]$alertGuid)) {
    'FAIL configuration: notFoundAlertId is missing or not a GUID'
    exit 1
}
$alertId = $alertGuid.ToString('D')

# --- Run.
$out = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool scom_get_timeline `
    -Prompt "Call the scom_get_timeline tool once with objectId set to $alertId, then report its result."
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

# --- Assertions (contract: Not found), from the structured result only.
$results = Get-Field $summary 'results'
$result = if ($null -eq $results) { $null } else { @($results)[0] }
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
$lines += if ($null -eq $result) { 'FAIL error is present and non-empty: the call returned no result' }
          elseif ($errorText -is [string] -and $errorText.Length -gt 0) { 'PASS error is present and non-empty' }
          else { 'FAIL error is present and non-empty: error is missing or empty' }

# 4: exact text, so a generic failure that mentions the ID does not pass (FR-009).
$expectedError = "No object has ID $alertId."
$label = "error is '$expectedError'"
$lines += if ($errorText -isnot [string]) { "FAIL ${label}: error is missing" }
          elseif ($errorText -ceq $expectedError) { "PASS $label" }
          else { "FAIL ${label}: it is '$errorText'" }

# 5
$lines += if ($null -eq $result) { 'FAIL no timeline: the call returned no result' }
          elseif ($null -eq $result.PSObject.Properties['timeline']) { 'PASS no timeline' }
          else { 'FAIL no timeline: timeline is present' }

$lines

if ($lines -like 'FAIL *') { exit 1 }

# --- Save.
& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath $profilePath `
    -ResultPath "$root/specs/009-object-timeline/tests/results/test-object-timeline-not-found.json" `
    -Test test-object-timeline-not-found -Assertions $lines `
    -Notes @{ objectId = $alertId }
exit $LASTEXITCODE
