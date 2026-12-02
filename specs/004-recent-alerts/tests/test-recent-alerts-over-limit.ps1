#Requires -Version 7
# Story 004 over-limit test: one scom_list_recent_alerts call with limit 2 through Claude Code.
# Contracts: specs/002-mcp-test-harness/contracts/test-scripts.md, specs/004-recent-alerts/contracts/test-scripts.md
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $Profile
)

$ErrorActionPreference = 'Stop'

# ConvertFrom-Json -DateKind String (used below so times stay strings) exists only from PowerShell 7.5.
# #Requires -Version 7 stays as T009 says; this check stops 7.0-7.4 before a binding error is misreported as invalid JSON.
if ($PSVersionTable.PSVersion -lt [version]'7.5') {
    "FAIL configuration: PowerShell 7.5 or later is required (ConvertFrom-Json -DateKind); this is $($PSVersionTable.PSVersion)"
    exit 1
}

$root = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
$profilePath = Join-Path $root ".claude/scom-$Profile.json"
$expectedPath = Join-Path $root 'tests/fixtures/local/expected-recent-alerts.json'

# Story 003's seven built-in codes. A plain hashtable with [int] keys, so $builtIns[$code] is a key lookup.
$builtIns = @{
    0   = 'New'
    247 = 'Awaiting Evidence'
    248 = 'Assigned To Engineering'
    249 = 'Acknowledged'
    250 = 'Scheduled'
    254 = 'Resolved'
    255 = 'Closed'
}

# Fixture roles, in the order a shared GUID is named by (contract: Sanitising).
$roles = @('customState', 'trapOlder', 'trapNewer', 'beforeWindow')

