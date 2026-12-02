#Requires -Version 7
# Story 009 happy-path test: one scom_get_timeline call through Claude Code with the fixture alert's ID and no other input.
# Contracts: specs/002-mcp-test-harness/contracts/test-scripts.md, specs/009-object-timeline/contracts/test-scripts.md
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
$fixturePath = Join-Path $root 'tests/fixtures/local/expected-object-timeline.json'

$sourceNames = @('alerts', 'events', 'stateChanges', 'maintenance', 'tasks')
# The six recorded entries, as source and kind, in the fixture guide's order.
$entryKinds = @(
    @{ source = 'alerts'; kind = 'alertRaised' },
    @{ source = 'stateChanges'; kind = 'healthChange' },
    @{ source = 'maintenance'; kind = 'maintenanceStarted' },
    @{ source = 'maintenance'; kind = 'maintenanceEnded' },
    @{ source = 'tasks'; kind = 'taskRun' },
    @{ source = 'events'; kind = 'event' }
)
$freshHours = 12
$windowHours = 24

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

# A UTC instant parsed from text, as the task fixes it for both sides; $null when the text is not a time.
function ConvertTo-UtcTime([object] $Text) {
    if ($Text -isnot [string] -or [string]::IsNullOrWhiteSpace($Text)) { return $null }
    try {
        return [DateTime]::Parse($Text, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal)
    }
    catch {
        return $null
    }
}

# A GUID from text; $null when the text is not one.
function ConvertTo-Guid([object] $Text) {
    $g = [guid]::Empty
    if ($Text -isnot [string] -or -not [guid]::TryParse($Text, [ref]$g)) { return $null }
    return $g
}

# A fixture time: UTC text ending in Z that parses.
function Test-FixtureTime([object] $Text) {
    return $Text -is [string] -and $Text.EndsWith('Z', [StringComparison]::Ordinal) -and $null -ne (ConvertTo-UtcTime $Text)
}

function Test-Integer([object] $Value) {
    return $Value -is [int] -or $Value -is [long] -or $Value -is [System.Numerics.BigInteger]
}

# --- Configuration (contract: Configuration), all before starting Claude Code.
if (-not (Test-Path -LiteralPath $fixturePath -PathType Leaf)) {
    'FAIL configuration: tests/fixtures/local/expected-object-timeline.json does not exist. See tests/fixtures/README.md#object-timeline.'
    exit 1
}
try {
    $fixture = Get-Content -Raw -LiteralPath $fixturePath | ConvertFrom-Json -AsHashtable -DateKind String
}
catch {
    'FAIL configuration: tests/fixtures/local/expected-object-timeline.json is not valid JSON'
    exit 1
}
if ($null -eq $fixture -or $fixture -isnot [hashtable]) {
    'FAIL configuration: tests/fixtures/local/expected-object-timeline.json is not a JSON object'
    exit 1
}
foreach ($key in 'fixtureMadeAt', 'firstAdded') {
    if (-not (Test-FixtureTime $fixture[$key])) {
        "FAIL configuration: $key is missing or not a UTC time ending in Z"
        exit 1
    }
}
foreach ($key in 'alertId', 'targetObjectId', 'notFoundAlertId') {
    if ($null -eq (ConvertTo-Guid $fixture[$key])) {
        "FAIL configuration: $key is missing or not a GUID"
        exit 1
    }
}
$alertGuid = ConvertTo-Guid $fixture['alertId']
$targetGuid = ConvertTo-Guid $fixture['targetObjectId']
$madeAt = ConvertTo-UtcTime $fixture['fixtureMadeAt']
$firstAdded = ConvertTo-UtcTime $fixture['firstAdded']

$fixtureEntries = $fixture['entries']
if ($null -eq $fixtureEntries -or $fixtureEntries -isnot [System.Collections.IList]) {
    'FAIL configuration: entries is missing or not a JSON array'
    exit 1
}
$recorded = @()
foreach ($k in $entryKinds) {
    $name = "entries $($k.source) $($k.kind)"
    $matching = @($fixtureEntries | Where-Object { $_ -is [hashtable] -and $_['source'] -ceq $k.source -and $_['kind'] -ceq $k.kind })
    if ($matching.Count -ne 1) {
        "FAIL configuration: $name appears $($matching.Count) times, not once"
        exit 1
    }
    $e = $matching[0]
    if (-not (Test-FixtureTime $e['time'])) {
        "FAIL configuration: $name time is missing or not a UTC time ending in Z"
        exit 1
    }
    if ($null -eq (ConvertTo-Guid $e['objectId'])) {
        "FAIL configuration: $name objectId is missing or not a GUID"
        exit 1
    }
    switch ($k.kind) {
        'alertRaised' {
            $id = ConvertTo-Guid $e['alertId']
            if ($null -eq $id) {
                "FAIL configuration: $name alertId is missing or not a GUID"
                exit 1
            }
            if ($id -ne $alertGuid) {
                "FAIL configuration: $name alertId is not the fixture alertId"
                exit 1
            }
        }
        'healthChange' {
            if ($e['newState'] -isnot [string] -or [string]::IsNullOrWhiteSpace($e['newState'])) {
                "FAIL configuration: $name newState is missing or empty"
                exit 1
            }
        }
        'event' {
            if (-not (Test-Integer $e['number'])) {
                "FAIL configuration: $name number is missing or not an integer"
                exit 1
            }
            if ($e['publisher'] -isnot [string] -or [string]::IsNullOrWhiteSpace($e['publisher'])) {
                "FAIL configuration: $name publisher is missing or empty"
                exit 1
            }
        }
    }
    $recorded += $e
}
if ($fixtureEntries.Count -ne $entryKinds.Count) {
    "FAIL configuration: entries has $($fixtureEntries.Count) items, not the $($entryKinds.Count) recorded kinds"
    exit 1
}

