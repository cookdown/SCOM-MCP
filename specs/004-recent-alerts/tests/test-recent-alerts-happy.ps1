#Requires -Version 7
# Story 004 happy-path test: one scom_list_recent_alerts call through Claude Code, limit 200.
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
$alertsPath = Join-Path $root 'tests/fixtures/local/expected-recent-alerts.json'
$expectedPath = Join-Path $root 'tests/fixtures/local/expected-resolution-state.json'

# Story 003's seven built-in states. A plain hashtable with [int] keys, so $builtIns[$code] is a
# key lookup (an int index on an ordered dictionary is a position). Cast a JSON code to [int] first.
$builtIns = @{
    0   = 'New'
    247 = 'Awaiting Evidence'
    248 = 'Assigned To Engineering'
    249 = 'Acknowledged'
    250 = 'Scheduled'
    254 = 'Resolved'
    255 = 'Closed'
}

# Fixture roles, in the order a shared GUID takes its placeholder (contract: Sanitising).
$roles = @('customState', 'trapOlder', 'trapNewer', 'beforeWindow')
$roleLabels = @{
    customState  = 'custom-state'
    trapOlder    = 'trap older'
    trapNewer    = 'trap newer'
    beforeWindow = 'before-window'
}

# Times are compared as DateTimeOffset values, never as text. $null when the value does not parse.
function ConvertTo-Time([object] $Value) {
    if ($Value -isnot [string] -or [string]::IsNullOrWhiteSpace($Value)) { return $null }
    try { return [DateTimeOffset]::Parse($Value, [Globalization.CultureInfo]::InvariantCulture) }
    catch { return $null }
}