# Property read that never throws: $null when the object or property is missing.
function Get-Field($Object, [string] $Name) {
    if ($null -eq $Object) { return $null }
    if ($Object -is [System.Collections.IDictionary]) {
        if ($Object.Contains($Name)) { return $Object[$Name] }
        return $null
    }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

# Parses a time string as a DateTimeOffset; $null when it is not a string or does not parse.
function ConvertTo-Time($Value) {
    if ($Value -isnot [string]) { return $null }
    try { return [DateTimeOffset]::Parse($Value, [Globalization.CultureInfo]::InvariantCulture) }
    catch { return $null }
}

# Test configuration, from local git-ignored configuration. Never print a fixture GUID.
# -DateKind String keeps since exactly as written in the file, not as a DateTime.
if (-not (Test-Path -LiteralPath $expectedPath)) {
    'FAIL configuration: tests/fixtures/local/expected-recent-alerts.json does not exist. See tests/fixtures/README.md for setup or migration from .claude/.'
    exit 1
}
try {
    $expected = Get-Content -Raw -LiteralPath $expectedPath | ConvertFrom-Json -AsHashtable -DateKind String
}
catch {
    'FAIL configuration: tests/fixtures/local/expected-recent-alerts.json is not valid JSON'
    exit 1
}
if ($null -eq $expected -or $expected -isnot [hashtable]) {
    'FAIL configuration: tests/fixtures/local/expected-recent-alerts.json is not a JSON object'
    exit 1
}
$since = $expected['since']
if ($null -eq $since) {
    'FAIL configuration: since is missing'
    exit 1
}
if ($since -isnot [string] -or -not $since.EndsWith('Z') -or $null -eq (ConvertTo-Time $since)) {
    'FAIL configuration: since is not an ISO 8601 UTC time ending in Z'
    exit 1
}
$alertConfig = $expected['alerts']
if ($null -eq $alertConfig) {
    'FAIL configuration: alerts is missing'
    exit 1
}
if ($alertConfig -isnot [hashtable]) {
    'FAIL configuration: alerts is not a JSON object'
    exit 1
}
$fixture = [ordered]@{}
foreach ($role in $roles) {
    $value = $alertConfig[$role]
    if ($null -eq $value) {
        "FAIL configuration: alerts.$role is missing"
        exit 1
    }
    $guid = [guid]::Empty
    if ($value -isnot [string] -or -not [guid]::TryParse($value, [ref]$guid)) {
        "FAIL configuration: alerts.$role is not a GUID"
        exit 1
    }
    $fixture[$role] = [pscustomobject]@{ Text = $value; Guid = $guid }
}
foreach ($role in $roles[0..2]) {
    if ($fixture['beforeWindow'].Guid -eq $fixture[$role].Guid) {
        "FAIL configuration: alerts.beforeWindow must differ from alerts.$role"
        exit 1
    }
}

$out = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool scom_list_recent_alerts `
    -Prompt "Call the scom_list_recent_alerts tool once with since set to $since and limit set to 2, then report its result."
$harnessExit = $LASTEXITCODE
$json = $out -join "`n"
# -DateKind String: times stay the strings the tool returned, so "ends in Z" and the parse below see them as sent.
try {
    $summary = $json | ConvertFrom-Json -Depth 50 -DateKind String
    # Sanitised copy (contract: Sanitising), made before anything is printed. Never print the raw summary.
    $sanitised = $json | ConvertFrom-Json -Depth 50 -DateKind String
}
catch {
    'FAIL harness: the harness output is not JSON'
    exit 1
}
$otherIds = @{}
foreach ($item in @(Get-Field $sanitised 'results')) {
    if ($null -eq $item) { continue }
    $alertList = Get-Field $item 'alerts'
    if ($null -eq $alertList) { continue }
    foreach ($row in @($alertList)) {
        if ($null -eq $row) { continue }
        if ($null -ne $row.PSObject.Properties['name']) { $row.name = '<alert name>' }
        if ($null -ne $row.PSObject.Properties['source']) { $row.source = '<source>' }
        $idProp = $row.PSObject.Properties['id']
        if ($null -ne $idProp) {
            $label = $null
            $guid = [guid]::Empty
            if ($idProp.Value -is [string] -and [guid]::TryParse($idProp.Value, [ref]$guid)) {
                foreach ($role in $roles) {
                    if ($fixture[$role].Guid -eq $guid) { $label = "<$role>"; break }
                }
            }
            if ($null -eq $label) {
                $key = ([string]$idProp.Value).ToLowerInvariant()
                if (-not $otherIds.ContainsKey($key)) { $otherIds[$key] = "<alert-$($otherIds.Count + 1)>" }
                $label = $otherIds[$key]
            }
            $idProp.Value = $label
        }
        $state = Get-Field $row 'resolutionState'
        if ($null -ne $state -and $null -ne $state.PSObject.Properties['name']) {
            $code = Get-Field $state 'code'
            $isBuiltIn = ($code -is [long] -or $code -is [int]) -and $builtIns.ContainsKey([int]$code)
            if (-not $isBuiltIn) { $state.name = '<custom>' }
        }
    }
}
$sanitised | ConvertTo-Json -Depth 20

if ($harnessExit -ne 0) {
    "FAIL harness: $(Get-Field $summary 'failure')"
    exit 1
}

$results = Get-Field $summary 'results'
$result = if ($null -eq $results) { $null } else { @($results)[0] }
$alerts = @()
$alertsValue = Get-Field $result 'alerts'
if ($null -ne $alertsValue) { $alerts = @($alertsValue) }
$sanitisedResults = Get-Field $sanitised 'results'
$sanitisedResult = if ($null -eq $sanitisedResults) { $null } else { @($sanitisedResults)[0] }
$sanitisedAlerts = @()
$sanitisedAlertsValue = Get-Field $sanitisedResult 'alerts'
if ($null -ne $sanitisedAlertsValue) { $sanitisedAlerts = @($sanitisedAlertsValue) }

$lines = @()

$toolCalls = Get-Field $summary 'toolCalls'
$lines += if ($toolCalls -eq 1) { 'PASS exactly 1 call' }
          else { "FAIL exactly 1 call: toolCalls is $toolCalls" }

$mcpErrors = Get-Field $summary 'mcpErrors'
$lines += if ($mcpErrors -eq 0 -and $null -ne $mcpErrors) { 'PASS no MCP errors' }
          else { "FAIL no MCP errors: mcpErrors is $mcpErrors" }

$lines += if ($null -eq $result) { 'FAIL no error in the result: the first call returned no result' }
          elseif (-not [string]::IsNullOrEmpty([string](Get-Field $result 'error'))) { 'FAIL no error in the result: error is present' }
          else { 'PASS no error in the result' }

$limit = Get-Field $result 'limit'
$lines += if (($limit -is [long] -or $limit -is [int]) -and $limit -eq 2) { 'PASS limit is 2' }
          elseif ($null -eq $limit) { 'FAIL limit is 2: limit is missing' }
          else { "FAIL limit is 2: limit is $limit" }

$lines += if ($null -eq $alertsValue) { 'FAIL exactly 2 alerts: alerts is missing' }
          elseif ($alerts.Count -eq 2) { 'PASS exactly 2 alerts' }
          else { "FAIL exactly 2 alerts: $($alerts.Count) alerts" }

$truncated = Get-Field $result 'truncated'
$lines += if ($truncated -is [bool] -and $truncated) { 'PASS truncated is true' }
          elseif ($null -eq $truncated) { 'FAIL truncated is true: truncated is missing' }
          elseif ($truncated -isnot [bool]) { "FAIL truncated is true: truncated is '$truncated', not a boolean" }
          else { "FAIL truncated is true: truncated is $truncated" }

$label = "first alert's timeRaised is at or after the second's"
if ($alerts.Count -lt 2) {
    $lines += "FAIL ${label}: fewer than 2 alerts"
}
else {
    $first = ConvertTo-Time (Get-Field $alerts[0] 'timeRaised')
    $second = ConvertTo-Time (Get-Field $alerts[1] 'timeRaised')
    $lines += if ($null -eq $first) { "FAIL ${label}: the first alert's timeRaised is missing or does not parse" }
              elseif ($null -eq $second) { "FAIL ${label}: the second alert's timeRaised is missing or does not parse" }
              elseif ($first -ge $second) { "PASS $label" }
              else { "FAIL ${label}: the first is $(Get-Field $alerts[0] 'timeRaised'), the second $(Get-Field $alerts[1] 'timeRaised')" }
}

$lines

if ($lines -like 'FAIL *') { exit 1 }

# Fixture leak check (contract: Sanitising): the sanitised summary and the assertion lines are what is saved.
$text = (@{ summary = $sanitised; assertions = $lines } | ConvertTo-Json -Depth 20)
foreach ($role in $roles) {
    foreach ($value in @($fixture[$role].Text, $fixture[$role].Guid.ToString('D'))) {
        $escaped = ($value | ConvertTo-Json -Compress)
        $escaped = $escaped.Substring(1, $escaped.Length - 2)
        if ($text.IndexOf($value, [StringComparison]::OrdinalIgnoreCase) -ge 0 -or
            $text.IndexOf($escaped, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
            'FAIL fixture value would be committed'
            exit 1
        }
    }
}

$rolesReturned = @($sanitisedAlerts | ForEach-Object { [string](Get-Field $_ 'id') })

& "$root/tests/Save-McpTestResult.ps1" -Summary $sanitised -ProfilePath $profilePath `
    -ResultPath "$root/specs/004-recent-alerts/tests/results/test-recent-alerts-over-limit.json" `
    -Test test-recent-alerts-over-limit -Assertions $lines `
    -Notes @{ rolesReturned = $rolesReturned }
exit $LASTEXITCODE
