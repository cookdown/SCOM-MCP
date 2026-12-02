#Requires -Version 7
# Story 012 happy-path test: one scom_list_performance_counters call through Claude Code on the fixture Reporting
# Services instance, with scope computer and nameFilter memory, which lists its own memory counter and its
# computer's operating system's Available MBytes counter.
# Contracts: specs/002-mcp-test-harness/contracts/test-scripts.md, specs/012-list-performance-counters/contracts/test-scripts.md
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
$fixturePath = Join-Path $root 'tests/fixtures/local/expected-performance-counters.json'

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

# A GUID from text; $null when the text is not one.
function ConvertTo-Guid([object] $Text) {
    $g = [guid]::Empty
    if ($Text -isnot [string] -or -not [guid]::TryParse($Text, [ref]$g)) { return $null }
    return $g
}

# GUIDs compared without regard to case or format.
function Test-SameGuid([object] $Text, [guid] $Expected) {
    $g = ConvertTo-Guid $Text
    return $null -ne $g -and $g -eq $Expected
}

# UTC text ending in Z that parses.
function Test-UtcTime([object] $Text) {
    if ($Text -isnot [string] -or -not $Text.EndsWith('Z', [StringComparison]::Ordinal)) { return $false }
    $t = [DateTime]::MinValue
    return [DateTime]::TryParse($Text, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$t)
}

function Test-Integer([object] $Value) {
    return $Value -is [int] -or $Value -is [long] -or $Value -is [System.Numerics.BigInteger]
}

# The non-null entries of a JSON array, as an array.
function Get-Items([object] $Value) {
    return @($Value | Where-Object { $null -ne $_ })
}

# The row of $Items whose $Key is $Id, or $null.
function Find-Row([object] $Items, [string] $Key, [guid] $Id) {
    return @($Items | Where-Object { Test-SameGuid (Get-Field $_ $Key) $Id })[0]
}

# Assertions 6 and 7: the owner holds the series, with a UTC lastSample and samples24h above 0.
function Test-SeriesRow([object] $Owner, [guid] $SeriesId, [string] $Label) {
    $row = Find-Row (Get-Items (Get-Field $Owner 'counters')) 'seriesId' $SeriesId
    $lastSample = Get-Field $row 'lastSample'
    $samples = Get-Field $row 'samples24h'
    if ($null -eq $row) { return "FAIL ${Label}: no such row" }
    if (-not (Test-UtcTime $lastSample)) { return "FAIL ${Label}: lastSample is '$lastSample'" }
    if (-not (Test-Integer $samples) -or $samples -le 0) { return "FAIL ${Label}: samples24h is '$samples'" }
    return "PASS $Label"
}

# --- Configuration (contract: Configuration), all before starting Claude Code.
if (-not (Test-Path -LiteralPath $fixturePath -PathType Leaf)) {
    'FAIL configuration: tests/fixtures/local/expected-performance-counters.json does not exist. Run Get-PerformanceCountersFixture.ps1; see tests/fixtures/README.md#performance-counters.'
    exit 1
}
try {
    $fixture = Get-Content -Raw -LiteralPath $fixturePath | ConvertFrom-Json -AsHashtable -DateKind String
}
catch {
    'FAIL configuration: tests/fixtures/local/expected-performance-counters.json is not valid JSON'
    exit 1
}
if ($null -eq $fixture -or $fixture -isnot [hashtable]) {
    'FAIL configuration: tests/fixtures/local/expected-performance-counters.json is not a JSON object'
    exit 1
}
$ids = @{}
foreach ($key in 'objectId', 'computerId', 'operatingSystemId', 'ssrsSeriesId', 'osSeriesId') {
    $ids[$key] = ConvertTo-Guid $fixture[$key]
    if ($null -eq $ids[$key]) {
        "FAIL configuration: $key is missing or not a GUID"
        exit 1
    }
}

