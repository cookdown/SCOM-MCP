#Requires -Version 7
# Story 003, named failure path: two scom_list_resolution_states calls with a wrong password, in one session.
# Contracts: specs/002-mcp-test-harness/contracts/test-scripts.md, specs/003-resolution-states/contracts/test-scripts.md
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $Profile
)

$root = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
$profilePath = "$root/.claude/scom-$Profile.json"

$json = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool scom_list_resolution_states `
    -Prompt 'Call the scom_list_resolution_states tool twice, one call after the other (not in parallel), then report both results.'
$harnessExitCode = $LASTEXITCODE
$json = $json -join "`n"
$summary = $json | ConvertFrom-Json -Depth 50

# Failed calls carry no names, so the summary is printed as it is.
$summary | ConvertTo-Json -Depth 20

if ($harnessExitCode -ne 0) {
    "FAIL harness: $($summary.failure)"
    exit 1
}

$lines = @()

$lines += if ($summary.toolCalls -eq 2) { 'PASS exactly 2 calls' } else { "FAIL exactly 2 calls: toolCalls is $($summary.toolCalls)" }

$results = if ($null -eq $summary.results) { @() } else { @($summary.results) }
foreach ($n in 1, 2) {
    $name = "call $n has an error and no resolutionStates"
    if ($results.Count -lt $n) { $lines += "FAIL ${name}: no result for call $n"; continue }
    $r = $results[$n - 1]
    if ($null -eq $r) { $lines += "FAIL ${name}: the call returned an MCP error"; continue }
    $problems = @()
    if ([string]::IsNullOrWhiteSpace([string]$r.error)) { $problems += 'error is empty' }
    $states = $r.PSObject.Properties['resolutionStates']
    if ($null -ne $states -and $null -ne $states.Value) { $problems += 'resolutionStates is present' }
    $lines += if ($problems.Count -eq 0) { "PASS $name" } else { "FAIL ${name}: $($problems -join ', ')" }
}

$lines += if ($summary.mcpErrors -eq 0) { 'PASS no MCP errors' } else { "FAIL no MCP errors: mcpErrors is $($summary.mcpErrors)" }

$lines

if ($lines -match '^FAIL ') { exit 1 }

& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath $profilePath `
    -ResultPath "$root/specs/003-resolution-states/tests/results/test-resolution-states-wrong-password.json" `
    -Test test-resolution-states-wrong-password -Assertions $lines -Notes @{}
exit $LASTEXITCODE
