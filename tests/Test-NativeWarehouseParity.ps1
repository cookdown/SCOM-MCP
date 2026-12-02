#Requires -Version 7.4
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/ScomLabNativeWarehouse.ps1"

function New-Sample([string] $Timestamp, [double] $Value) {
    @{ timestampUtc = $Timestamp; value = $Value }
}

$newer = '2026-11-01T02:00:00.003Z'
$older = '2026-11-01T01:00:00Z'
$oldest = '2026-11-01T00:00:00Z'
$nativeTimes = @(([DateTimeOffset] $newer).UtcTicks, ([DateTimeOffset] $older).UtcTicks, ([DateTimeOffset] $older).UtcTicks)
$readCount = {
    param($row)
    if ($row.identity[0] -ceq 'TEST-01' -and $null -eq $row.identity[1] -and
        $row.identity[2] -ceq 'Processor' -and $row.identity[3] -ceq '% Processor Time' -and $row.identity[4] -ceq '_Total') {
        if ($row.utc.Ticks -eq $nativeTimes[0] -and $row.value -eq 47.25) { return 1 }
        if ($row.utc.Ticks -eq $nativeTimes[1] -and $row.value -eq 23.5) { return 2 }
    }
    if ($row.identity[0] -ceq 'TEST-02' -and $null -eq $row.identity[1] -and
        $row.identity[2] -ceq 'Processor' -and $row.identity[3] -ceq '% Processor Time' -and $row.identity[4] -ceq '_Total' -and
        $row.utc.Ticks -eq $nativeTimes[1] -and $row.value -eq 16.125) { return 1 }
    0
}

$first = @{ entity = 'TEST-01'; entityPath = $null; objectName = 'Processor'; counterName = '% Processor Time'; instanceName = '_Total' }
$second = $first.Clone()
$second.entity = 'TEST-02'
$selected = $first.Clone()
$selected.samples = @((New-Sample $older 23.5), (New-Sample $newer 47.25))
$history = @{ series = @($selected); sampleCount = 2; truncated = $true }
if (-not (Test-ScomLabWarehouseSampleParity $history $nativeTimes 2 $readCount)) { throw 'The first valid tie row was rejected.' }

$selected.samples = @((New-Sample $newer 47.25))
$second.samples = @((New-Sample $older 16.125))
$history.series = @($selected, $second)
if (-not (Test-ScomLabWarehouseSampleParity $history $nativeTimes 2 $readCount)) { throw 'Another valid tie selection was rejected.' }

$selected.samples = @((New-Sample $older 23.5), (New-Sample $older 23.5), (New-Sample $newer 47.25))
$history = @{ series = @($selected); sampleCount = 3; truncated = $false }
if (-not (Test-ScomLabWarehouseSampleParity $history $nativeTimes 3 $readCount)) { throw 'Real duplicate rows at one timestamp were rejected.' }

$bad = @(
    @{ label = 'reused duplicate'; samples = @((New-Sample $newer 47.25), (New-Sample $newer 47.25)); modified = @{} }
    @{ label = 'timestamp outside newest rows'; samples = @((New-Sample $oldest 23.5), (New-Sample $newer 47.25)); modified = @{} }
    @{ label = 'wrong value'; samples = @((New-Sample $older 23.50001), (New-Sample $newer 47.25)); modified = @{} }
    @{ label = 'wrong entity identity'; samples = @((New-Sample $older 23.5), (New-Sample $newer 47.25)); modified = @{ entity = 'test-01' } }
    @{ label = 'empty path instead of NULL'; samples = @((New-Sample $older 23.5), (New-Sample $newer 47.25)); modified = @{ entityPath = '' } }
    @{ label = 'unordered samples'; samples = @((New-Sample $newer 47.25), (New-Sample $older 23.5)); modified = @{} }
)
foreach ($case in $bad) {
    $series = $first.Clone()
    foreach ($key in $case.modified.Keys) { $series[$key] = $case.modified[$key] }
    $series.samples = $case.samples
    $history = @{ series = @($series); sampleCount = 2; truncated = $true }
    $recent = if ($case.label -eq 'reused duplicate') { @($nativeTimes[0], $nativeTimes[0], $nativeTimes[1]) } else { $nativeTimes }
    if (Test-ScomLabWarehouseSampleParity $history $recent 2 $readCount) { throw "Accepted $($case.label)." }
}
$history.truncated = $false
$history.series[0].samples = @((New-Sample $older 23.5), (New-Sample $newer 47.25))
if (Test-ScomLabWarehouseSampleParity $history $nativeTimes 2 $readCount) { throw 'Accepted an incorrect truncation flag.' }
$empty = @{ series = @(); sampleCount = 0; truncated = $false }
if (Test-ScomLabWarehouseSampleParity $empty @() 2 $readCount) { throw 'Accepted an empty positive fixture.' }

$explicit = New-ScomLabNativeWarehouseConnectionString 'example.invalid' 'TestWarehouse' ''
if (-not ([System.Data.SqlClient.SqlConnectionStringBuilder]::new($explicit))['Integrated Security']) {
    throw 'The explicit SQL target did not enable integrated authentication.'
}
try {
    [void] (New-ScomLabNativeWarehouseConnectionString '' '' 'Server=example.invalid;Database=TestWarehouse;User ID=toy')
    throw 'Accepted SQL authentication.'
} catch {
    if ($_.Exception.Message -notmatch 'integrated Windows authentication') { throw }
}
Write-Output 'Passed native warehouse comparison checks for ties, duplicate multiplicity, identity, timestamps, values, truncation and integrated authentication.'
