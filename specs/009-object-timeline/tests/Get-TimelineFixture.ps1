<#
.SYNOPSIS
    Records the story 009 object timeline fixture from SCOM. It only reads SCOM.
.DESCRIPTION
    The owner makes the five fixture entries by hand in the lab (specs/009-object-timeline/quickstart.md,
    step 1): a maintenance window on the target (AGENT01's computer, or Cookdown.Lab.Fixtures.Computer01), a task run, an alert and a collected event.
    This script then reads each one back from SCOM and writes tests/fixtures/local/expected-object-timeline.json:
    - the fixture alert and its object, the timeline's target, with the target's TimeAdded;
    - the target's newest top-monitor health change at or after -Since;
    - the target's own row of the fixture maintenance window (comment 'Cookdown story 009 fixture');
    - the task run with -TaskBatchId on the target or an object it hosts;
    - the newest collected event with -EventNumber and -EventPublisher on the target or an object it hosts.

    It calls only reading members: it starts, stops, runs, inserts and updates nothing. Run it after
    each new fixture. It is never run by a build or a test script. A missing entry stops it with
    FAIL <reason>, and it writes nothing.

    It also prints lab checks L4 (the target's MaintenanceModeLastModified beside the window's
    ScheduledEndTime and EndTime) and L5 (each recorded time with its returned Kind, beside -Since).

    -Since is UTC. A value that parses as local time (for example one ending in Z) is converted to UTC.

    Run inside tools/scom/Invoke-ScomPowerShell.ps1 (Windows PowerShell 5.1 with OperationsManager).
    It connects as the Windows user, or with SCOM_USERNAME and SCOM_PASSWORD when both are set, as
    specs/008-workflow-details/tests/Set-KnowledgeFixture.ps1 does.
    Contracts: specs/009-object-timeline/research.md R15 and R16, tests/fixtures/README.md (Object timeline).
.EXAMPLE
    .\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\009-object-timeline\tests\Get-TimelineFixture.ps1 -ManagementServer <management server> -AlertId <alert GUID> -TaskBatchId <batch GUID> -EventNumber <number> -EventPublisher '<publisher>' -Since '<fixtureMadeAt>' }
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $ManagementServer,
    [Parameter(Mandatory)] [guid] $AlertId,
    [Parameter(Mandatory)] [guid] $TaskBatchId,
    [Parameter(Mandatory)] [int] $EventNumber,
    [Parameter(Mandatory)] [string] $EventPublisher,
    [Parameter(Mandatory)] [DateTime] $Since
)

$ErrorActionPreference = 'Stop'

$MaintenanceComment = 'Cookdown story 009 fixture'
$Words = @{ 0 = 'Not monitored'; 1 = 'Healthy'; 2 = 'Warning'; 3 = 'Critical' }
$Invariant = [Globalization.CultureInfo]::InvariantCulture

$root = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
$localDir = Join-Path $root 'tests\fixtures\local'
$alertsPath = Join-Path $localDir 'expected-alert-details.json'
$outputPath = Join-Path $localDir 'expected-object-timeline.json'

