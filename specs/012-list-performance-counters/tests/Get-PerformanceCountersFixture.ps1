<#
.SYNOPSIS
    Records the story 012 performance counters fixture from SCOM. It only reads SCOM.
.DESCRIPTION
    The fixture is existing lab content on SQL01: a Reporting Services instance (-ObjectId), its
    computer, the computer's operating system and the computer's master database. This script reads
    each value back from SCOM and writes tests/fixtures/local/expected-performance-counters.json:
    - objectId: the Reporting Services instance, which must be of class
      Microsoft.SQLServer.ReportingServices.Windows.Instance;
    - computerId: the top of its hosting chain, walked one level at a time, which must be a System.Computer;
    - operatingSystemId: the one Microsoft.Windows.OperatingSystem the computer hosts;
    - masterDatabaseId: the one Microsoft.SQLServer.Windows.Database named master in the computer's
      containment subtree;
    - ssrsSeriesId: objectId's series SQL RS Instance \ Memory Used By Other Processes (%);
    - osSeriesId: operatingSystemId's series Memory \ Available MBytes;
    - recordedAt: when the script ran, UTC.

    It also runs lab checks L1 (each series has at least one sample in the last 24 hours; it prints
    each count and the newest sample time) and L2 (the computer is not in maintenance).

    It calls only reading members: it starts, inserts and updates nothing. Run it before each happy
    run. It is never run by a build or a test script. A missing or ambiguous value, an L1 failure or
    an L2 failure stops it with FAIL <reason>, and it writes nothing.

    Run inside tools/scom/Invoke-ScomPowerShell.ps1 (Windows PowerShell 5.1 with OperationsManager).
    It connects as the Windows user, or with SCOM_USERNAME and SCOM_PASSWORD when both are set, as
    specs/009-object-timeline/tests/Get-TimelineFixture.ps1 does.
    Contracts: specs/012-list-performance-counters/research.md R12, tests/fixtures/README.md (Performance counters).
.EXAMPLE
    .\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\012-list-performance-counters\tests\Get-PerformanceCountersFixture.ps1 -ManagementServer <management server> -ObjectId 74c4f1e5-b78f-f62a-c4c5-86e06d817335 }
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $ManagementServer,
    [Parameter(Mandatory)] [guid] $ObjectId
)

$ErrorActionPreference = 'Stop'

$SsrsClassName = 'Microsoft.SQLServer.ReportingServices.Windows.Instance'
$ComputerClassName = 'System.Computer'
$OsClassName = 'Microsoft.Windows.OperatingSystem'
$DatabaseClassName = 'Microsoft.SQLServer.Windows.Database'
$MasterName = 'master'
$SsrsSeries = @{ ObjectName = 'SQL RS Instance'; CounterName = 'Memory Used By Other Processes (%)' }
$OsSeries = @{ ObjectName = 'Memory'; CounterName = 'Available MBytes' }
$FreshnessHours = 24          # PerformanceCounterLimits.FreshnessHours
$MaximumSamplesRead = 9999    # PerformanceCounterLimits.MaximumSamplesRead
$Invariant = [Globalization.CultureInfo]::InvariantCulture

$root = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
$localDir = Join-Path $root 'tests\fixtures\local'
$outputPath = Join-Path $localDir 'expected-performance-counters.json'

# Write-Host, not the output stream: a FAIL inside a function whose output is assigned must still be seen.
function Stop-Fixture([string] $Reason) {
    Write-Host "FAIL $Reason"
    exit 1
}

# SCOM returns UTC times with Kind Unspecified; this forces the kind without moving the ticks, as ScomValues.AsScomUtc does.
function ConvertTo-ScomUtc([DateTime] $Value) {
    switch ($Value.Kind) {
        'Unspecified' { return [DateTime]::SpecifyKind($Value, 'Utc') }
        'Local' { return $Value.ToUniversalTime() }
        default { return $Value }
    }
}

function Format-Utc([DateTime] $t) {
    return [DateTime]::SpecifyKind($t, 'Utc').ToString("yyyy-MM-dd'T'HH:mm:ss.FFFFFFF'Z'", $Invariant)
}

$recordedAt = [DateTime]::UtcNow

