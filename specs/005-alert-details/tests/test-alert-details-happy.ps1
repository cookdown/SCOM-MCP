#Requires -Version 7
# Story 005 happy-path test: two scom_get_alert calls through Claude Code, a monitor alert then a rule alert.
# Contracts: specs/002-mcp-test-harness/contracts/test-scripts.md, specs/005-alert-details/contracts/test-scripts.md
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $Profile
)

$ErrorActionPreference = 'Stop'

# ConvertFrom-Json -DateKind String (used below so times stay strings) exists only from PowerShell 7.5.
if ($PSVersionTable.PSVersion -lt [version]'7.5') {
    "FAIL configuration: PowerShell 7.5 or later is required (ConvertFrom-Json -DateKind); this is $($PSVersionTable.PSVersion)"
    exit 1
}

$root = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
$profilePath = Join-Path $root ".claude/scom-$Profile.json"
$fixturePath = Join-Path $root 'tests/fixtures/local/expected-alert-details.json'

# Fixture roles, in call order, with the workflow kind each must report.
$roles = @('monitorAlert', 'ruleAlert')
$roleLabels = @{ monitorAlert = 'monitor alert'; ruleAlert = 'rule alert' }
$roleKinds = @{ monitorAlert = 'monitor'; ruleAlert = 'rule' }
$textKeys = @('workflowName', 'workflowDisplayName', 'managementPackName', 'computer', 'classDisplayName')

