#Requires -Version 7
# Story 008 happy-path test: two scom_get_workflow calls through Claude Code, the fixture monitor then the fixture rule.
# Contracts: specs/002-mcp-test-harness/contracts/test-scripts.md, specs/008-workflow-details/contracts/test-scripts.md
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
$fixturePath = Join-Path $root 'tests/fixtures/local/expected-workflow-details.json'

$CompanyPackName = 'Cookdown.Lab.Knowledge'
$roles = @('monitor', 'rule')
$roleKinds = @{ monitor = 'monitor'; rule = 'rule' }
$textKeys = @{
    monitor = @('name', 'displayName', 'monitorType', 'category', 'managementPackName', 'managementPackVersion', 'targetName', 'parentName', 'productPhrase', 'companyPhrase')
    rule    = @('name', 'displayName', 'category', 'managementPackName', 'managementPackVersion', 'targetName', 'rulePhrase')
}

# Property read that never throws: $null when the object or the property is missing.
function Get-Field([object] $Object, [string] $Name) {
    if ($null -eq $Object -or $Object -isnot [System.Management.Automation.PSCustomObject]) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

function Test-Has([object] $Object, [string] $Name) {
    return $null -ne $Object -and $Object -is [System.Management.Automation.PSCustomObject] -and $null -ne $Object.PSObject.Properties[$Name]
}

# --- Configuration (contract: Configuration).
if (-not (Test-Path -LiteralPath $fixturePath -PathType Leaf)) {
    'FAIL configuration: tests/fixtures/local/expected-workflow-details.json does not exist. See tests/fixtures/README.md#workflow-details.'
    exit 1
}
try {
    $fixture = Get-Content -Raw -LiteralPath $fixturePath | ConvertFrom-Json -AsHashtable -DateKind String
}
catch {
    'FAIL configuration: tests/fixtures/local/expected-workflow-details.json is not valid JSON'
    exit 1
}
if ($null -eq $fixture -or $fixture -isnot [hashtable]) {
    'FAIL configuration: tests/fixtures/local/expected-workflow-details.json is not a JSON object'
    exit 1
}
$expected = @{}
foreach ($role in $roles) {
    $entry = $fixture[$role]
    if ($entry -isnot [hashtable]) {
        "FAIL configuration: $role is missing or not a JSON object"
        exit 1
    }
    $guid = [guid]::Empty
    if ($entry['id'] -isnot [string] -or -not [guid]::TryParse($entry['id'], [ref]$guid)) {
        "FAIL configuration: $role.id is missing or not a GUID"
        exit 1
    }
    foreach ($key in $textKeys[$role]) {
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
$alertGuid = [guid]::Empty
if ($fixture['alertId'] -isnot [string] -or -not [guid]::TryParse($fixture['alertId'], [ref]$alertGuid)) {
    'FAIL configuration: alertId is missing or not a GUID'
    exit 1
}
if ($expected['monitor']['guid'] -eq $expected['rule']['guid']) {
    'FAIL configuration: monitor.id and rule.id are the same workflow'
    exit 1
}

# --- Run.
$monitorId = $expected['monitor']['guid'].ToString('D')
$ruleId = $expected['rule']['guid'].ToString('D')
$out = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool scom_get_workflow `
    -Prompt "Call the scom_get_workflow tool with workflowId set to $monitorId, then call it again with workflowId set to $ruleId, then report both results."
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

# 4: results matched to roles by workflow.id, case-insensitively, not by call order.
$workflows = @{}
$counts = @{ monitor = 0; rule = 0 }
foreach ($r in $results) {
    $w = Get-Field $r 'workflow'
    $parsed = [guid]::Empty
    $id = Get-Field $w 'id'
    if ($id -isnot [string] -or -not [guid]::TryParse($id, [ref]$parsed)) { continue }
    foreach ($role in $roles) {
        if ($parsed -eq $expected[$role]['guid']) { $workflows[$role] = $w; $counts[$role]++ }
    }
}
$label = 'one result is the monitor and the other is the rule'
$lines += if ($counts['monitor'] -eq 1 -and $counts['rule'] -eq 1) { "PASS $label" }
          else { "FAIL ${label}: monitor returned $($counts['monitor']) times, rule $($counts['rule']) times" }

# One knowledge entry matching the expected type, pack, language and phrase, unflagged.
function Test-Article([object[]] $Knowledge, [string] $Type, [string] $PackName, [object] $Sealed, [string] $Phrase) {
    foreach ($k in $Knowledge) {
        $pack = Get-Field $k 'managementPack'
        $text = Get-Field $k 'text'
        if ((Get-Field $k 'type') -cne $Type) { continue }
        if ((Get-Field $pack 'name') -cne $PackName) { continue }
        if ($null -ne $Sealed -and ((Get-Field $pack 'sealed') -isnot [bool] -or (Get-Field $pack 'sealed') -ne $Sealed)) { continue }
        if ((Get-Field $k 'language') -cne 'ENU') { continue }
        if ((Get-Field $k 'truncated') -isnot [bool] -or (Get-Field $k 'truncated')) { continue }
        if ($text -isnot [string] -or -not $text.Contains($Phrase, [StringComparison]::Ordinal)) { continue }
        return $true
    }
    return $false
}

function Format-Knowledge([object[]] $Knowledge) {
    if ($Knowledge.Count -eq 0) { return 'knowledge is empty' }
    return 'knowledge holds ' + (($Knowledge | ForEach-Object {
        $pack = Get-Field $_ 'managementPack'
        "$(Get-Field $_ 'type') $(Get-Field $pack 'name') sealed=$(Get-Field $pack 'sealed') $(Get-Field $_ 'language') truncated=$(Get-Field $_ 'truncated')"
    }) -join '; ')
}

foreach ($role in $roles) {
    $e = $expected[$role]
    $w = $workflows[$role]

    if ($null -eq $w) {
        $numbers = if ($role -eq 'monitor') { @(5..14) } else { @(5..10) + @(15, 16) }
        foreach ($n in $numbers) { $lines += "FAIL ${role}: assertion $n not checked, the workflow was not returned" }
        continue
    }

    $pack = Get-Field $w 'managementPack'
    $knowledge = @(Get-Field $w 'knowledge')

    # 5
    $kind = Get-Field $w 'kind'
    $lines += if ($kind -ceq $roleKinds[$role]) { "PASS ${role}: kind is $($roleKinds[$role])" }
              else { "FAIL ${role}: kind is $($roleKinds[$role]): it is '$kind'" }

    # 6
    $name = Get-Field $w 'name'
    $displayName = Get-Field $w 'displayName'
    $category = Get-Field $w 'category'
    $label = "${role}: name, displayName and category equal the recorded values"
    $lines += if ($name -cne $e['name']) { "FAIL ${label}: name is '$name'" }
              elseif ($displayName -cne $e['displayName']) { "FAIL ${label}: displayName is '$displayName'" }
              elseif ($category -cne $e['category']) { "FAIL ${label}: category is '$category'" }
              else { "PASS $label" }

    # 7
    $packName = Get-Field $pack 'name'
    $packVersion = Get-Field $pack 'version'
    $sealed = Get-Field $pack 'sealed'
    $label = "${role}: managementPack name, version and sealed equal the recorded pack"
    $lines += if ($null -eq $pack) { "FAIL ${label}: managementPack is missing" }
              elseif ($packName -cne $e['managementPackName']) { "FAIL ${label}: name is '$packName'" }
              elseif ($packVersion -cne $e['managementPackVersion']) { "FAIL ${label}: version is '$packVersion'" }
              elseif ($sealed -isnot [bool] -or $sealed -ne $e['managementPackSealed']) { "FAIL ${label}: sealed is '$sealed'" }
              else { "PASS $label" }

    # 8
    $targetName = Get-Field (Get-Field $w 'target') 'name'
    $label = "${role}: target.name equals the recorded target"
    $lines += if ($targetName -ceq $e['targetName']) { "PASS $label" }
              else { "FAIL ${label}: it is '$targetName'" }

    # 9
    $lines += if (-not (Test-Has $w 'unavailable')) { "PASS ${role}: no unavailable" }
              else { "FAIL ${role}: no unavailable: $((Get-Field $w 'unavailable') | ConvertTo-Json -Depth 5 -Compress)" }

    # 10
    $maml = @($knowledge | Where-Object { ([string](Get-Field $_ 'text')).Contains('<maml:', [StringComparison]::Ordinal) })
    $label = "${role}: no knowledge text contains '<maml:'"
    $lines += if (-not (Test-Has $w 'knowledge')) { "FAIL ${label}: knowledge is missing" }
              elseif ($maml.Count -eq 0) { "PASS $label" }
              else { "FAIL ${label}: $($maml.Count) entries do" }

    if ($role -eq 'monitor') {
        # 11
        $monitorType = Get-Field $w 'monitorType'
        $label = "${role}: monitorType equals the recorded value"
        $lines += if ($monitorType -ceq $e['monitorType']) { "PASS $label" }
                  else { "FAIL ${label}: it is '$monitorType'" }

        # 12
        $parentName = Get-Field (Get-Field $w 'parent') 'name'
        $label = "${role}: parent.name equals the recorded parent"
        $lines += if ($parentName -ceq $e['parentName']) { "PASS $label" }
                  else { "FAIL ${label}: it is '$parentName'" }

        # 13
        $label = "${role}: knowledge has the product article from $($e['managementPackName']) with the recorded phrase"
        $lines += if (Test-Article $knowledge 'product' $e['managementPackName'] $null $e['productPhrase']) { "PASS $label" }
                  else { "FAIL ${label}: $(Format-Knowledge $knowledge)" }

        # 14
        $label = "${role}: knowledge has the company article from $CompanyPackName with the recorded phrase"
        $lines += if (Test-Article $knowledge 'company' $CompanyPackName $false $e['companyPhrase']) { "PASS $label" }
                  else { "FAIL ${label}: $(Format-Knowledge $knowledge)" }
    }
    else {
        # 15
        $label = "${role}: no monitorType and no parent"
        $lines += if (Test-Has $w 'monitorType') { "FAIL ${label}: monitorType is '$(Get-Field $w 'monitorType')'" }
                  elseif (Test-Has $w 'parent') { "FAIL ${label}: parent is present" }
                  else { "PASS $label" }

        # 16
        $label = "${role}: knowledge is exactly the company article from $($e['managementPackName']) with the recorded phrase"
        $lines += if ($knowledge.Count -ne 1) { "FAIL ${label}: $(Format-Knowledge $knowledge)" }
                  elseif (Test-Article $knowledge 'company' $e['managementPackName'] $null $e['rulePhrase']) { "PASS $label" }
                  else { "FAIL ${label}: $(Format-Knowledge $knowledge)" }
    }
}

$lines

if ($lines -like 'FAIL *') { exit 1 }

# --- Save.
$textLength = [ordered]@{}
foreach ($role in $roles) {
    foreach ($k in @(Get-Field $workflows[$role] 'knowledge')) {
        $textLength["$role $(Get-Field $k 'type') $(Get-Field (Get-Field $k 'managementPack') 'name')"] = ([string](Get-Field $k 'text')).Length
    }
}
& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath $profilePath `
    -ResultPath "$root/specs/008-workflow-details/tests/results/test-workflow-details-happy.json" `
    -Test test-workflow-details-happy -Assertions $lines `
    -Notes @{
        knowledgeCount    = [ordered]@{ monitor = @(Get-Field $workflows['monitor'] 'knowledge').Count; rule = @(Get-Field $workflows['rule'] 'knowledge').Count }
        textLength        = $textLength
        parentDisplayName = Get-Field (Get-Field $workflows['monitor'] 'parent') 'displayName'
    }
exit $LASTEXITCODE