# --- Connect.
if ($env:SCOM_USERNAME -and $env:SCOM_PASSWORD) {
    $secure = ConvertTo-SecureString $env:SCOM_PASSWORD -AsPlainText -Force
    $credential = New-Object System.Management.Automation.PSCredential($env:SCOM_USERNAME, $secure)
    New-SCOMManagementGroupConnection -ComputerName $ManagementServer -Credential $credential
}
else {
    New-SCOMManagementGroupConnection -ComputerName $ManagementServer
}
$group = Get-SCOMManagementGroup

$eo = [Microsoft.EnterpriseManagement.IEntityObjectsManagement]
$pmo = [Microsoft.EnterpriseManagement.Monitoring.PartialMonitoringObject]
$qo = [Microsoft.EnterpriseManagement.Common.ObjectQueryOptions]   # passed through [Activator]: a script block's output would be enumerated to nothing
$derived = [Microsoft.EnterpriseManagement.Configuration.DerivedClassTraversalDepth]::Recursive
$oneLevel = [Microsoft.EnterpriseManagement.Common.TraversalDepth]::OneLevel
$deep = [Microsoft.EnterpriseManagement.Common.TraversalDepth]::Recursive

function Get-RelationshipMethod([string] $Name) {
    return @($eo.GetMethods() | Where-Object {
            $_.Name -eq $Name -and $_.IsGenericMethodDefinition -and $_.GetParameters().Count -eq 5 -and
            $_.GetParameters()[0].ParameterType -eq [guid] -and $_.GetParameters()[1].ParameterType.Name -eq 'ManagementPackRelationship'
        })[0].MakeGenericMethod($pmo)
}

function Read-Relationships($Method, [guid] $Id, $Relationship, $Depth) {
    return @($Method.Invoke($group.EntityObjects, [object[]]@($Id, $Relationship, $derived, $Depth, [Activator]::CreateInstance($qo))) | Where-Object { -not $_.IsDeleted })
}

# --- Classes, by name.
function Get-ClassByName([string] $Name) {
    $found = $null
    try { $found = @($group.EntityTypes.GetClasses([Microsoft.EnterpriseManagement.Configuration.ManagementPackClassCriteria]::new("Name = '$Name'"))) }
    catch { Stop-Fixture "classes: the lookup of $Name failed: $($_.Exception.Message)" }
    if ($found.Count -ne 1) { Stop-Fixture "classes: $($found.Count) classes are named $Name; expected 1." }
    return $found[0]
}
$ssrsClass = Get-ClassByName $SsrsClassName
$computerClass = Get-ClassByName $ComputerClassName
$osClass = Get-ClassByName $OsClassName
$databaseClass = Get-ClassByName $DatabaseClassName

# --- objectId.
$item = $null
try {
    $get = @($eo.GetMethods() | Where-Object { $_.Name -eq 'GetObject' -and $_.IsGenericMethodDefinition -and $_.GetParameters().Count -eq 2 -and $_.GetParameters()[0].ParameterType -eq [guid] })[0].MakeGenericMethod($pmo)
    $item = $get.Invoke($group.EntityObjects, [object[]]@($ObjectId, [Activator]::CreateInstance($qo)))
}
catch { Stop-Fixture "objectId: the object $ObjectId could not be loaded: $($_.Exception.Message)" }
if ($null -eq $item) { Stop-Fixture "objectId: the object $ObjectId could not be loaded." }
if (-not $item.IsInstanceOf($ssrsClass)) { Stop-Fixture "objectId: $ObjectId ($($item.DisplayName)) is not a $SsrsClassName." }
"objectId=$($ObjectId.ToString('D')) ($($item.DisplayName)): loaded with GetObject, an instance of $SsrsClassName"

# --- computerId: the hosting walk, one level at a time (research R2).
$hostingRel = $group.EntityTypes.GetRelationshipClass([Microsoft.EnterpriseManagement.Configuration.SystemRelationship]::Hosting)
$containmentRel = $group.EntityTypes.GetRelationshipClass([Microsoft.EnterpriseManagement.Configuration.SystemRelationship]::Containment)
$whereTarget = Get-RelationshipMethod 'GetRelationshipObjectsWhereTarget'
$whereSource = Get-RelationshipMethod 'GetRelationshipObjectsWhereSource'