function Stop-Fixture([string] $Reason) {
    "FAIL $Reason"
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

# --- Guards that need no connection.
$sinceKind = $Since.Kind
$sinceUtc = if ($Since.Kind -eq 'Local') { $Since.ToUniversalTime() } else { [DateTime]::SpecifyKind($Since, 'Utc') }

if (-not (Test-Path -LiteralPath $alertsPath -PathType Leaf)) {
    Stop-Fixture 'guard: tests/fixtures/local/expected-alert-details.json does not exist. See tests/fixtures/README.md (Alert details).'
}
try { $alerts = Get-Content -Raw -LiteralPath $alertsPath | ConvertFrom-Json }
catch { Stop-Fixture 'guard: tests/fixtures/local/expected-alert-details.json is not valid JSON.' }
$notFoundAlertId = [guid]::Empty
if (-not [guid]::TryParse([string]$alerts.monitorAlert.id, [ref]$notFoundAlertId)) {
    Stop-Fixture 'guard: monitorAlert.id in expected-alert-details.json is missing or not a GUID.'
}

# --- SDK. GetTaskResultsByBatchId and TaskRuntime live in Microsoft.EnterpriseManagement.Runtime.dll.
$runtimeLoaded = @([AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { $_.GetName().Name -eq 'Microsoft.EnterpriseManagement.Runtime' }).Count -gt 0
if (-not $runtimeLoaded) {
    if ([string]::IsNullOrWhiteSpace($env:SCOM_SDK_PATH)) { Stop-Fixture 'sdk: set SCOM_SDK_PATH, or run inside tools/scom/Invoke-ScomPowerShell.ps1.' }
    $runtimePath = Join-Path $env:SCOM_SDK_PATH 'Microsoft.EnterpriseManagement.Runtime.dll'
    if (-not (Test-Path -LiteralPath $runtimePath -PathType Leaf)) { Stop-Fixture "sdk: $runtimePath does not exist." }
    [void][Reflection.Assembly]::LoadFrom($runtimePath)
}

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
# ManagementGroup.Monitoring hides a base-class property of the same name, so take the declared one.
$monitoring = [Microsoft.EnterpriseManagement.ManagementGroup].GetProperty('Monitoring', [Reflection.BindingFlags]'Public, Instance, DeclaredOnly').GetValue($group)

# --- Alert.
$alert = $null
try { $alert = $group.OperationalData.GetMonitoringAlert($AlertId) }
catch { Stop-Fixture "alert: no alert with ID $AlertId could be read: $($_.Exception.Message)" }
if ($null -eq $alert) { Stop-Fixture "alert: no alert has ID $AlertId." }
$alertRaisedRaw = $alert.TimeRaised
$alertRaised = ConvertTo-ScomUtc $alertRaisedRaw
if ($alertRaised -lt $sinceUtc) { Stop-Fixture "alert: $AlertId was raised at $(Format-Utc $alertRaised), before -Since $(Format-Utc $sinceUtc)." }
$targetId = [guid]$alert.MonitoringObjectId

# --- Target and set.
$eo = [Microsoft.EnterpriseManagement.IEntityObjectsManagement]
$pmo = [Microsoft.EnterpriseManagement.Monitoring.PartialMonitoringObject]
$qo = [Microsoft.EnterpriseManagement.Common.ObjectQueryOptions]   # passed through [Activator]: a script block's output would be enumerated to nothing
$deep = [Microsoft.EnterpriseManagement.Common.TraversalDepth]::Recursive

$target = $null
try {
    $get = @($eo.GetMethods() | Where-Object { $_.Name -eq 'GetObject' -and $_.IsGenericMethodDefinition -and $_.GetParameters().Count -eq 2 -and $_.GetParameters()[0].ParameterType -eq [guid] })[0].MakeGenericMethod($pmo)
    $target = $get.Invoke($group.EntityObjects, [object[]]@($targetId, [Activator]::CreateInstance($qo)))
}
catch { Stop-Fixture "target: the alert's object $targetId could not be loaded: $($_.Exception.Message)" }
if ($null -eq $target) { Stop-Fixture "target: the alert's object $targetId could not be loaded." }
$firstAddedRaw = $target.TimeAdded

try {
    $where = @($eo.GetMethods() | Where-Object { $_.Name -eq 'GetRelationshipObjectsWhereSource' -and $_.GetParameters().Count -eq 5 -and $_.GetParameters()[1].ParameterType.Name -eq 'ManagementPackRelationship' })[0].MakeGenericMethod($pmo)
    $hostingRel = $group.EntityTypes.GetRelationshipClass([Microsoft.EnterpriseManagement.Configuration.SystemRelationship]::Hosting)
    $edges = @($where.Invoke($group.EntityObjects, [object[]]@($targetId, $hostingRel, [Microsoft.EnterpriseManagement.Configuration.DerivedClassTraversalDepth]::Recursive, $deep, [Activator]::CreateInstance($qo))) | Where-Object { -not $_.IsDeleted })
}
catch { Stop-Fixture "set: the hosting read from $targetId failed: $($_.Exception.Message)" }
if ($null -eq $edges) { Stop-Fixture "set: the hosting read from $targetId failed." }
$set = @{ "$targetId" = $true }; $grew = $true
while ($grew) {
    $grew = $false
    foreach ($e in $edges) {
        if ($set["$($e.SourceObject.Id)"] -and -not $set["$($e.TargetObject.Id)"]) { $set["$($e.TargetObject.Id)"] = $true; $grew = $true }
    }
}
"SET $($set.Count) objects from $targetId ($($edges.Count) hosting edges)"

# --- healthChange.
$change = $null
try {
    $entityState = @($monitoring.GetMonitors([Microsoft.EnterpriseManagement.Configuration.ManagementPackMonitorCriteria]::new("Name = 'System.Health.EntityState'")))[0]
    $state = @($target.GetMonitoringStates([Microsoft.EnterpriseManagement.Configuration.ManagementPackMonitor[]]@($entityState)))[0]
    $change = @($state.GetStateChangeEvents() |
        Where-Object { (ConvertTo-ScomUtc $_.TimeGenerated) -ge $sinceUtc } |
        Sort-Object { (ConvertTo-ScomUtc $_.TimeGenerated) } -Descending) | Select-Object -First 1
}
catch { Stop-Fixture "healthChange: the state change read failed: $($_.Exception.Message)" }
if ($null -eq $change) { Stop-Fixture "healthChange: the target has no System.Health.EntityState change at or after $(Format-Utc $sinceUtc)." }
$healthRaw = $change.TimeGenerated
$healthState = $Words[[int]$change.NewHealthState]

# --- Maintenance, and L4.
$window = $null
try {
    $window = @($target.GetMaintenanceWindowHistory() |
        Where-Object { $_.Comments -eq $MaintenanceComment -and (ConvertTo-ScomUtc $_.StartTime) -ge $sinceUtc -and $null -ne $_.EndTime } |
        Sort-Object { (ConvertTo-ScomUtc $_.StartTime) } -Descending) | Select-Object -First 1
}
catch { Stop-Fixture "maintenance: the maintenance history read failed: $($_.Exception.Message)" }
if ($null -eq $window) { Stop-Fixture "maintenance: the target has no ended window with the comment '$MaintenanceComment' started at or after $(Format-Utc $sinceUtc)." }
$maintenanceStartRaw = $window.StartTime
$maintenanceEndRaw = [DateTime]$window.EndTime
$scheduledEndRaw = [DateTime]$window.ScheduledEndTime
if ((ConvertTo-ScomUtc $maintenanceEndRaw) -lt (ConvertTo-ScomUtc $scheduledEndRaw)) {
    Stop-Fixture 'maintenance: ended by hand; L4 needs it to reach its scheduled end.'
}
$stamp = $target.MaintenanceModeLastModified
$stampText = if ($null -eq $stamp) { 'null' } else { Format-Utc (ConvertTo-ScomUtc ([DateTime]$stamp)) }
"L4: MaintenanceModeLastModified=$stampText ScheduledEndTime=$(Format-Utc (ConvertTo-ScomUtc $scheduledEndRaw)) EndTime=$(Format-Utc (ConvertTo-ScomUtc $maintenanceEndRaw))"

# --- taskRun.
$task = $null
try {
    $task = @($group.TaskRuntime.GetTaskResultsByBatchId($TaskBatchId) |
        Where-Object { $set.ContainsKey("$($_.TargetObjectId)") } |
        Sort-Object { (ConvertTo-ScomUtc $_.TimeScheduled) } -Descending) | Select-Object -First 1
}
catch { Stop-Fixture "taskRun: the task result read failed: $($_.Exception.Message)" }
if ($null -eq $task) { Stop-Fixture "taskRun: batch $TaskBatchId has no run on the target or an object it hosts." }
$taskRaw = $task.TimeScheduled
$taskObjectId = [guid]$task.TargetObjectId

# --- event.
$publisherLiteral = $EventPublisher.Replace("'", "''")
$sinceLiteral = $sinceUtc.ToString("yyyy-MM-dd'T'HH:mm:ss", $Invariant)
$collected = $null
try {
    $criteria = [Microsoft.EnterpriseManagement.Monitoring.MonitoringEventCriteria]::new("TimeGenerated >= '$sinceLiteral' AND Number = $EventNumber AND PublisherName = '$publisherLiteral'")
    $reader = $group.OperationalData.GetMonitoringEventReader($targetId, $criteria, [Microsoft.EnterpriseManagement.Common.TraversalDepth]::Recursive)
    $rows = New-Object System.Collections.Generic.List[object]
    try { while ($reader.Read()) { $rows.Add($reader.GetMonitoringEvent()) } }
    finally { $reader.Dispose() }
    $collected = @($rows | Where-Object { $set.ContainsKey("$($_.MonitoringObjectId)") } |
        Sort-Object { (ConvertTo-ScomUtc $_.TimeGenerated) } -Descending) | Select-Object -First 1
}
catch { Stop-Fixture "event: the event read failed: $($_.Exception.Message)" }
if ($null -eq $collected) { Stop-Fixture "event: no event $EventNumber from '$EventPublisher' at or after $(Format-Utc $sinceUtc) on the target or an object it hosts." }
$eventRaw = $collected.TimeGenerated
$eventObjectId = [guid]$collected.MonitoringObjectId

# --- L5.
"L5: Since=$(Format-Utc $sinceUtc) (parameter Kind $sinceKind)"
foreach ($pair in @(
        @('alertRaised', $alertRaisedRaw), @('firstAdded', $firstAddedRaw), @('healthChange', $healthRaw),
        @('maintenanceStarted', $maintenanceStartRaw), @('maintenanceEnded', $maintenanceEndRaw),
        @('taskRun', $taskRaw), @('event', $eventRaw))) {
    'L5: {0}={1} Kind={2}' -f $pair[0], (Format-Utc (ConvertTo-ScomUtc $pair[1])), $pair[1].Kind
}

# --- Write.
$targetText = $targetId.ToString('D')
$record = [ordered]@{
    fixtureMadeAt   = Format-Utc $sinceUtc
    alertId         = $AlertId.ToString('D')
    targetObjectId  = $targetText
    firstAdded      = Format-Utc (ConvertTo-ScomUtc $firstAddedRaw)
    entries         = @(
        [ordered]@{ source = 'alerts'; kind = 'alertRaised'; time = Format-Utc $alertRaised; objectId = $targetText; alertId = $AlertId.ToString('D') }
        [ordered]@{ source = 'stateChanges'; kind = 'healthChange'; time = Format-Utc (ConvertTo-ScomUtc $healthRaw); objectId = $targetText; newState = $healthState }
        [ordered]@{ source = 'maintenance'; kind = 'maintenanceStarted'; time = Format-Utc (ConvertTo-ScomUtc $maintenanceStartRaw); objectId = $targetText }
        [ordered]@{ source = 'maintenance'; kind = 'maintenanceEnded'; time = Format-Utc (ConvertTo-ScomUtc $maintenanceEndRaw); objectId = $targetText }
        [ordered]@{ source = 'tasks'; kind = 'taskRun'; time = Format-Utc (ConvertTo-ScomUtc $taskRaw); objectId = $taskObjectId.ToString('D') }
        [ordered]@{ source = 'events'; kind = 'event'; time = Format-Utc (ConvertTo-ScomUtc $eventRaw); objectId = $eventObjectId.ToString('D'); number = [int]$collected.Number; publisher = [string]$collected.PublisherName }
    )
    notFoundAlertId = $notFoundAlertId.ToString('D')
}
if (-not (Test-Path -LiteralPath $localDir)) { [void](New-Item -ItemType Directory -Path $localDir) }
$json = $record | ConvertTo-Json -Depth 4
[IO.File]::WriteAllText($outputPath, $json, (New-Object Text.UTF8Encoding($false)))
$json
'PASS fixture recorded; wrote tests/fixtures/local/expected-object-timeline.json'
exit 0
