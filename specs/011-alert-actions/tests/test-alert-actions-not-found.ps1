#Requires -Version 7
# Story 011 named-failure test: one scom_get_alert_actions call through Claude Code with story 007's object ID,
# which is an object and not an alert (the spec's likely mistake).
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
$fixturePath = Join-Path $root 'tests/fixtures/local/expected-object-details.json'

# Property read that never throws: $null when the object or the property is missing.
function Get-Field([object] $Object, [string] $Name) {
    if ($null -eq $Object -or $Object -isnot [System.Management.Automation.PSCustomObject]) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

# --- Configuration (contract: Configuration): only story 007's objectId is needed.
if (-not (Test-Path -LiteralPath $fixturePath -PathType Leaf)) {
    'FAIL configuration: tests/fixtures/local/expected-object-details.json does not exist. See tests/fixtures/README.md#object-details.'
    exit 1
}
try {
    $fixture = Get-Content -Raw -LiteralPath $fixturePath | ConvertFrom-Json -AsHashtable -DateKind String
}
catch {
    'FAIL configuration: tests/fixtures/local/expected-object-details.json is not valid JSON'
    exit 1
}
$objectGuid = [guid]::Empty
if ($null -eq $fixture -or $fixture -isnot [hashtable] -or $fixture['objectId'] -isnot [string] -or -not [guid]::TryParse($fixture['objectId'], [ref]$objectGuid)) {
    'FAIL configuration: objectId is missing or not a GUID'
    exit 1
}
$objectId = $objectGuid.ToString('D')

# --- Run.
$launch = @{
    Profile = $Profile; HostExecutable = $HostExecutable; ExpectedSha256 = $ExpectedSha256
    WinRmDeployment = $WinRmDeployment; EnableWrites = $EnableWrites; DisableDataWarehouse = $DisableDataWarehouse
}
$out = & "$root/tests/Invoke-McpTest.ps1" @launch -Tool scom_get_alert_actions `
    -Prompt "Call scom_get_alert_actions once with alertId set to $objectId, then report its result."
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

# 3: exact text, so a generic failure that happens to mention the GUID does not pass.
$errorText = Get-Field $result 'error'
$expectedError = "No alert has ID $objectId."
$label = "error is '$expectedError'"
$lines += if ($null -eq $result) { "FAIL ${label}: the call returned no result" }
          elseif ($errorText -isnot [string]) { "FAIL ${label}: error is missing" }
          elseif ($errorText -ceq $expectedError) { "PASS $label" }
          else { "FAIL ${label}: it is '$errorText'" }

# 4
$lines += if ($null -eq $result) { 'FAIL no actions: the call returned no result' }
          elseif ($null -eq $result.PSObject.Properties['actions']) { 'PASS no actions' }
          else { 'FAIL no actions: actions is present' }

$lines

if ($lines -like 'FAIL *') { exit 1 }

# --- Save.
& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath $profilePath `
    -ResultPath "$root/specs/011-alert-actions/tests/results/test-alert-actions-not-found.json" `
    -Test test-alert-actions-not-found -Assertions $lines `
    -Notes @{ objectId = $objectId }
exit $LASTEXITCODE
