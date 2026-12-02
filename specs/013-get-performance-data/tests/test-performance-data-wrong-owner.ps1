#Requires -Version 7
# Story 013 named-failure test: one scom_get_performance_data call through Claude Code with the fixture Reporting
# Services instance as objectId and its computer's operating system's Available MBytes series as seriesId, a
# series that belongs to another object. The error must name the owner.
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
$fixturePath = Join-Path $root 'tests/fixtures/local/expected-performance-counters.json'

# Property read that never throws: $null when the object or the property is missing.
function Get-Field([object] $Object, [string] $Name) {
    if ($null -eq $Object -or $Object -isnot [System.Management.Automation.PSCustomObject]) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

# A GUID from text; $null when the text is not one.
function ConvertTo-Guid([object] $Text) {
    $g = [guid]::Empty
    if ($Text -isnot [string] -or -not [guid]::TryParse($Text, [ref]$g)) { return $null }
    return $g
}

# --- Configuration (contract: Configuration): story 012's objectId, operatingSystemId and osSeriesId.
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
foreach ($key in 'objectId', 'operatingSystemId', 'osSeriesId') {
    $ids[$key] = ConvertTo-Guid $fixture[$key]
    if ($null -eq $ids[$key]) {
        "FAIL configuration: $key is missing or not a GUID"
        exit 1
    }
}
# Lower-case D format, as the tool's error texts give IDs.
$objectId = $ids['objectId'].ToString('D')
$ownerId = $ids['operatingSystemId'].ToString('D')
$seriesId = $ids['osSeriesId'].ToString('D')

# --- Run. No from, to or bucket is passed.
$out = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool scom_get_performance_data `
    -Prompt "Call scom_get_performance_data once with objectId set to $objectId and seriesId set to $seriesId, then report its result."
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

# --- Assertions (contract: Wrong owner), from the structured result only. The owner's display name is not
# asserted, so a lab whose operating system is named differently still passes.
$results = Get-Field $summary 'results'
$result = if ($null -eq $results) { $null } else { @($results)[0] }
$errorText = Get-Field $result 'error'
$lines = @()

# 1
$toolCalls = Get-Field $summary 'toolCalls'
$lines += if ($toolCalls -eq 1) { 'PASS exactly 1 call' }
          else { "FAIL exactly 1 call: toolCalls is $toolCalls" }

# 2
$mcpErrors = Get-Field $summary 'mcpErrors'
$lines += if ($null -ne $mcpErrors -and $mcpErrors -eq 0) { 'PASS no MCP errors' }
          else { "FAIL no MCP errors: mcpErrors is $mcpErrors" }

# 3: the owner in lower-case D format, exactly; the series and the object ignoring case.
$label = "error names the owner $ownerId, the series $seriesId and the object $objectId"
$lines += if ($null -eq $result) { "FAIL ${label}: the call returned no result" }
          elseif ($errorText -isnot [string]) { "FAIL ${label}: error is missing" }
          elseif (-not $errorText.Contains($ownerId, [StringComparison]::Ordinal)) { "FAIL ${label}: it does not contain $ownerId in lower-case D format: '$errorText'" }
          elseif (-not $errorText.Contains($seriesId, [StringComparison]::OrdinalIgnoreCase)) { "FAIL ${label}: it does not contain $seriesId`: '$errorText'" }
          elseif (-not $errorText.Contains($objectId, [StringComparison]::OrdinalIgnoreCase)) { "FAIL ${label}: it does not contain $objectId`: '$errorText'" }
          else { "PASS $label" }

# 4: the wrong-owner text's frame, so a generic failure that happens to mention the GUIDs does not pass.
$label = "error starts with 'Series ' and contains 'Call again with that objectId.'"
$lines += if ($errorText -isnot [string]) { "FAIL ${label}: error is missing" }
          elseif (-not $errorText.StartsWith('Series ', [StringComparison]::Ordinal)) { "FAIL ${label}: it is '$errorText'" }
          elseif (-not $errorText.Contains('Call again with that objectId.', [StringComparison]::Ordinal)) { "FAIL ${label}: it is '$errorText'" }
          else { "PASS $label" }

# 5
$lines += if ($null -eq $result) { 'FAIL no data: the call returned no result' }
          elseif ($null -eq $result.PSObject.Properties['data']) { 'PASS no data' }
          else { 'FAIL no data: data is present' }

$lines

if ($lines -like 'FAIL *') { exit 1 }

# --- Save.
& "$root/tests/Save-McpTestResult.ps1" -Summary $summary -ProfilePath $profilePath `
    -ResultPath "$root/specs/013-get-performance-data/tests/results/test-performance-data-wrong-owner.json" `
    -Test test-performance-data-wrong-owner -Assertions $lines `
    -Notes @{ objectId = $objectId; seriesId = $seriesId; ownerId = $ownerId }
exit $LASTEXITCODE