# A stale fixture is outside the default window, so the run would prove nothing.
$age = [DateTime]::UtcNow - $madeAt
if ($age -gt [TimeSpan]::FromHours($freshHours)) {
    "FAIL configuration: fixtureMadeAt $($fixture['fixtureMadeAt']) is more than $freshHours hours ago ($([math]::Round($age.TotalHours, 1)) hours). Make the fixture again: specs/009-object-timeline/quickstart.md step 1."
    exit 1
}

# --- Run. The call's start and end bound window.to (assertion 8).
$alertId = $alertGuid.ToString('D')
$callStart = [DateTime]::UtcNow
$out = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool scom_get_timeline `
    -Prompt "Call the scom_get_timeline tool once with alertId set to $alertId and no other input, then report its result."
$harnessExit = $LASTEXITCODE
$callEnd = [DateTime]::UtcNow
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
$timeline = Get-Field $result 'timeline'
$target = Get-Field $timeline 'target'
$targetObject = Get-Field $target 'object'
$window = Get-Field $timeline 'window'
$sources = @(Get-Field $timeline 'sources' | Where-Object { $null -ne $_ })
$entries = @(Get-Field $timeline 'entries' | Where-Object { $null -ne $_ })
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
          elseif ($null -eq $timeline) { 'FAIL no error: timeline is missing' }
          else { 'PASS no error' }

# 4
$actual = Get-Field $target 'alertId'
$label = 'target.alertId equals the recorded alertId'
$lines += if ($null -ne (ConvertTo-Guid $actual) -and (ConvertTo-Guid $actual) -eq $alertGuid) { "PASS $label" }
          else { "FAIL ${label}: it is '$actual'" }

# 5
$actual = Get-Field $targetObject 'id'
$label = 'target.object.id equals the recorded targetObjectId'
$lines += if ($null -ne (ConvertTo-Guid $actual) -and (ConvertTo-Guid $actual) -eq $targetGuid) { "PASS $label" }
          else { "FAIL ${label}: it is '$actual'" }

# 6
$actual = Get-Field $targetObject 'firstAdded'
$actualTime = ConvertTo-UtcTime $actual
$label = 'target.object.firstAdded equals the recorded firstAdded'
$lines += if ($null -ne $actualTime -and $actualTime -eq $firstAdded) { "PASS $label" }
          else { "FAIL ${label}: it is '$actual'" }

# 7
$children = Get-Field $target 'children'
$label = 'target.children is hosting and there is no readAsGroup'
$lines += if ($children -cne 'hosting') { "FAIL ${label}: children is '$children'" }
          elseif (Test-Has $target 'readAsGroup') { "FAIL ${label}: readAsGroup is '$(Get-Field $target 'readAsGroup')'" }
          else { "PASS $label" }

# 8: one clock, since the server runs on the test machine.
$fromText = Get-Field $window 'from'
$toText = Get-Field $window 'to'
$from = ConvertTo-UtcTime $fromText
$to = ConvertTo-UtcTime $toText
$label = "window is exactly $windowHours hours and window.to lies within the call"
$lines += if ($null -eq $from -or $null -eq $to) { "FAIL ${label}: window is from '$fromText' to '$toText'" }
          elseif (($to - $from) -ne [TimeSpan]::FromHours($windowHours)) { "FAIL ${label}: window is $(($to - $from).ToString()) long" }
          elseif ($to -lt $callStart -or $to -gt $callEnd) { "FAIL ${label}: window.to $toText is outside $($callStart.ToString('o')) to $($callEnd.ToString('o'))" }
          else { "PASS $label" }

# 9
$names = @($sources | ForEach-Object { Get-Field $_ 'name' })
$missing = @($sourceNames | Where-Object { $n = $_; @($names | Where-Object { $_ -ceq $n }).Count -ne 1 })
$badStatus = @($sources | Where-Object { (Get-Field $_ 'status') -ceq 'failed' -or (Get-Field $_ 'status') -ceq 'timedOut' })
$label = 'sources has exactly five summaries, one per source, none failed or timedOut'
$lines += if ($sources.Count -ne $sourceNames.Count) { "FAIL ${label}: sources has $($sources.Count) summaries: $($names -join ', ')" }
          elseif ($missing.Count -gt 0) { "FAIL ${label}: not exactly one summary for $($missing -join ', ')" }
          elseif ($badStatus.Count -gt 0) { "FAIL ${label}: $(($badStatus | ForEach-Object { "$(Get-Field $_ 'name') is $(Get-Field $_ 'status'): $(Get-Field $_ 'reason')" }) -join '; ')" }
          else { "PASS $label" }

# 10
$label = 'entries are in time order, newest first'
$orderFault = $null
for ($i = 0; $i -lt $entries.Count; $i++) {
    $t = ConvertTo-UtcTime (Get-Field $entries[$i] 'time')
    if ($null -eq $t) { $orderFault = "entry $($i + 1) time is '$(Get-Field $entries[$i] 'time')'"; break }
    if ($i -gt 0) {
        $previous = ConvertTo-UtcTime (Get-Field $entries[$i - 1] 'time')
        if ($t -gt $previous) { $orderFault = "entry $($i + 1) at $(Get-Field $entries[$i] 'time') is newer than entry $i at $(Get-Field $entries[$i - 1] 'time')"; break }
    }
}
$lines += if ($null -eq $timeline) { "FAIL ${label}: timeline is missing" }
          elseif ($null -ne $orderFault) { "FAIL ${label}: $orderFault" }
          else { "PASS $label" }

# 11: one line per recorded entry.
function Test-EntryObject([object] $Entry, [guid] $ObjectGuid) {
    $ids = @()
    $one = Get-Field $Entry 'object'
    if ($null -ne $one) { $ids += Get-Field $one 'id' }
    foreach ($o in @(Get-Field $Entry 'objects' | Where-Object { $null -ne $_ })) { $ids += Get-Field $o 'id' }
    foreach ($id in $ids) {
        $g = ConvertTo-Guid $id
        if ($null -ne $g -and $g -eq $ObjectGuid) { return $true }
    }
    return $false
}

foreach ($r in $recorded) {
    $recordedTime = ConvertTo-UtcTime $r['time']
    $recordedObject = ConvertTo-Guid $r['objectId']
    $label = "entry $($r['source']) $($r['kind']) at $($r['time']) on $($r['objectId'])"
    switch ($r['kind']) {
        'alertRaised' { $label += " with alertId $($r['alertId'])" }
        'healthChange' { $label += " with newState $($r['newState'])" }
        'event' { $label += " with number $($r['number']) and publisher $($r['publisher'])" }
    }
    $sameKind = @($entries | Where-Object { (Get-Field $_ 'source') -ceq $r['source'] -and (Get-Field $_ 'kind') -ceq $r['kind'] })
    $found = $false
    foreach ($e in $sameKind) {
        $t = ConvertTo-UtcTime (Get-Field $e 'time')
        if ($null -eq $t -or $t -ne $recordedTime) { continue }
        if (-not (Test-EntryObject $e $recordedObject)) { continue }
        $ok = switch ($r['kind']) {
            'alertRaised' { $g = ConvertTo-Guid (Get-Field $e 'alertId'); $null -ne $g -and $g -eq (ConvertTo-Guid $r['alertId']) }
            'healthChange' { (Get-Field $e 'newState') -ceq $r['newState'] }
            'event' { $n = Get-Field $e 'number'; (Test-Integer $n) -and $n -eq $r['number'] -and (Get-Field $e 'publisher') -ceq $r['publisher'] }
            default { $true }
        }
        if ($ok) { $found = $true; break }
    }
    $lines += if ($found) { "PASS $label" }
              elseif ($sameKind.Count -eq 0) { "FAIL ${label}: no $($r['source']) $($r['kind']) entry was returned" }
              else { "FAIL ${label}: none of the $($sameKind.Count) $($r['source']) $($r['kind']) entries matches; their times are $(($sameKind | ForEach-Object { Get-Field $_ 'time' }) -join ', ')" }
}

$lines

if ($lines -like 'FAIL *') { exit 1 }

# --- Save.
$returned = [ordered]@{}
$status = [ordered]@{}
foreach ($s in $sources) {
    $returned[[string](Get-Field $s 'name')] = Get-Field $s 'returned'
    $status[[string](Get-Field $s 'name')] = Get-Field $s 'status'
}
& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath $profilePath `
    -ResultPath "$root/specs/009-object-timeline/tests/results/test-object-timeline-happy.json" `
    -Test test-object-timeline-happy -Assertions $lines `
    -Notes @{
        objectCount = Get-Field $target 'objectCount'
        returned    = $returned
        status      = $status
        entryCount  = $entries.Count
    }
exit $LASTEXITCODE
