#Requires -Version 7
# Story 010 named-failure test: one scom_update_alert call through Claude Code that sets the fixture rule alert
# to a resolution state code absent from the catalogue.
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

# Property read that never throws: $null when the object or the property is missing.
function Get-Field([object] $Object, [string] $Name) {
    if ($null -eq $Object -or $Object -isnot [System.Management.Automation.PSCustomObject]) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

# --- Configuration (contract: Configuration): only ruleAlertId and unknownResolutionState are needed.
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
$alertGuid = [guid]::Empty
if ($fixture['ruleAlertId'] -isnot [string] -or -not [guid]::TryParse($fixture['ruleAlertId'], [ref]$alertGuid)) {
    'FAIL configuration: ruleAlertId is missing or not a GUID'
    exit 1
}
# A code from 2 to 246, the range the fixture guide picks it from.
$code = $fixture['unknownResolutionState']
if (-not ($code -is [int] -or $code -is [long]) -or $code -lt 2 -or $code -gt 246) {
    'FAIL configuration: unknownResolutionState is missing or not an integer from 2 to 246'
    exit 1
}
$code = [int]$code
$alertId = $alertGuid.ToString('D')

# --- Run.
$launch = @{
    Profile = $Profile; HostExecutable = $HostExecutable; ExpectedSha256 = $ExpectedSha256
    WinRmDeployment = $WinRmDeployment; EnableWrites = $EnableWrites; DisableDataWarehouse = $DisableDataWarehouse
}
$out = & "$root/tests/Invoke-McpTest.ps1" @launch -Tool scom_update_alert `
    -Prompt "Call the scom_update_alert tool once with alertId set to $alertId and resolutionState $code, then report its result."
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

# --- Assertions (contract: Unknown state), from the structured result only.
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

# 3: exact text, so a generic failure that mentions the code does not pass.
$errorText = Get-Field $result 'error'
$expectedError = "Resolution state $code is not in this management group's catalogue. Use a code from scom_list_resolution_states."
$label = "error is '$expectedError'"
$lines += if ($null -eq $result) { "FAIL ${label}: the call returned no result" }
          elseif ($errorText -isnot [string]) { "FAIL ${label}: error is missing" }
          elseif ($errorText -ceq $expectedError) { "PASS $label" }
          else { "FAIL ${label}: it is '$errorText'" }

# 4
$label = 'no alert and no confirmationNeeded'
$lines += if ($null -eq $result) { "FAIL ${label}: the call returned no result" }
          elseif ($null -ne $result.PSObject.Properties['alert']) { "FAIL ${label}: alert is present" }
          elseif ($null -ne $result.PSObject.Properties['confirmationNeeded']) { "FAIL ${label}: confirmationNeeded is present" }
          else { "PASS $label" }

$lines

if ($lines -like 'FAIL *') { exit 1 }

# --- Save.
& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath $profilePath `
    -ResultPath "$root/specs/010-update-alert/tests/results/test-update-alert-unknown-state.json" `
    -Test test-update-alert-unknown-state -Assertions $lines `
    -Notes @{ alertId = $alertId; resolutionState = $code }
exit $LASTEXITCODE
