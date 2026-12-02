#Requires -Version 7
# Story 007 happy-path test: one scom_get_object call through Claude Code with the fixture object and no historyLimit.
# Contracts: specs/002-mcp-test-harness/contracts/test-scripts.md, specs/007-object-details/contracts/test-scripts.md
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
$fixturePath = Join-Path $root 'tests/fixtures/local/expected-object-details.json'
$textKeys = @('displayName', 'path', 'className', 'hostDisplayName', 'healthState')

# Property read that never throws: $null when the object or the property is missing.
function Get-Field([object] $Object, [string] $Name) {
    if ($null -eq $Object -or $Object -isnot [System.Management.Automation.PSCustomObject]) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

# A UTC instant from ISO 8601 text ending in Z, truncated to whole seconds; $null when it is not one.
function ConvertTo-WholeSecond([object] $Text) {
    if ($Text -isnot [string] -or $Text -notmatch '(Z|z)$') { return $null }
    $value = [DateTimeOffset]::MinValue
    if (-not [DateTimeOffset]::TryParse($Text, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$value)) { return $null }
    $utc = $value.UtcDateTime
    return [DateTime]::new($utc.Ticks - ($utc.Ticks % [TimeSpan]::TicksPerSecond), [DateTimeKind]::Utc)
}

# --- Configuration (contract: Configuration).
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
if ($null -eq $fixture -or $fixture -isnot [hashtable]) {
    'FAIL configuration: tests/fixtures/local/expected-object-details.json is not a JSON object'
    exit 1
}
foreach ($key in 'objectId', 'alertId') {
    $g = [guid]::Empty
    if ($fixture[$key] -isnot [string] -or -not [guid]::TryParse($fixture[$key], [ref]$g)) {
        "FAIL configuration: $key is missing or not a GUID"
        exit 1
    }
}
$objectGuid = [guid]$fixture['objectId']
foreach ($key in $textKeys) {
    if ($fixture[$key] -isnot [string] -or [string]::IsNullOrWhiteSpace($fixture[$key])) {
        "FAIL configuration: $key is missing or empty"
        exit 1
    }
}
$recordedAggregates = $fixture['aggregates']
if ($recordedAggregates -isnot [System.Collections.IList] -or $recordedAggregates.Count -eq 0) {
    'FAIL configuration: aggregates is missing or not a non-empty array'
    exit 1
}
foreach ($entry in $recordedAggregates) {
    if ($entry -isnot [hashtable] -or $entry['name'] -isnot [string] -or [string]::IsNullOrWhiteSpace($entry['name']) -or $entry['state'] -isnot [string] -or [string]::IsNullOrWhiteSpace($entry['state'])) {
        'FAIL configuration: every aggregates entry must be { "name", "state" } with non-empty text'
        exit 1
    }
}
$newest = $fixture['newestChange']
if ($newest -isnot [hashtable]) {
    'FAIL configuration: newestChange is missing or not a JSON object'
    exit 1
}
$recordedTime = ConvertTo-WholeSecond $newest['timeGenerated']
if ($null -eq $recordedTime) {
    'FAIL configuration: newestChange.timeGenerated is missing or not a UTC time ending in Z'
    exit 1
}
if ($newest['newState'] -isnot [string] -or [string]::IsNullOrWhiteSpace($newest['newState'])) {
    'FAIL configuration: newestChange.newState is missing or empty'
    exit 1
}

# --- Run.
$objectId = $objectGuid.ToString('D')
$out = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool scom_get_object `
    -Prompt "Call the scom_get_object tool once with objectId set to $objectId and no other argument, then report its result."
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

# --- Assertions (contract: Happy path), from the structured result only.
$results = Get-Field $summary 'results'
$result = if ($null -eq $results) { $null } else { @($results)[0] }
$o = Get-Field $result 'object'
$health = Get-Field $o 'health'
$history = Get-Field $o 'history'
$changes = @(Get-Field $history 'changes' | Where-Object { $null -ne $_ })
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
$lines += if ($null -eq $result) { 'FAIL no error: the call returned no result' }
          elseif (-not [string]::IsNullOrEmpty([string]$errorText)) { "FAIL no error: error is '$errorText'" }
          else { 'PASS no error' }

# 4
$id = Get-Field $o 'id'
$parsed = [guid]::Empty
$label = 'object.id equals the fixture object ID'
$lines += if ($id -is [string] -and [guid]::TryParse($id, [ref]$parsed) -and $parsed -eq $objectGuid) { "PASS $label" }
          else { "FAIL ${label}: it is '$id'" }

# 5
$displayName = Get-Field $o 'displayName'
$path = Get-Field $o 'path'
$label = 'displayName and path equal the recorded values'
$lines += if ($displayName -cne $fixture['displayName']) { "FAIL ${label}: displayName is '$displayName'" }
          elseif ($path -cne $fixture['path']) { "FAIL ${label}: path is '$path'" }
          else { "PASS $label" }

# 6
$classNames = @(Get-Field $o 'classes' | ForEach-Object { Get-Field $_ 'name' })
$label = "classes contains $($fixture['className'])"
$lines += if ($classNames -ccontains $fixture['className']) { "PASS $label" }
          else { "FAIL ${label}: classes are '$($classNames -join ', ')'" }

# 7
$hostName = Get-Field (Get-Field $o 'host') 'displayName'
$label = 'host.displayName equals the recorded host'
$lines += if ($hostName -ceq $fixture['hostDisplayName']) { "PASS $label" }
          else { "FAIL ${label}: it is '$hostName'" }

# 8
$state = Get-Field $health 'state'
$label = "health.state is $($fixture['healthState'])"
$lines += if ($state -ceq $fixture['healthState']) { "PASS $label" }
          else { "FAIL ${label}: it is '$state'" }

# 9
$stateLastModified = Get-Field $health 'stateLastModified'
$label = 'health.stateLastModified is present'
$lines += if ($stateLastModified -is [string] -and $stateLastModified.Length -gt 0) { "PASS $label" }
          else { "FAIL ${label}: it is missing" }

# 10: one line per recorded aggregate.
$aggregates = @(Get-Field $health 'aggregates' | Where-Object { $null -ne $_ })
foreach ($entry in $recordedAggregates) {
    $label = "aggregate $($entry['name']) is $($entry['state'])"
    $match = @($aggregates | Where-Object { (Get-Field $_ 'name') -ceq $entry['name'] })
    $lines += if ($match.Count -eq 0) { "FAIL ${label}: no aggregate has that name" }
              elseif ($match.Count -gt 1) { "FAIL ${label}: $($match.Count) aggregates have that name" }
              elseif ((Get-Field $match[0] 'state') -ceq $entry['state']) { "PASS $label" }
              else { "FAIL ${label}: it is '$(Get-Field $match[0] 'state')'" }
}

# 11
$inMaintenance = Get-Field (Get-Field $o 'maintenance') 'inMaintenance'
$label = 'maintenance.inMaintenance is false'
$lines += if ($inMaintenance -is [bool] -and -not $inMaintenance) { "PASS $label" }
          else { "FAIL ${label}: it is '$inMaintenance'" }

# 12
$label = 'history.changes is non-empty and holds at most 10 entries'
$lines += if ($null -eq $history) { "FAIL ${label}: history is missing" }
          elseif ($changes.Count -ge 1 -and $changes.Count -le 10) { "PASS $label" }
          else { "FAIL ${label}: it holds $($changes.Count)" }

# 13
$first = if ($changes.Count -gt 0) { $changes[0] } else { $null }
$firstTimeText = Get-Field $first 'timeGenerated'
$firstTime = ConvertTo-WholeSecond $firstTimeText
$label = "the newest change's timeGenerated is $($recordedTime.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'")) to the second"
$lines += if ($null -eq $first) { "FAIL ${label}: there is no change" }
          elseif ($null -ne $firstTime -and $firstTime -eq $recordedTime) { "PASS $label" }
          else { "FAIL ${label}: it is '$firstTimeText'" }

# 14
$firstNewState = Get-Field $first 'newState'
$label = "the newest change's newState is $($newest['newState'])"
$lines += if ($null -eq $first) { "FAIL ${label}: there is no change" }
          elseif ($firstNewState -ceq $newest['newState']) { "PASS $label" }
          else { "FAIL ${label}: it is '$firstNewState'" }

# 15
$unavailable = Get-Field $o 'unavailable'
$lines += if ($null -eq $o) { 'FAIL no unavailable: the object was not returned' }
          elseif ($null -eq $o.PSObject.Properties['unavailable']) { 'PASS no unavailable' }
          else { "FAIL no unavailable: $((@($unavailable) | ForEach-Object { "$(Get-Field $_ 'part'): $(Get-Field $_ 'reason')" }) -join '; ')" }

$lines

if ($lines -like 'FAIL *') { exit 1 }

# --- Save.
& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath $profilePath `
    -ResultPath "$root/specs/007-object-details/tests/results/test-object-details-happy.json" `
    -Test test-object-details-happy -Assertions $lines `
    -Notes @{
        historyCount     = $changes.Count
        historyTruncated = Get-Field $history 'truncated'
        aggregateCount   = $aggregates.Count
        isAvailable      = Get-Field $o 'isAvailable'
    }
exit $LASTEXITCODE