$top = $item; $seen = @{ "$($item.Id)" = $true }; $hops = 0
while ($true) {
    $parents = $null
    try { $parents = @(Read-Relationships $whereTarget $top.Id $hostingRel $oneLevel) }
    catch { Stop-Fixture "computerId: the hosting read on $($top.Id) failed: $($_.Exception.Message)" }
    if ($parents.Count -eq 0) { break }
    if ($parents.Count -gt 1) { Stop-Fixture "computerId: $($top.Id) has $($parents.Count) hosting parents; expected 1." }
    $next = $parents[0].SourceObject
    if ($seen["$($next.Id)"]) { Stop-Fixture "computerId: the hosting walk met $($next.Id) twice." }
    $seen["$($next.Id)"] = $true; $top = $next; $hops++
}
if (-not $top.IsInstanceOf($computerClass)) { Stop-Fixture "computerId: the top-level host $($top.Id) ($($top.DisplayName)) is not a $ComputerClassName." }
$computer = $top
$computerId = [guid]$computer.Id
"computerId=$($computerId.ToString('D')) ($($computer.DisplayName)): the top-level host after $hops hosting hop(s), a $ComputerClassName"

# --- operatingSystemId: one level down the computer's hosting.
$hosted = $null
try { $hosted = @(Read-Relationships $whereSource $computerId $hostingRel $oneLevel) }
catch { Stop-Fixture "operatingSystemId: the hosted-objects read on $computerId failed: $($_.Exception.Message)" }
$systems = @($hosted | ForEach-Object { $_.TargetObject } | Where-Object { $_.IsInstanceOf($osClass) } | Sort-Object { "$($_.Id)" } -Unique)
if ($systems.Count -ne 1) { Stop-Fixture "operatingSystemId: the computer hosts $($systems.Count) $OsClassName objects; expected 1." }
$operatingSystemId = [guid]$systems[0].Id
"operatingSystemId=$($operatingSystemId.ToString('D')) ($($systems[0].DisplayName)): the one $OsClassName among the computer's $($hosted.Count) hosted objects"

# --- masterDatabaseId: the computer's containment subtree, one recursive read walked from the root (research R3).
$edges = $null
try { $edges = @(Read-Relationships $whereSource $computerId $containmentRel $deep) }
catch { Stop-Fixture "masterDatabaseId: the containment read from $computerId failed: $($_.Exception.Message)" }
$bySource = @{}
foreach ($e in $edges) {
    $key = "$($e.SourceObject.Id)"
    if (-not $bySource.ContainsKey($key)) { $bySource[$key] = New-Object System.Collections.Generic.List[object] }
    $bySource[$key].Add($e.TargetObject)
}
$reached = @{ "$computerId" = $true }; $subtree = New-Object System.Collections.Generic.List[object]
$queue = New-Object System.Collections.Generic.Queue[string]; $queue.Enqueue("$computerId")
while ($queue.Count -gt 0) {
    $current = $queue.Dequeue()
    if (-not $bySource.ContainsKey($current)) { continue }
    foreach ($child in $bySource[$current]) {
        if ($reached["$($child.Id)"]) { continue }
        $reached["$($child.Id)"] = $true; $subtree.Add($child); $queue.Enqueue("$($child.Id)")
    }
}
$masters = @($subtree | Where-Object { $_.DisplayName -eq $MasterName -and $_.IsInstanceOf($databaseClass) })
if ($masters.Count -ne 1) { Stop-Fixture "masterDatabaseId: the computer's containment subtree holds $($masters.Count) $DatabaseClassName objects named $MasterName; expected 1." }
$masterDatabaseId = [guid]$masters[0].Id
"masterDatabaseId=$($masterDatabaseId.ToString('D')) ($($masters[0].DisplayName)): the one $DatabaseClassName named $MasterName among the computer's $($subtree.Count) contained objects"

