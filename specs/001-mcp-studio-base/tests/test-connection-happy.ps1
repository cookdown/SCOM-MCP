#Requires -Version 7
# Story 001 happy-path test: one scom_test_connection call through Claude Code.
# Contract: specs/002-mcp-test-harness/contracts/test-scripts.md
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $Profile
)

$ErrorActionPreference = 'Stop'

$root = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
$profilePath = Join-Path $root ".claude/scom-$Profile.json"

$out = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool scom_test_connection -Prompt 'Call the scom_test_connection tool once, then report its result.'
$harnessExit = $LASTEXITCODE
$json = $out -join "`n"
$summary = $json | ConvertFrom-Json -Depth 50

# Echo the summary as it is: lab names are not redacted (constitution, "Redaction").
$summary | ConvertTo-Json -Depth 20

if ($harnessExit -ne 0) {
    "FAIL harness: $($summary.failure)"
    exit 1
}

$server = @((Get-Content -Raw -LiteralPath $profilePath | ConvertFrom-Json -AsHashtable).mcpServers.Values)[0]
$username = $server.env.SCOM_USERNAME
$current = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name

$result = @($summary.results)[0]
$identity = $result.identity

$lines = @()

$lines += if ($summary.toolCalls -eq 1) { 'PASS exactly 1 call' }
          else { "FAIL exactly 1 call: toolCalls is $($summary.toolCalls)" }

$lines += if ($result.isConnected -eq $true) { 'PASS isConnected is true' }
          elseif ($null -eq $result) { 'FAIL isConnected is true: the first call returned no result' }
          else { "FAIL isConnected is true: isConnected is $($result.isConnected)" }

$lines += if (-not [string]::IsNullOrEmpty($result.managementGroup)) { 'PASS managementGroup is non-empty' }
          else { 'FAIL managementGroup is non-empty: managementGroup is empty' }

$lines += if ($identity -ne $current) { 'PASS identity is not the account running the test' }
          else { "FAIL identity is not the account running the test: identity $identity is the account running the test" }

$lines += if ($identity -eq $username) { 'PASS identity matches SCOM_USERNAME ignoring case' }
          elseif ([string]::IsNullOrEmpty($identity)) { 'FAIL identity matches SCOM_USERNAME ignoring case: identity is empty' }
          else { "FAIL identity matches SCOM_USERNAME ignoring case: identity $identity does not match $username" }

$caseDiffered = $identity -cne $username
$lines += if ($caseDiffered) { 'PASS identity case differs from SCOM_USERNAME' }
          else { 'UNVERIFIED identity case differs from SCOM_USERNAME: SCOM returned the typed value exactly, so it cannot be told apart from an echo' }

$lines

if ($lines -like 'FAIL *') { exit 1 }

& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath $profilePath `
    -ResultPath "$root/specs/001-mcp-studio-base/tests/results/test-connection-happy.json" `
    -Test test-connection-happy -Assertions $lines -Notes @{ identityCaseDiffered = $caseDiffered }
exit $LASTEXITCODE
