#Requires -Version 7
# Story 013 happy-path test: one scom_get_performance_data call through Claude Code for the fixture Reporting
# Services instance and its own memory series, with no window and no bucket, so the defaults apply: the last
# 24 hours and auto.
# Contracts: specs/002-mcp-test-harness/contracts/test-scripts.md, specs/013-get-performance-data/contracts/test-scripts.md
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
$countersPath = Join-Path $root 'tests/fixtures/local/expected-performance-counters.json'
$dataPath = Join-Path $root 'tests/fixtures/local/expected-performance-data.json'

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

# UTC text ending in Z, as a UTC DateTime; $null when it is not one.
function ConvertTo-UtcTime([object] $Text) {
    if ($Text -isnot [string] -or -not $Text.EndsWith('Z', [StringComparison]::Ordinal)) { return $null }
    $t = [DateTime]::MinValue
    $styles = [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal
    if (-not [DateTime]::TryParse($Text, [Globalization.CultureInfo]::InvariantCulture, $styles, [ref]$t)) { return $null }
    return $t
}

function Test-Integer([object] $Value) {
    return $Value -is [int] -or $Value -is [long] -or $Value -is [System.Numerics.BigInteger]
}

function Test-Number([object] $Value) {
    return (Test-Integer $Value) -or $Value -is [double] -or $Value -is [decimal]
}

# The non-null entries of a JSON array, as an array.
function Get-Items([object] $Value) {
    return @($Value | Where-Object { $null -ne $_ })
}

# Reads a fixture file as a hashtable. On failure it returns the FAIL line as a string, for the caller to print.
function Read-Fixture([string] $Path, [string] $Name, [string] $Hint) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return "FAIL configuration: tests/fixtures/local/$Name does not exist. $Hint"
    }
    try {
        $value = Get-Content -Raw -LiteralPath $Path | ConvertFrom-Json -AsHashtable -DateKind String
    }
    catch {
        return "FAIL configuration: tests/fixtures/local/$Name is not valid JSON"
    }
    if ($null -eq $value -or $value -isnot [hashtable]) {
        return "FAIL configuration: tests/fixtures/local/$Name is not a JSON object"
    }
    return $value
}

# --- Configuration (contract: Configuration), all before starting Claude Code.
$counters = Read-Fixture $countersPath 'expected-performance-counters.json' `
    'Run Get-PerformanceCountersFixture.ps1; see tests/fixtures/README.md#performance-counters.'
if ($counters -is [string]) { $counters; exit 1 }
$ids = @{}
foreach ($key in 'objectId', 'ssrsSeriesId') {
    $ids[$key] = ConvertTo-Guid $counters[$key]
    if ($null -eq $ids[$key]) {
        "FAIL configuration: expected-performance-counters.json's $key is missing or not a GUID"
        exit 1
    }
}

$record = Read-Fixture $dataPath 'expected-performance-data.json' `
    'Run Get-PerformanceDataFixture.ps1 after story 012''s recorder; see tests/fixtures/README.md#performance-data.'
if ($record -is [string]) { $record; exit 1 }
$recordedSeries = ConvertTo-Guid $record['seriesId']
if ($null -eq $recordedSeries) {
    "FAIL configuration: expected-performance-data.json's seriesId is missing or not a GUID"
    exit 1
}
if ($recordedSeries -ne $ids['ssrsSeriesId']) {
    "FAIL configuration: expected-performance-data.json's seriesId $recordedSeries does not match expected-performance-counters.json's ssrsSeriesId $($ids['ssrsSeriesId']). Run both recorders again."
    exit 1
}
$recorded = $record['collection']
if ($recorded -isnot [hashtable]) {
    "FAIL configuration: expected-performance-data.json's collection is missing or not a JSON object"
    exit 1
}
if (-not (Test-Integer $recorded['intervalSeconds']) -or $recorded['intervalSeconds'] -le 0) {
    "FAIL configuration: expected-performance-data.json's collection.intervalSeconds is missing or not a positive integer"
    exit 1
}
foreach ($key in 'optimized', 'overridden') {
    if ($recorded[$key] -isnot [bool]) {
        "FAIL configuration: expected-performance-data.json's collection.$key is missing or not true or false"
        exit 1
    }
}