# --- The series.
function Get-Series([guid] $OwnerId, [hashtable] $Labels, [string] $Key) {
    $rows = New-Object System.Collections.Generic.List[object]
    try {
        $criteria = [Microsoft.EnterpriseManagement.Monitoring.MonitoringPerformanceDataCriteria]::new("MonitoringObjectId = '$($OwnerId.ToString('D'))'")
        $reader = $group.OperationalData.GetMonitoringPerformanceDataReader($criteria)
        try {
            while ($reader.Read()) {
                $row = $reader.GetMonitoringPerformanceData()
                if ($null -eq $row) { break }
                $rows.Add($row)
            }
        }
        finally { $reader.Dispose() }
    }
    catch { Stop-Fixture "${Key}: the series read on $OwnerId failed: $($_.Exception.Message)" }
    $match = @($rows | Where-Object { $_.ObjectName -ceq $Labels.ObjectName -and $_.CounterName -ceq $Labels.CounterName })
    if ($match.Count -ne 1) { Stop-Fixture "${Key}: $OwnerId has $($match.Count) series $($Labels.ObjectName) \ $($Labels.CounterName); expected 1." }
    "$Key=$(([guid]$match[0].Id).ToString('D')): $OwnerId's one series $($Labels.ObjectName) \ $($Labels.CounterName) among its $($rows.Count) series (rule $($match[0].RuleDisplayName))"
    return , $match[0]
}
$ssrsResult = @(Get-Series $ObjectId $SsrsSeries 'ssrsSeriesId'); $ssrsResult[0]; $ssrsRow = $ssrsResult[1]
$osResult = @(Get-Series $operatingSystemId $OsSeries 'osSeriesId'); $osResult[0]; $osRow = $osResult[1]

# --- L1: research R6's whole-second bounds and exact-window filter.
$now = [DateTime]::UtcNow
$windowStart = $now.AddHours(-$FreshnessHours)
$sdkStart = [DateTime]::new($windowStart.Ticks - ($windowStart.Ticks % [TimeSpan]::TicksPerSecond), [DateTimeKind]::Utc)
$sdkEnd = [DateTime]::new($now.Ticks - ($now.Ticks % [TimeSpan]::TicksPerSecond), [DateTimeKind]::Utc).AddSeconds(1)
function Measure-Samples($Row, [string] $Key) {
    $count = 0; $newest = $null; $cut = $false
    try {
        $reader = $Row.GetValueReader($sdkStart, $sdkEnd)
        $reader.BufferSize = $MaximumSamplesRead + 1
        try {
            while ($reader.Read()) {
                $value = $reader.GetMonitoringPerformanceDataValue()
                if ($null -eq $value) { break }
                $sampled = ConvertTo-ScomUtc $value.TimeSampled
                if ($sampled -lt $windowStart -or $sampled -gt $now) { continue }
                if ($count -ge $MaximumSamplesRead) { $cut = $true; break }
                $count++
                if ($null -eq $newest -or $sampled -gt $newest) { $newest = $sampled }
            }
        }
        finally { $reader.Dispose() }
    }
    catch { Stop-Fixture "L1: the sample read on $Key failed: $($_.Exception.Message)" }
    $newestText = if ($null -eq $newest) { 'none' } else { Format-Utc $newest }
    "L1: $Key samples24h=$count newest=$newestText cut=$cut (window $(Format-Utc $windowStart) to $(Format-Utc $now))"
    if ($count -lt 1) { Stop-Fixture "L1: $Key has no sample in the last $FreshnessHours hours. This is the spec's first blocking condition: ask the owner." }
}
Measure-Samples $ssrsRow 'ssrsSeriesId'
Measure-Samples $osRow 'osSeriesId'

# --- L2.
$inMaintenance = $computer.InMaintenanceMode
"L2: computer InMaintenanceMode=$inMaintenance"
if ($inMaintenance) { Stop-Fixture "L2: the computer $computerId ($($computer.DisplayName)) is in maintenance. End story 006's window first, then run this script again." }

# --- Write.
$record = [ordered]@{
    recordedAt        = Format-Utc $recordedAt
    objectId          = $ObjectId.ToString('D')
    computerId        = $computerId.ToString('D')
    operatingSystemId = $operatingSystemId.ToString('D')
    masterDatabaseId  = $masterDatabaseId.ToString('D')
    ssrsSeriesId      = ([guid]$ssrsRow.Id).ToString('D')
    osSeriesId        = ([guid]$osRow.Id).ToString('D')
}
if (-not (Test-Path -LiteralPath $localDir)) { [void](New-Item -ItemType Directory -Path $localDir) }
$json = $record | ConvertTo-Json -Depth 2
[IO.File]::WriteAllText($outputPath, $json, (New-Object Text.UTF8Encoding($false)))
$json
'PASS fixture recorded; wrote tests/fixtures/local/expected-performance-counters.json'
exit 0
