#Requires -Version 7
# Story 025, named failure: the saved entry holds a wrong password. Two calls in one session must
# each fail with SCOM's reason, report no identity, and never fall back to another account.
# Each call is one failed sign-in for the lab account: mind the lab's lockout threshold.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[a-zA-Z0-9_-]+$')]
    [string] $Profile,

    [ValidatePattern('^[a-zA-Z0-9_-]+$')]
    [string] $WrongPasswordProfile = 'lab-wrong-password'
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/CredentialManagerCheck.ps1"
$root = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent

$run = Invoke-CredentialManagerCheck -Profile $Profile -SecretProfile $WrongPasswordProfile -Target 'cookdown-scom-mcp-story025-wrong' `
    -Prompt 'Call the scom_test_connection tool twice, one call after the other (not in parallel), then report both results.'
$summary = $run.Summary

$summary | ConvertTo-Json -Depth 20

if ($run.HarnessExitCode -ne 0) {
    "FAIL harness: $($summary.failure)"
    exit 1
}

$lines = @()
$lines += if ($summary.toolCalls -eq 2) { 'PASS exactly 2 calls' } else { "FAIL exactly 2 calls: toolCalls is $($summary.toolCalls)" }

$results = if ($null -eq $summary.results) { @() } else { @($summary.results) }
foreach ($n in 1, 2) {
    $name = "call $n not connected, with an error and no identity"
    if ($results.Count -lt $n) { $lines += "FAIL ${name}: no result for call $n"; continue }
    $r = $results[$n - 1]
    if ($null -eq $r) { $lines += "FAIL ${name}: the call returned an MCP error"; continue }
    $problems = @()
    $isConnected = Get-ResultField $r 'isConnected'
    $errorText = Get-ResultField $r 'error'
    if (-not ($isConnected -is [bool] -and -not $isConnected)) { $problems += 'isConnected is not JSON false' }
    if (-not ($errorText -is [string] -and $errorText.Trim().Length -gt 0)) { $problems += 'error is missing or empty' }
    if ($r.PSObject.Properties['identity']) { $problems += "identity is present ('$(Get-ResultField $r 'identity')')" }
    $lines += if ($problems.Count -eq 0) { "PASS $name" } else { "FAIL ${name}: $($problems -join ', ')" }
}
$lines += if ($summary.mcpErrors -eq 0) { 'PASS no MCP errors' } else { "FAIL no MCP errors: mcpErrors is $($summary.mcpErrors)" }

$lines

if ($lines -match '^FAIL ') { exit 1 }

# The leak check runs against the profile whose password was saved in the entry.
& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath $run.SecretPath `
    -ResultPath "$root/specs/025-credential-manager-connection/tests/results/test-credman-wrong-password.json" `
    -Test test-credman-wrong-password -Assertions $lines -Notes @{
        windowsAccount = $run.AccountA
        entryTarget = $run.Target
        storedUserName = $run.StoredUserName
    }
exit $LASTEXITCODE