# --- Run. No from, to or bucket is passed, so the defaults apply. The clock is read around the harness for
# assertion 6.
$objectId = $ids['objectId'].ToString('D')
$seriesId = $ids['ssrsSeriesId'].ToString('D')
$startedAt = [DateTime]::UtcNow
$out = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool scom_get_performance_data `
    -Prompt "Call scom_get_performance_data once with objectId set to $objectId and seriesId set to $seriesId, then report its result."
$harnessExit = $LASTEXITCODE
$endedAt = [DateTime]::UtcNow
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

# --- Assertions (contract: Happy path), from the structured result only. Values are not compared with any
# number, because they drift daily.
$results = Get-Field $summary 'results'
$result = if ($null -eq $results) { $null } else { @($results)[0] }
$data = Get-Field $result 'data'
$series = Get-Field $data 'series'
$window = Get-Field $data 'window'
$dataSummary = Get-Field $data 'summary'
$points = Get-Items (Get-Field $data 'points')
$collection = Get-Field $data 'collection'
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
$label = 'no error, data is present and no unavailable'
$lines += if ($null -eq $result) { "FAIL ${label}: the call returned no result" }
          elseif (Test-Has $result 'error') { "FAIL ${label}: error is '$(Get-Field $result 'error')'" }
          elseif ($null -eq $data) { "FAIL ${label}: data is missing" }
          elseif (Test-Has $data 'unavailable') { "FAIL ${label}: unavailable is $(Get-Field $data 'unavailable' | ConvertTo-Json -Compress -Depth 5)" }
          else { "PASS $label" }

# 4
$label = "series.seriesId is $seriesId"
$lines += if (Test-SameGuid (Get-Field $series 'seriesId') $ids['ssrsSeriesId']) { "PASS $label" }
          else { "FAIL ${label}: it is '$(Get-Field $series 'seriesId')'" }
$label = "series.object.id is $objectId"
$actual = Get-Field (Get-Field $series 'object') 'id'
$lines += if (Test-SameGuid $actual $ids['objectId']) { "PASS $label" }
          else { "FAIL ${label}: it is '$actual'" }

# 5
$actual = Get-Field $data 'state'
$lines += if ($actual -ceq 'samplesPresent') { 'PASS state is samplesPresent' }
          else { "FAIL state is samplesPresent: it is '$actual'" }
$actual = Get-Field $data 'source'
$lines += if ($actual -ceq 'operationalDatabase') { 'PASS source is operationalDatabase' }
          else { "FAIL source is operationalDatabase: it is '$actual'" }

# 6
$fromText = Get-Field $window 'from'
$toText = Get-Field $window 'to'
$from = ConvertTo-UtcTime $fromText
$to = ConvertTo-UtcTime $toText
$label = 'window.from and window.to are UTC times ending in Z'
$lines += if ($null -eq $window) { "FAIL ${label}: window is missing" }
          elseif ($null -eq $from -or $null -eq $to) { "FAIL ${label}: from is '$fromText' and to is '$toText'" }
          else { "PASS $label" }
$label = 'window.to - window.from is exactly 24 hours'
$lines += if ($null -eq $from -or $null -eq $to) { "FAIL ${label}: the window's times do not parse" }
          elseif (($to - $from) -eq [TimeSpan]::FromHours(24)) { "PASS $label" }
          else { "FAIL ${label}: it is $($to - $from)" }
$startText = $startedAt.ToString('o')
$endText = $endedAt.ToString('o')
$label = "window.to is within 60 seconds of $startText, when the harness started, or after it and before $endText, when it ended"
$lines += if ($null -eq $to) { "FAIL ${label}: window.to does not parse" }
          elseif ([Math]::Abs(($to - $startedAt).TotalSeconds) -le 60) { "PASS $label" }
          elseif ($to -ge $startedAt -and $to -le $endedAt) { "PASS $label" }
          else { "FAIL ${label}: it is '$toText'" }

# 7
$label = 'points has 1 to 200 entries'
$lines += if ($points.Count -ge 1 -and $points.Count -le 200) { "PASS $label" }
          else { "FAIL ${label}: it has $($points.Count)" }
$bad = @($points | Where-Object {
        $n = Get-Field $_ 'n'
        if (-not (Test-Integer $n)) { return $true }
        if ($n -le 0) { return $false }
        $avg = Get-Field $_ 'avg'; $min = Get-Field $_ 'min'; $max = Get-Field $_ 'max'
        -not ((Test-Number $avg) -and (Test-Number $min) -and (Test-Number $max) -and $min -le $avg -and $avg -le $max)
    })
$label = 'every point with n above 0 has min <= avg <= max'
$lines += if ($points.Count -eq 0) { "FAIL ${label}: there are no points" }
          elseif ($bad.Count -eq 0) { "PASS $label" }
          else { "FAIL ${label}: $($bad.Count) points do not, the first is $($bad[0] | ConvertTo-Json -Compress)" }

# 8
$truncated = Get-Field $data 'truncated'
$lines += if ($truncated -is [bool] -and -not $truncated) { 'PASS truncated is false' }
          else { "FAIL truncated is false: it is '$truncated'" }
$sum = 0
$sumValid = $true
foreach ($point in $points) {
    $n = Get-Field $point 'n'
    $nulls = Get-Field $point 'nulls'
    if ($null -eq $nulls) { $nulls = 0 }
    if (-not (Test-Integer $n) -or -not (Test-Integer $nulls)) { $sumValid = $false; break }
    $sum += $n + $nulls
}
$samples = Get-Field $dataSummary 'samples'
$label = 'summary.samples equals the sum over points of n plus nulls'
$lines += if ($null -eq $dataSummary) { "FAIL ${label}: summary is missing" }
          elseif (-not $sumValid) { "FAIL ${label}: a point's n or nulls is not an integer" }
          elseif (-not (Test-Integer $samples)) { "FAIL ${label}: summary.samples is '$samples'" }
          elseif ($samples -eq $sum) { "PASS $label" }
          else { "FAIL ${label}: summary.samples is $samples and the sum is $sum" }

# 9
foreach ($key in 'intervalSeconds', 'optimized', 'overridden') {
    $expected = $recorded[$key]
    $actual = Get-Field $collection $key
    $label = "collection.$key is the recorded $($expected.ToString().ToLowerInvariant())"
    $sameType = if ($expected -is [bool]) { $actual -is [bool] } else { Test-Integer $actual }
    $lines += if ($null -eq $collection) { "FAIL ${label}: collection is missing" }
              elseif ($sameType -and $actual -eq $expected) { "PASS $label" }
              else { "FAIL ${label}: it is '$actual'" }
}

$lines

if ($lines -like 'FAIL *') { exit 1 }

# --- Save. The notes are for the proof; they are not assertions.
& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath $profilePath `
    -ResultPath "$root/specs/013-get-performance-data/tests/results/test-performance-data-happy.json" `
    -Test test-performance-data-happy -Assertions $lines `
    -Notes @{
        samples               = $samples
        nullSamples           = Get-Field $dataSummary 'nullSamples'
        points                = $points.Count
        bucket                = Get-Field $data 'bucket'
        medianIntervalSeconds = Get-Field $dataSummary 'medianIntervalSeconds'
        gaps                  = @(Get-Items (Get-Field $data 'gaps')).Count
        mayStillArrive        = Get-Field $data 'mayStillArrive'
    }
exit $LASTEXITCODE
