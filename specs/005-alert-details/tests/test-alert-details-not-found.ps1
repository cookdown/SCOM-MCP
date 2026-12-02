#Requires -Version 7
# Story 005 named-failure test: one scom_get_alert call through Claude Code with a GUID that is no alert.
# Contracts: specs/002-mcp-test-harness/contracts/test-scripts.md, specs/005-alert-details/contracts/test-scripts.md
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

# A fixed, well-formed GUID that is no alert in any lab (contract: Scripts).
$missingId = '5f0c3a2e-7d41-4b8e-9c6a-0e5a1d2b3c4f'

# Property read that never throws: $null when the object or the property is missing.
function Get-Field([object] $Object, [string] $Name) {
    if ($null -eq $Object -or $Object -isnot [System.Management.Automation.PSCustomObject]) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

# --- Run.
$out = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool scom_get_alert `
    -Prompt "Call the scom_get_alert tool once with id set to $missingId, then report its result."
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

# 4
$label = 'error contains the fixed GUID'
$lines += if ($errorText -isnot [string]) { "FAIL ${label}: error is missing" }
          elseif ($errorText.IndexOf($missingId, [StringComparison]::OrdinalIgnoreCase) -ge 0) { "PASS $label" }
          else { "FAIL ${label}: error is '$errorText'" }

# 5
$lines += if ($null -eq $result) { 'FAIL no alert: the call returned no result' }
          elseif ($null -eq $result.PSObject.Properties['alert']) { 'PASS no alert' }
          else { 'FAIL no alert: alert is present' }

$lines

if ($lines -like 'FAIL *') { exit 1 }

# --- Save.
& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath $profilePath `
    -ResultPath "$root/specs/005-alert-details/tests/results/test-alert-details-not-found.json" `
    -Test test-alert-details-not-found -Assertions $lines `
    -Notes @{ id = $missingId }
exit $LASTEXITCODE