# --- Run. No limit is passed, so the default applies.
$objectId = $ids['objectId'].ToString('D')
$out = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool scom_list_performance_counters `
    -Prompt "Call scom_list_performance_counters once with objectId set to $objectId, scope set to computer and nameFilter set to memory, then report its result."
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
$counters = Get-Field $result 'counters'
$computer = Get-Field $counters 'computer'
$objects = Get-Items (Get-Field $counters 'objects')
$totals = Get-Field $counters 'totals'
$rows = @($objects | ForEach-Object { Get-Items (Get-Field $_ 'counters') })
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
$lines += if ($null -eq $result) { 'FAIL no error, counters is present and no unavailable: the call returned no result' }
          elseif (Test-Has $result 'error') { "FAIL no error, counters is present and no unavailable: error is '$(Get-Field $result 'error')'" }
          elseif ($null -eq $counters) { 'FAIL no error, counters is present and no unavailable: counters is missing' }
          elseif (Test-Has $counters 'unavailable') { "FAIL no error, counters is present and no unavailable: unavailable is $(Get-Field $counters 'unavailable' | ConvertTo-Json -Compress -Depth 5)" }
          else { 'PASS no error, counters is present and no unavailable' }

# 4
$label = "counters.objectId is $objectId"
$lines += if (Test-SameGuid (Get-Field $counters 'objectId') $ids['objectId']) { "PASS $label" }
          else { "FAIL ${label}: it is '$(Get-Field $counters 'objectId')'" }
$actual = Get-Field $counters 'scope'
$lines += if ($actual -ceq 'computer') { 'PASS counters.scope is computer' }
          else { "FAIL counters.scope is computer: it is '$actual'" }
$actual = Get-Field $counters 'nameFilter'
$lines += if ($actual -ceq 'memory') { 'PASS counters.nameFilter is memory' }
          else { "FAIL counters.nameFilter is memory: it is '$actual'" }

# 5
$label = "computer.id is $($ids['computerId'])"
$lines += if ($null -eq $computer) { "FAIL ${label}: computer is missing" }
          elseif (Test-SameGuid (Get-Field $computer 'id') $ids['computerId']) { "PASS $label" }
          else { "FAIL ${label}: it is '$(Get-Field $computer 'id')'" }
$actual = Get-Field $computer 'foundBy'
$lines += if ($actual -ceq 'hosting') { 'PASS computer.foundBy is hosting' }
          else { "FAIL computer.foundBy is hosting: it is '$actual'" }

# 6
$first = if ($objects.Count -gt 0) { $objects[0] } else { $null }
$label = "the first entry in objects is $objectId with relation requested"
$lines += if ($null -eq $first) { "FAIL ${label}: objects is empty or missing" }
          elseif (-not (Test-SameGuid (Get-Field $first 'id') $ids['objectId'])) { "FAIL ${label}: its id is '$(Get-Field $first 'id')'" }
          elseif ((Get-Field $first 'relation') -cne 'requested') { "FAIL ${label}: its relation is '$(Get-Field $first 'relation')'" }
          else { "PASS $label" }
$lines += Test-SeriesRow $first $ids['ssrsSeriesId'] "the requested object's counters hold $($ids['ssrsSeriesId']) with a UTC lastSample ending in Z and samples24h above 0"

# 7
$os = Find-Row $objects 'id' $ids['operatingSystemId']
$label = "objects holds $($ids['operatingSystemId']) with relation onComputer"
$lines += if ($null -eq $os) { "FAIL ${label}: no such entry" }
          elseif ((Get-Field $os 'relation') -cne 'onComputer') { "FAIL ${label}: its relation is '$(Get-Field $os 'relation')'" }
          else { "PASS $label" }
$lines += Test-SeriesRow $os $ids['osSeriesId'] "the operating system's counters hold $($ids['osSeriesId']) with a UTC lastSample ending in Z and samples24h above 0"

# 8
$unmatched = @($rows | Where-Object {
        $row = $_
        -not @('objectName', 'counterName', 'instanceName' | Where-Object {
                $text = Get-Field $row $_
                $text -is [string] -and $text.Contains('memory', [StringComparison]::OrdinalIgnoreCase)
            })
    })
$label = "every returned row has memory, ignoring case, in its objectName, counterName or instanceName"
$lines += if ($rows.Count -eq 0) { "FAIL ${label}: no rows were returned" }
          elseif ($unmatched.Count -eq 0) { "PASS $label" }
          else { "FAIL ${label}: $($unmatched.Count) rows do not, the first is $(Get-Field $unmatched[0] 'seriesId')" }

# 9
$returned = Get-Field $totals 'returned'
$seriesMatched = Get-Field $totals 'seriesMatched'
$truncated = Get-Field $counters 'truncated'
$label = "totals.returned equals the $($rows.Count) rows across objects"
$lines += if ($null -eq $totals) { "FAIL ${label}: totals is missing" }
          elseif (-not (Test-Integer $returned) -or $returned -ne $rows.Count) { "FAIL ${label}: it is '$returned'" }
          else { "PASS $label" }
$label = 'truncated is true exactly when totals.seriesMatched exceeds totals.returned'
$lines += if ($truncated -isnot [bool]) { "FAIL ${label}: truncated is '$truncated'" }
          elseif (-not (Test-Integer $seriesMatched) -or -not (Test-Integer $returned)) { "FAIL ${label}: seriesMatched is '$seriesMatched' and returned is '$returned'" }
          elseif ($truncated -ne ($seriesMatched -gt $returned)) { "FAIL ${label}: truncated is $truncated, seriesMatched is $seriesMatched and returned is $returned" }
          else { "PASS $label" }

$lines

if ($lines -like 'FAIL *') { exit 1 }

# --- Save.
$ssrsRow = Find-Row (Get-Items (Get-Field $first 'counters')) 'seriesId' $ids['ssrsSeriesId']
$osRow = Find-Row (Get-Items (Get-Field $os 'counters')) 'seriesId' $ids['osSeriesId']
& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath $profilePath `
    -ResultPath "$root/specs/012-list-performance-counters/tests/results/test-performance-counters-happy.json" `
    -Test test-performance-counters-happy -Assertions $lines `
    -Notes @{
        objectsRead    = Get-Field $totals 'objectsRead'
        seriesRead     = Get-Field $totals 'seriesRead'
        seriesMatched  = $seriesMatched
        returned       = $returned
        ssrsSamples24h = Get-Field $ssrsRow 'samples24h'
        osSamples24h   = Get-Field $osRow 'samples24h'
    }
exit $LASTEXITCODE
