#Requires -Version 7.4
# Development check (not an acceptance check): the reviewed input forms.
# Each call runs the worktree's Release host over stdio through tests/Invoke-McpStdio.ps1.
# Every refused case is decided before SCOM is reached; the two accepted-form cases read SCOM
# once each, read-only. Writes results/dev-check-input-forms.json when every case passes.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[a-zA-Z0-9_-]+$')]
    [string] $Profile,

    [string] $FixturePath,

    [string] $ResultPath
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
if (-not $FixturePath) { $FixturePath = Join-Path $root 'tests/fixtures/local/expected-performance-counters.json' }
if (-not $ResultPath) { $ResultPath = Join-Path $PSScriptRoot 'results/dev-check-input-forms.json' }
$fixture = Get-Content -Raw -LiteralPath $FixturePath | ConvertFrom-Json
$base = @{ objectId = $fixture.objectId; seriesId = $fixture.ssrsSeriesId }
$timeError = '{0} must be an ISO 8601 time in UTC ending in Z, for example 2026-11-19T10:00:00Z.'
$end = [DateTime]::UtcNow.AddMinutes(-5)
$start = $end.AddHours(-1)

$cases = @(
    @{ name = 'culture-shaped from'; args = @{ from = '11/01/2026 01:00:00 GMT' }; error = ($timeError -f 'from') }
    @{ name = 'culture-shaped to'; args = @{ to = '11/01/2026 01:00:00 GMT' }; error = ($timeError -f 'to') }
    @{ name = 'trailing newline'; args = @{ from = '2026-11-19T10:00:00Z' + "`n" }; error = ($timeError -f 'from') }
    @{ name = 'non-zero offset'; args = @{ from = '2026-11-19T10:00:00+01:00' }; error = ($timeError -f 'from') }
    @{ name = 'default-window underflow'; args = @{ to = '0001-01-01T12:00:00Z' }
        error = 'With from omitted, to must be at least 24 hours after 0001-01-01T00:00:00Z. Pass from as well.' }
    @{ name = 'Z accepted'; args = @{ from = $start.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'"); to = $end.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'") }; error = $null }
    @{ name = '+00:00 accepted'; args = @{ from = $start.ToString("yyyy-MM-dd'T'HH:mm:ss'+00:00'"); to = $end.ToString("yyyy-MM-dd'T'HH:mm:ss'+00:00'") }; error = $null }
)

$results = foreach ($case in $cases) {
    $arguments = $base.Clone()
    foreach ($key in $case.args.Keys) { $arguments[$key] = $case.args[$key] }
    $raw = & "$root/tests/Invoke-McpStdio.ps1" -Profile $Profile -Tool scom_get_performance_data -Arguments $arguments -TimeoutSeconds 120 | Out-String
    $result = $raw | ConvertFrom-Json -AsHashtable
    $content = $result.structuredContent
    if ($result.isError) { throw "FAIL $($case.name): an MCP error, not a structured result." }
    if ($case.error) {
        if ($content.error -cne $case.error) { throw "FAIL $($case.name): expected '$($case.error)', got '$($content.error)'." }
        if ($content.ContainsKey('data')) { throw "FAIL $($case.name): data was returned with the error." }
    } else {
        if ($content.error) { throw "FAIL $($case.name): the accepted form was refused: '$($content.error)'." }
        if (-not $content.data -or -not $content.data.window) { throw "FAIL $($case.name): no data window was returned." }
    }
    Write-Host "PASS $($case.name)"
    [ordered]@{ name = $case.name; arguments = $case.args; error = $content.error; window = $content.data.window }
}

$record = [ordered]@{
    test = 'dev-check-input-forms'
    passedAt = [DateTime]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'")
    profile = $Profile
    buildVersion = (Get-Item -LiteralPath (Join-Path $root 'src/CookdownCommunity.Scom.Mcp.Host/bin/Release/net48/cookdown-scom-mcp.exe')).VersionInfo.ProductVersion
    cases = @($results)
}
New-Item -ItemType Directory -Force -Path (Split-Path $ResultPath) | Out-Null
$record | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $ResultPath -Encoding utf8
Write-Host "PASS all $(@($results).Count) cases; wrote $ResultPath"