# Property read that never throws: $null when the object or the property is missing.
function Get-Field([object] $Object, [string] $Name) {
    if ($null -eq $Object -or $Object -isnot [System.Management.Automation.PSCustomObject]) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

function Test-IsInteger([object] $Value) {
    return ($Value -is [int] -or $Value -is [long])
}

# --- Configuration (research R8). Never print a fixture GUID or the custom name.

# -DateKind String keeps since exactly as written in the file.
if (-not (Test-Path -LiteralPath $alertsPath -PathType Leaf)) {
    'FAIL configuration: tests/fixtures/local/expected-recent-alerts.json does not exist. See tests/fixtures/README.md for setup or migration from .claude/.'
    exit 1
}
try {
    $fixture = Get-Content -Raw -LiteralPath $alertsPath | ConvertFrom-Json -AsHashtable -DateKind String
}
catch {
    'FAIL configuration: tests/fixtures/local/expected-recent-alerts.json is not valid JSON'
    exit 1
}
if ($null -eq $fixture -or $fixture -isnot [hashtable]) {
    'FAIL configuration: tests/fixtures/local/expected-recent-alerts.json is not a JSON object'
    exit 1
}
$since = $fixture['since']
if ($null -eq $since) {
    'FAIL configuration: since is missing'
    exit 1
}
if ($since -isnot [string] -or -not $since.EndsWith('Z')) {
    'FAIL configuration: since is not a string ending in Z'
    exit 1
}
$sinceTime = ConvertTo-Time $since
if ($null -eq $sinceTime) {
    'FAIL configuration: since does not parse as a time'
    exit 1
}
$fixtureAlerts = $fixture['alerts']
if ($null -eq $fixtureAlerts) {
    'FAIL configuration: alerts is missing'
    exit 1
}
if ($fixtureAlerts -isnot [hashtable]) {
    'FAIL configuration: alerts is not a JSON object'
    exit 1
}
$guids = @{}
foreach ($role in $roles) {
    $value = $fixtureAlerts[$role]
    if ($null -eq $value) {
        "FAIL configuration: alerts.$role is missing"
        exit 1
    }
    $parsed = [guid]::Empty
    if ($value -isnot [string] -or -not [guid]::TryParse($value, [ref]$parsed)) {
        "FAIL configuration: alerts.$role is not a GUID"
        exit 1
    }
    $guids[$role] = $parsed
}
foreach ($role in @('customState', 'trapOlder', 'trapNewer')) {
    if ($guids['beforeWindow'] -eq $guids[$role]) {
        "FAIL configuration: alerts.beforeWindow is the same alert as alerts.$role"
        exit 1
    }
}

# Expected custom state, story 003's file and checks (its FR-018). Never print the name.
if (-not (Test-Path -LiteralPath $expectedPath -PathType Leaf)) {
    'FAIL configuration: tests/fixtures/local/expected-resolution-state.json does not exist. See tests/fixtures/README.md for setup or migration from .claude/.'
    exit 1
}
try {
    $expected = Get-Content -Raw -LiteralPath $expectedPath | ConvertFrom-Json -AsHashtable -DateKind String
}
catch {
    'FAIL configuration: tests/fixtures/local/expected-resolution-state.json is not valid JSON'
    exit 1
}
if ($null -eq $expected -or $expected -isnot [hashtable]) {
    'FAIL configuration: tests/fixtures/local/expected-resolution-state.json is not a JSON object'
    exit 1
}
$customCode = $expected['code']
$customName = $expected['name']
if ($null -eq $customCode) {
    'FAIL configuration: code is missing'
    exit 1
}
if (-not (Test-IsInteger $customCode)) {
    'FAIL configuration: code is not an integer'
    exit 1
}
$customCode = [int]$customCode
if ($customCode -lt 1 -or $customCode -gt 254 -or $builtIns.ContainsKey($customCode)) {
    "FAIL configuration: code $customCode is not a free custom code (1 to 254, not a built-in code)"
    exit 1
}
if ($customName -isnot [string] -or [string]::IsNullOrWhiteSpace($customName)) {
    'FAIL configuration: name is missing or empty'
    exit 1
}

# --- Run.
$out = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool scom_list_recent_alerts `
    -Prompt "Call the scom_list_recent_alerts tool once with since set to $since and limit set to 200, then report its result."
$harnessExit = $LASTEXITCODE
$json = $out -join "`n"
# -DateKind String keeps every time as the text the harness wrote, so "ends in Z" can be checked.
try {
    $summary = $json | ConvertFrom-Json -Depth 50 -DateKind String
    $sanitised = $json | ConvertFrom-Json -Depth 50 -DateKind String
}
catch {
    'FAIL harness: the harness output is not JSON'
    exit 1
}

# --- Sanitised copy (contract: Sanitising), made before anything is printed. Never print the raw summary.
$otherCount = 0
foreach ($item in @(Get-Field $sanitised 'results')) {
    if ($null -eq $item) { continue }
    foreach ($row in @(Get-Field $item 'alerts')) {
        if ($null -eq $row -or $row -isnot [System.Management.Automation.PSCustomObject]) { continue }
        if ($null -ne $row.PSObject.Properties['name']) { $row.name = '<alert name>' }
        if ($null -ne $row.PSObject.Properties['source']) { $row.source = '<source>' }
        if ($null -ne $row.PSObject.Properties['id']) {
            $placeholder = $null
            $parsed = [guid]::Empty
            if ($row.id -is [string] -and [guid]::TryParse($row.id, [ref]$parsed)) {
                foreach ($role in $roles) {
                    if ($guids[$role] -eq $parsed) { $placeholder = "<$role>"; break }
                }
            }
            if ($null -eq $placeholder) {
                $otherCount++
                $placeholder = "<alert-$otherCount>"
            }
            $row.id = $placeholder
        }
        $state = Get-Field $row 'resolutionState'
        if ($null -ne $state -and $null -ne $state.PSObject.Properties['name']) {
            $code = Get-Field $state 'code'
            if (-not (Test-IsInteger $code) -or -not $builtIns.ContainsKey([int]$code)) { $state.name = '<custom>' }
        }
    }
}
$sanitised | ConvertTo-Json -Depth 20

if ($harnessExit -ne 0) {
    "FAIL harness: $(Get-Field $summary 'failure')"
    exit 1
}

# --- Assertions (contract: Happy path), from the raw summary. Lines name fixture alerts by role only.
$results = Get-Field $summary 'results'
$result = if ($null -eq $results) { $null } else { @($results)[0] }
$alertsValue = Get-Field $result 'alerts'
# The property itself, so an empty alerts array (which Get-Field unrolls to $null) still counts as present.
$alertsProp = if ($result -is [System.Management.Automation.PSCustomObject]) { $result.PSObject.Properties['alerts'] } else { $null }
$rows = @(if ($null -ne $alertsValue) { @($alertsValue) | Where-Object { $null -ne $_ } })

# Index of the row whose id is the role's GUID: -1 when absent, -2 when more than one row has it.
function Find-Role([string] $Role) {
    $found = @()
    for ($i = 0; $i -lt $rows.Count; $i++) {
        $parsed = [guid]::Empty
        $id = Get-Field $rows[$i] 'id'
        if ($id -is [string] -and [guid]::TryParse($id, [ref]$parsed) -and $parsed -eq $guids[$Role]) { $found += $i }
    }
    if ($found.Count -eq 0) { return -1 }
    if ($found.Count -gt 1) { return -2 }
    return $found[0]
}
$index = @{}
foreach ($role in $roles) { $index[$role] = Find-Role $role }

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
$lines += if ($null -eq $result) { 'FAIL no error in the result: the first call returned no result' }
          elseif (-not [string]::IsNullOrEmpty([string](Get-Field $result 'error'))) { 'FAIL no error in the result: error is present' }
          elseif ($null -eq $alertsProp -or $null -eq $alertsProp.Value) { 'FAIL no error in the result: alerts is missing' }
          else { 'PASS no error in the result' }

# 4
$limit = Get-Field $result 'limit'
$lines += if ((Test-IsInteger $limit) -and $limit -eq 200) { 'PASS limit is 200' }
          elseif ($null -eq $limit) { 'FAIL limit is 200: limit is missing' }
          else { "FAIL limit is 200: limit is $limit" }

# 5
$label = 'since ends in Z, is at or after the configured since and less than 4 ms after it'
$echoed = Get-Field $result 'since'
$echoedTime = ConvertTo-Time $echoed
$lines += if ($null -eq $echoed) { "FAIL ${label}: since is missing" }
          elseif ($echoed -isnot [string] -or -not $echoed.EndsWith('Z')) { "FAIL ${label}: since is '$echoed'" }
          elseif ($null -eq $echoedTime) { "FAIL ${label}: since '$echoed' does not parse" }
          elseif ($echoedTime -lt $sinceTime) { "FAIL ${label}: since '$echoed' is before the configured since" }
          elseif (($echoedTime.UtcTicks - $sinceTime.UtcTicks) -ge 40000) { "FAIL ${label}: since '$echoed' is 4 ms or more after the configured since" }
          else { "PASS $label" }

# 6
$truncated = Get-Field $result 'truncated'
$lines += if ($truncated -is [bool] -and $truncated -eq $false) { 'PASS truncated is false' }
          elseif ($null -eq $truncated) { 'FAIL truncated is false: truncated is missing' }
          else { "FAIL truncated is false: truncated is $truncated" }

# 7
foreach ($role in @('customState', 'trapOlder', 'trapNewer')) {
    $label = "$($roleLabels[$role]) alert present"
    $lines += if ($index[$role] -eq -1) { "FAIL ${label}: not in the list" }
              elseif ($index[$role] -eq -2) { "FAIL ${label}: in the list more than once" }
              else { "PASS $label" }
}

# 8
$label = 'before-window alert absent'
$lines += if ($index['beforeWindow'] -eq -1) { "PASS $label" }
          else { "FAIL ${label}: in the list" }

# 9
$label = 'every timeRaised ends in Z and is at or after the echoed since'
$bad = @()
for ($i = 0; $i -lt $rows.Count; $i++) {
    $raised = Get-Field $rows[$i] 'timeRaised'
    $raisedTime = ConvertTo-Time $raised
    if ($raised -isnot [string] -or -not $raised.EndsWith('Z') -or $null -eq $raisedTime -or
        $null -eq $echoedTime -or $raisedTime -lt $echoedTime) { $bad += $i + 1 }
}
$lines += if ($rows.Count -eq 0) { "FAIL ${label}: no rows" }
          elseif ($null -eq $echoedTime) { "FAIL ${label}: the echoed since does not parse" }
          elseif ($bad.Count -gt 0) { "FAIL ${label}: rows $($bad -join ', ')" }
          else { "PASS $label" }

# 10
$label = 'timeRaised non-increasing down the list'
$fault = $null
for ($i = 0; $i -lt $rows.Count -and $null -eq $fault; $i++) {
    $current = ConvertTo-Time (Get-Field $rows[$i] 'timeRaised')
    if ($null -eq $current) { $fault = "row $($i + 1) timeRaised does not parse"; break }
    if ($i -gt 0) {
        $previous = ConvertTo-Time (Get-Field $rows[$i - 1] 'timeRaised')
        if ($current -gt $previous) { $fault = "row $($i + 1) was raised after row $i" }
    }
}
$lines += if ($rows.Count -eq 0) { "FAIL ${label}: no rows" }
          elseif ($null -ne $fault) { "FAIL ${label}: $fault" }
          else { "PASS $label" }

# 11
$label = 'trap newer before trap older'
$newerAt = $index['trapNewer']
$olderAt = $index['trapOlder']
$lines += if ($newerAt -lt 0 -or $olderAt -lt 0) { "FAIL ${label}: trap newer or trap older is not in the list exactly once" }
          elseif ($newerAt -eq $olderAt) { "FAIL ${label}: trap newer and trap older are the same alert" }
          elseif ($newerAt -gt $olderAt) { "FAIL ${label}: trap newer is row $($newerAt + 1), trap older is row $($olderAt + 1)" }
          else { "PASS $label" }

# 12: if this fails the fixture is wrong, not the tool, and the run still fails.
$label = "fixture armed: trap older's lastModified later than trap newer's"
$olderModified = if ($olderAt -ge 0) { ConvertTo-Time (Get-Field $rows[$olderAt] 'lastModified') } else { $null }
$newerModified = if ($newerAt -ge 0) { ConvertTo-Time (Get-Field $rows[$newerAt] 'lastModified') } else { $null }
$lines += if ($newerAt -lt 0 -or $olderAt -lt 0) { "FAIL ${label}: trap newer or trap older is not in the list exactly once" }
          elseif ($null -eq $olderModified -or $null -eq $newerModified) { "FAIL ${label}: a lastModified is missing or does not parse" }
          elseif ($olderModified -le $newerModified) { "FAIL ${label}: trap older's is not later (the fixture is not armed)" }
          else { "PASS $label" }

# 13
$label = 'every built-in code has its built-in name'
$bad = @()
for ($i = 0; $i -lt $rows.Count; $i++) {
    $state = Get-Field $rows[$i] 'resolutionState'
    $code = Get-Field $state 'code'
    if (-not (Test-IsInteger $code)) { $bad += "row $($i + 1) has no integer code"; continue }
    if (-not $builtIns.ContainsKey([int]$code)) { continue }
    $name = Get-Field $state 'name'
    if ($name -isnot [string]) { $bad += "row $($i + 1) (code $code) has no name" }
    elseif ($name -cne $builtIns[[int]$code]) { $bad += "row $($i + 1) (code $code) has a different name" }
}
$lines += if ($rows.Count -eq 0) { "FAIL ${label}: no rows" }
          elseif ($bad.Count -gt 0) { "FAIL ${label}: $($bad -join '; ')" }
          else { "PASS $label" }

# 14
$label = 'custom-state alert has the configured custom code and name'
$customAt = $index['customState']
$state = if ($customAt -ge 0) { Get-Field $rows[$customAt] 'resolutionState' } else { $null }
$code = Get-Field $state 'code'
$name = Get-Field $state 'name'
$lines += if ($customAt -lt 0) { "FAIL ${label}: the custom-state alert is not in the list exactly once" }
          elseif (-not (Test-IsInteger $code)) { "FAIL ${label}: code is missing" }
          elseif ([int]$code -ne $customCode) { "FAIL ${label}: code is $code, not $customCode" }
          elseif ($name -isnot [string]) { "FAIL ${label}: name is missing" }
          elseif ($name -cne $customName) { "FAIL ${label}: the name differs from the configured name" }
          else { "PASS $label" }

$lines

if ($lines -like 'FAIL *') { exit 1 }

# --- Leak check (research R9): the sanitised summary and the assertion lines are what is saved.
$text = (@{ summary = $sanitised; assertions = $lines } | ConvertTo-Json -Depth 20)
$secrets = @($customName)
foreach ($role in $roles) {
    $secrets += $guids[$role].ToString('D')
    $secrets += [string]$fixtureAlerts[$role]
}
foreach ($secret in $secrets) {
    $escaped = ($secret | ConvertTo-Json -Compress)
    $escaped = $escaped.Substring(1, $escaped.Length - 2)
    if ($text.IndexOf($secret, [StringComparison]::OrdinalIgnoreCase) -ge 0 -or
        $text.IndexOf($escaped, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
        'FAIL fixture value would be committed'
        exit 1
    }
}

# --- Save.
& "$root/tests/Save-McpTestResult.ps1" -Summary $sanitised -ProfilePath $profilePath `
    -ResultPath "$root/specs/004-recent-alerts/tests/results/test-recent-alerts-happy.json" `
    -Test test-recent-alerts-happy -Assertions $lines `
    -Notes @{ rowCount = $rows.Count; sinceEchoed = $echoed }
exit $LASTEXITCODE