# Property read that never throws: $null when the object or the property is missing.
function Get-Field([object] $Object, [string] $Name) {
    if ($null -eq $Object -or $Object -isnot [System.Management.Automation.PSCustomObject]) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

# --- Configuration (contract: Configuration).
if (-not (Test-Path -LiteralPath $fixturePath -PathType Leaf)) {
    'FAIL configuration: tests/fixtures/local/expected-alert-details.json does not exist. See tests/fixtures/README.md#alert-details.'
    exit 1
}
try {
    $fixture = Get-Content -Raw -LiteralPath $fixturePath | ConvertFrom-Json -AsHashtable -DateKind String
}
catch {
    'FAIL configuration: tests/fixtures/local/expected-alert-details.json is not valid JSON'
    exit 1
}
if ($null -eq $fixture -or $fixture -isnot [hashtable]) {
    'FAIL configuration: tests/fixtures/local/expected-alert-details.json is not a JSON object'
    exit 1
}
$expected = @{}
foreach ($role in $roles) {
    $entry = $fixture[$role]
    if ($null -eq $entry) {
        "FAIL configuration: $role is missing"
        exit 1
    }
    if ($entry -isnot [hashtable]) {
        "FAIL configuration: $role is not a JSON object"
        exit 1
    }
    $guid = [guid]::Empty
    if ($entry['id'] -isnot [string] -or -not [guid]::TryParse($entry['id'], [ref]$guid)) {
        "FAIL configuration: $role.id is missing or not a GUID"
        exit 1
    }
    foreach ($key in $textKeys) {
        if ($entry[$key] -isnot [string] -or [string]::IsNullOrWhiteSpace($entry[$key])) {
            "FAIL configuration: $role.$key is missing or empty"
            exit 1
        }
    }
    if ($entry['managementPackSealed'] -isnot [bool]) {
        "FAIL configuration: $role.managementPackSealed is missing or not a JSON boolean"
        exit 1
    }
    $expected[$role] = $entry
    $expected[$role]['guid'] = $guid
}
if ($expected['ruleAlert']['description'] -isnot [string] -or [string]::IsNullOrWhiteSpace($expected['ruleAlert']['description'])) {
    'FAIL configuration: ruleAlert.description is missing or empty'
    exit 1
}
if ($expected['monitorAlert']['guid'] -eq $expected['ruleAlert']['guid']) {
    'FAIL configuration: monitorAlert.id and ruleAlert.id are the same alert'
    exit 1
}

# --- Run.
$monitorId = $expected['monitorAlert']['guid'].ToString('D')
$ruleId = $expected['ruleAlert']['guid'].ToString('D')
$out = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool scom_get_alert `
    -Prompt "Call the scom_get_alert tool with id set to $monitorId, then call it again with id set to $ruleId, then report both results."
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

# --- Assertions (contract: Happy path), from the structured results only.
$results = @(Get-Field $summary 'results')
$lines = @()

# 1
$toolCalls = Get-Field $summary 'toolCalls'
$lines += if ($toolCalls -eq 2) { 'PASS exactly 2 calls' }
          else { "FAIL exactly 2 calls: toolCalls is $toolCalls" }

# 2
$mcpErrors = Get-Field $summary 'mcpErrors'
$lines += if ($null -ne $mcpErrors -and $mcpErrors -eq 0) { 'PASS no MCP errors' }
          else { "FAIL no MCP errors: mcpErrors is $mcpErrors" }

# 3
$bad = @()
for ($i = 0; $i -lt $results.Count; $i++) {
    if ($null -eq $results[$i]) { $bad += "call $($i + 1) returned no result" }
    elseif (-not [string]::IsNullOrEmpty([string](Get-Field $results[$i] 'error'))) { $bad += "call $($i + 1) has error: $(Get-Field $results[$i] 'error')" }
}
$lines += if ($results.Count -eq 0) { 'FAIL no error in either result: no results' }
          elseif ($bad.Count -gt 0) { "FAIL no error in either result: $($bad -join '; ')" }
          else { 'PASS no error in either result' }

# 4: results matched to roles by alert.id, case-insensitively, not by call order.
$alerts = @{}
$counts = @{ monitorAlert = 0; ruleAlert = 0 }
foreach ($r in $results) {
    $a = Get-Field $r 'alert'
    $parsed = [guid]::Empty
    $id = Get-Field $a 'id'
    if ($id -isnot [string] -or -not [guid]::TryParse($id, [ref]$parsed)) { continue }
    foreach ($role in $roles) {
        if ($parsed -eq $expected[$role]['guid']) { $alerts[$role] = $a; $counts[$role]++ }
    }
}
$label = "one result is the monitor alert and the other is the rule alert"
$lines += if ($counts['monitorAlert'] -eq 1 -and $counts['ruleAlert'] -eq 1) { "PASS $label" }
          else { "FAIL ${label}: monitor alert returned $($counts['monitorAlert']) times, rule alert $($counts['ruleAlert']) times" }

foreach ($role in $roles) {
    $who = $roleLabels[$role]
    $e = $expected[$role]
    $a = $alerts[$role]
    $raisedBy = Get-Field $a 'raisedBy'
    $pack = Get-Field $raisedBy 'managementPack'
    $source = Get-Field $a 'source'

    if ($null -eq $a) {
        foreach ($n in 5..11) { $lines += "FAIL ${who}: assertion $n not checked, the alert was not returned" }
        continue
    }

    # 5
    $kind = Get-Field $raisedBy 'kind'
    $lines += if ($kind -ceq $roleKinds[$role]) { "PASS ${who}: raisedBy.kind is $($roleKinds[$role])" }
              else { "FAIL ${who}: raisedBy.kind is $($roleKinds[$role]): it is '$kind'" }

    # 6
    $name = Get-Field $raisedBy 'name'
    $displayName = Get-Field $raisedBy 'displayName'
    $label = "${who}: raisedBy.name and displayName equal the recorded workflow"
    $lines += if ($name -cne $e['workflowName']) { "FAIL ${label}: name is '$name'" }
              elseif ($displayName -cne $e['workflowDisplayName']) { "FAIL ${label}: displayName is '$displayName'" }
              else { "PASS $label" }

    # 7
    $packName = Get-Field $pack 'name'
    $sealed = Get-Field $pack 'sealed'
    $label = "${who}: raisedBy.managementPack name and sealed equal the recorded pack"
    $lines += if ($null -eq $pack) { "FAIL ${label}: managementPack is missing" }
              elseif ($packName -cne $e['managementPackName']) { "FAIL ${label}: name is '$packName'" }
              elseif ($sealed -isnot [bool] -or $sealed -ne $e['managementPackSealed']) { "FAIL ${label}: sealed is '$sealed'" }
              else { "PASS $label" }

    # 8
    $computer = Get-Field $source 'computer'
    $label = "${who}: source.computer equals the recorded computer"
    $lines += if ($computer -ceq $e['computer']) { "PASS $label" }
              else { "FAIL ${label}: it is '$computer'" }

    # 9
    $classDisplayName = Get-Field (Get-Field $source 'class') 'displayName'
    $label = "${who}: source.class.displayName equals the recorded class"
    $lines += if ($classDisplayName -ceq $e['classDisplayName']) { "PASS $label" }
              else { "FAIL ${label}: it is '$classDisplayName'" }

    # 10
    $data = Get-Field (Get-Field $a 'context') 'data'
    $label = "${who}: context.data is non-empty"
    $lines += if ($data -is [string] -and $data.Length -gt 0) { "PASS $label" }
              else { "FAIL ${label}: it is missing or empty" }

    # 11
    $stateName = Get-Field (Get-Field $a 'resolutionState') 'name'
    $label = "${who}: resolutionState.name is present"
    $lines += if ($stateName -is [string] -and $stateName.Length -gt 0) { "PASS $label" }
              else { "FAIL ${label}: it is missing" }
}

# 12 and 13: the rule alert only.
$ruleDescription = Get-Field $alerts['ruleAlert'] 'description'
$label = 'rule alert: description equals the recorded description'
$lines += if ($null -eq $alerts['ruleAlert']) { "FAIL ${label}: the alert was not returned" }
          elseif ($ruleDescription -ceq $expected['ruleAlert']['description']) { "PASS $label" }
          else { "FAIL ${label}: it is '$ruleDescription'" }

$label = 'rule alert: description contains no {n} placeholder'
$lines += if ($ruleDescription -isnot [string]) { "FAIL ${label}: description is missing" }
          elseif ($ruleDescription -match '\{\d+\}') { "FAIL ${label}: it contains '$($Matches[0])'" }
          else { "PASS $label" }

$lines

if ($lines -like 'FAIL *') { exit 1 }

# --- Save.
function Get-ContextNote([string] $Role, [string] $Member) {
    $context = Get-Field $alerts[$Role] 'context'
    if ($Member -eq 'length') { return ([string](Get-Field $context 'data')).Length }
    return Get-Field $context 'truncated'
}
& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath $profilePath `
    -ResultPath "$root/specs/005-alert-details/tests/results/test-alert-details-happy.json" `
    -Test test-alert-details-happy -Assertions $lines `
    -Notes @{
        contextLength    = [ordered]@{ monitorAlert = (Get-ContextNote 'monitorAlert' 'length'); ruleAlert = (Get-ContextNote 'ruleAlert' 'length') }
        contextTruncated = [ordered]@{ monitorAlert = (Get-ContextNote 'monitorAlert' 'truncated'); ruleAlert = (Get-ContextNote 'ruleAlert' 'truncated') }
    }
exit $LASTEXITCODE
