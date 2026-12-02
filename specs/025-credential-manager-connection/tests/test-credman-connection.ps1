#Requires -Version 7
# Story 025, happy path: the server connects with the account saved in Windows Credential Manager.
# The entry is written from the git-ignored profile and removed afterwards; no SCOM_USERNAME or
# SCOM_PASSWORD reaches Claude Code or the server.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[a-zA-Z0-9_-]+$')]
    [string] $Profile
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/CredentialManagerCheck.ps1"
$root = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent

$run = Invoke-CredentialManagerCheck -Profile $Profile -SecretProfile $Profile -Target 'cookdown-scom-mcp-story025' `
    -Prompt 'Call the scom_test_connection tool once, then report its result.'
$summary = $run.Summary

# Lab names are not redacted (constitution, "Redaction").
$summary | ConvertTo-Json -Depth 20

if ($run.HarnessExitCode -ne 0) {
    "FAIL harness: $($summary.failure)"
    exit 1
}

$lines = @()
$lines += if ($summary.toolCalls -eq 1) { 'PASS exactly 1 call' } else { "FAIL exactly 1 call: toolCalls is $($summary.toolCalls)" }

$identityCheck = 'unverified'
$results = if ($null -eq $summary.results) { @() } else { @($summary.results) }
$r = if ($results.Count -ge 1) { $results[0] } else { $null }
if ($null -eq $r) {
    $lines += 'FAIL connected as the saved account: no structured result'
} else {
    $problems = @()
    $isConnected = Get-ResultField $r 'isConnected'
    $group = Get-ResultField $r 'managementGroup'
    $identity = Get-ResultField $r 'identity'
    if (-not ($isConnected -is [bool] -and $isConnected)) { $problems += 'isConnected is not JSON true' }
    if (-not ($group -is [string] -and $group.Length -gt 0)) { $problems += 'managementGroup is not a non-empty string' }
    if (-not ($identity -is [string])) {
        $problems += 'identity is missing or not a string'
    } else {
        if ($identity -ine $run.AccountB) { $problems += "identity '$identity' is not $($run.AccountB)" }
        if ($identity -ieq $run.AccountA) { $problems += 'identity is the Windows account running the check' }
        # An ordinal match with the stored form cannot be told apart from an echo (story 001's trap).
        $identityCheck = if ($identity -ceq $run.StoredUserName) { 'unverified' } else { 'verified' }
    }
    $lines += if ($problems.Count -eq 0) { 'PASS connected as the saved account' } else { "FAIL connected as the saved account: $($problems -join ', ')" }
}
$lines += if ($summary.mcpErrors -eq 0) { 'PASS no MCP errors' } else { "FAIL no MCP errors: mcpErrors is $($summary.mcpErrors)" }
$lines += "INFO identity check $identityCheck (stored '$($run.StoredUserName)', returned '$(Get-ResultField $r 'identity')')"

$lines

if ($lines -match '^FAIL ') { exit 1 }

& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath (Get-Story025Server $Profile).Path `
    -ResultPath "$root/specs/025-credential-manager-connection/tests/results/test-credman-connection.json" `
    -Test test-credman-connection -Assertions $lines -Notes @{
        windowsAccount = $run.AccountA
        entryTarget = $run.Target
        storedUserName = $run.StoredUserName
        identityCheck = $identityCheck
    }
exit $LASTEXITCODE
