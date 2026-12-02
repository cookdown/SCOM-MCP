<#
.SYNOPSIS
    Makes the story 009 object timeline fixture on Cookdown.Lab.Fixtures.Computer01, then records it.
    A lab write with -AllowLabWrite.
.DESCRIPTION
    The scripted version of specs/009-object-timeline/quickstart.md step 1, on the route L1 chose
    (research R15): every entry is on Cookdown.Lab.Fixtures.Computer01 itself. It runs in two phases,
    because the maintenance window must reach its scheduled end on its own (lab check L4).

    -Phase Start
        Notes fixtureMadeAt, then puts the target into maintenance for 5 minutes, with its contained
        objects, reason Planned other and the comment 'Cookdown story 009 fixture'. It saves the run
        to tests/fixtures/local/timeline-fixture-run.json and prints when Finish may run.

    -Phase Finish
        Run it once the window has ended. It checks the window ended on its own, then:
        - runs the Get Monitor State task on the target and waits for its result (the task run);
        - sends SDK events 9101 then 9100, so the target's top monitor changes health outside
          maintenance (the health change);
        - sends SDK event 9001 with a message unique to this run. The pack raises a new rule alert
          from it and collects the same event (the alert and the collected event);
        - waits for the alert, then runs Get-TimelineFixture.ps1 with the values it noted, which
          records the fixture in tests/fixtures/local/expected-object-timeline.json and prints L4
          and L5.

    Without -AllowLabWrite each phase reads SCOM and prints what it would do, changing nothing.
    It is never run by a build or a test script. Make the fixture within 12 hours before the
    happy-path run.

    Run inside tools/scom/Invoke-ScomPowerShell.ps1 (Windows PowerShell 5.1 with OperationsManager).
    It connects as the Windows user, or with SCOM_USERNAME and SCOM_PASSWORD when both are set.
.EXAMPLE
    .\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\009-object-timeline\tests\Set-TimelineFixture.ps1 -ManagementServer <server> -Phase Start -AllowLabWrite }

    Starts the 5-minute window. About 6 minutes later:

    .\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\009-object-timeline\tests\Set-TimelineFixture.ps1 -ManagementServer <server> -Phase Finish -AllowLabWrite }
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $ManagementServer,
    [Parameter(Mandatory)] [ValidateSet('Start', 'Finish')] [string] $Phase,
    [string] $Object = 'Cookdown.Lab.Fixtures.Computer01',
    [switch] $AllowLabWrite
)

. (Join-Path $PSScriptRoot '..\..\..\tests\fixtures\lab\scripts\LabSetup.Common.ps1')

$Comment = 'Cookdown story 009 fixture'
$MaintenanceMinutes = 5
$Publisher = 'Cookdown.Lab.Fixtures'   # Send-LabFixtureEvent.ps1's publisher, which the pack's rules match
$RunFile = Join-Path $LabRepoRoot 'tests\fixtures\local\timeline-fixture-run.json'
$Utc = { param($t) $t.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture) }

# SCOM returns UTC times with Kind Unspecified; mark them UTC without moving the ticks.
function ConvertTo-ScomUtc($t) {
    if ($null -eq $t) { return $null }
    if ($t.Kind -eq [DateTimeKind]::Local) { return $t.ToUniversalTime() }
    return [DateTime]::SpecifyKind($t, [DateTimeKind]::Utc)
}

function Send-FixtureEvent($Target, [int] $Number, [int] $Level, [string] $Message) {
    $e = New-Object Microsoft.EnterpriseManagement.Monitoring.CustomMonitoringEvent($Publisher, $Number)
    $e.Message = New-Object Microsoft.EnterpriseManagement.Monitoring.CustomMonitoringEventMessage($Message)
    $e.Channel = 'Application'
    $e.LoggingComputer = $env:COMPUTERNAME
    $e.User = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $e.LevelId = $Level
    $e.Parameters.Add('fixture')
    $e.TimeGenerated = [DateTime]::UtcNow
    $Target.InsertCustomMonitoringEvent($e)
    "SENT event $Number at $(& $Utc ([DateTime]::UtcNow))"
}

try { $group = Connect-LabGroup $ManagementServer } catch { Stop-Setup "connect: $($_.Exception.Message)" }

$entity = Get-SCOMClass -Name 'Cookdown.Lab.Fixtures.Entity'
if ($null -eq $entity) { Stop-Setup 'guard: Cookdown.Lab.Fixtures is not installed (Install-LabFixturePacks.ps1).' }
$found = @(Get-SCOMClassInstance -Class $entity | Where-Object { $_.DisplayName -ceq $Object })
if ($found.Count -ne 1) { Stop-Setup "guard: object '$Object' was found $($found.Count) times among Cookdown.Lab.Fixtures objects, not once." }
$target = $found[0]
"TARGET $Object ($($target.Id)) inMaintenance=$($target.InMaintenanceMode)"

if ($Phase -eq 'Start') {
    if ($target.InMaintenanceMode) { Stop-Setup "guard: $Object is already in maintenance; wait for it to end." }
    "PLAN maintenance on $Object and its contained objects for $MaintenanceMinutes minutes, Planned other, '$Comment'"
    if (-not $AllowLabWrite) { Write-PlanOnly; exit 0 }

    # fixtureMadeAt is a whole second, a little before the window starts.
    $now = [DateTime]::UtcNow
    $madeAt = $now.AddTicks(-($now.Ticks % [TimeSpan]::TicksPerSecond)).AddSeconds(-5)
    $end = $now.AddMinutes($MaintenanceMinutes)
    try {
        $target.ScheduleMaintenanceMode($now, $end, [Microsoft.EnterpriseManagement.Monitoring.MaintenanceModeReason]::PlannedOther, $Comment, [Microsoft.EnterpriseManagement.Common.TraversalDepth]::Recursive)
    }
    catch { Stop-Setup "maintenance: $($_.Exception.Message)" }

    $run = [ordered]@{ fixtureMadeAt = (& $Utc $madeAt); targetObjectId = "$($target.Id)"; scheduledEnd = (& $Utc $end) }
    [void](New-Item -ItemType Directory -Force -Path (Split-Path $RunFile))
    [IO.File]::WriteAllText($RunFile, ($run | ConvertTo-Json), (New-Object Text.UTF8Encoding($false)))
    "fixtureMadeAt $($run.fixtureMadeAt)"
    "PASS maintenance started; it ends at $($run.scheduledEnd). Run -Phase Finish a minute or so after that."
    exit 0
}

# Finish
if (-not (Test-Path -LiteralPath $RunFile)) { Stop-Setup "guard: $RunFile is missing; run -Phase Start first." }
$run = Get-Content -LiteralPath $RunFile -Raw | ConvertFrom-Json
if ("$($run.targetObjectId)" -ne "$($target.Id)") { Stop-Setup "guard: the saved run is for object $($run.targetObjectId), not $($target.Id)." }
$madeAt = [DateTime]::Parse($run.fixtureMadeAt, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]'AdjustToUniversal, AssumeUniversal')
$scheduledEnd = [DateTime]::Parse($run.scheduledEnd, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]'AdjustToUniversal, AssumeUniversal')
if ([DateTime]::UtcNow -lt $scheduledEnd) { Stop-Setup "guard: the window ends at $($run.scheduledEnd); wait until then." }
if ($target.InMaintenanceMode) { Stop-Setup 'guard: the target is still in maintenance; SCOM ends a window within a minute or two of its scheduled end. Try again shortly.' }
$window = @($target.GetMaintenanceWindowHistory() | Where-Object { $_.Comments -eq $Comment -and (ConvertTo-ScomUtc $_.StartTime) -ge $madeAt } | Sort-Object StartTime -Descending)[0]
if ($null -eq $window -or $null -eq $window.EndTime) { Stop-Setup 'guard: no ended fixture window was found on the target since fixtureMadeAt.' }
if ((ConvertTo-ScomUtc $window.EndTime) -lt (ConvertTo-ScomUtc $window.ScheduledEndTime)) { Stop-Setup 'guard: the window was ended by hand; L4 needs it to reach its scheduled end. Run -Phase Start again.' }
"WINDOW start $(& $Utc (ConvertTo-ScomUtc $window.StartTime)) end $(& $Utc (ConvertTo-ScomUtc $window.EndTime)) scheduledEnd $(& $Utc (ConvertTo-ScomUtc $window.ScheduledEndTime))"

$task = Get-SCOMTask -Name 'System.Health.GetMonitorState'
if ($null -eq $task) { Stop-Setup 'guard: the Get Monitor State task (System.Health.GetMonitorState) was not found.' }
"PLAN run task '$($task.DisplayName)' on the target, send events 9101 and 9100 (health), then 9001 (alert and collected event)"
if (-not $AllowLabWrite) { Write-PlanOnly; exit 0 }

# Start-SCOMTask insists on -TaskCredentials here, so submit through the SDK, which runs the task
# as the agent's default action account.
try {
    $taskRuntime = [Microsoft.EnterpriseManagement.ManagementGroup].GetProperty('TaskRuntime', [Reflection.BindingFlags]'Public, Instance, DeclaredOnly').GetValue($group)
    $batchId = $taskRuntime.SubmitTask($target, $task, (New-Object Microsoft.EnterpriseManagement.Runtime.TaskConfiguration))
}
catch { Stop-Setup "task: $($_.Exception.Message)" }
"TASK batch $batchId submitted"
$deadline = [DateTime]::UtcNow.AddMinutes(3)
do {
    Start-Sleep -Seconds 5
    $status = @(Get-SCOMTaskResult -BatchId $batchId)[0].Status
    # No row yet counts as not finished, so an empty read keeps waiting rather than moving on.
} while ("$status" -in '', 'Scheduled', 'Started' -and [DateTime]::UtcNow -lt $deadline)
"TASK status $status"
if ("$status" -in '', 'Scheduled', 'Started') { Stop-Setup "task: batch $batchId did not finish within 3 minutes." }

try {
    Send-FixtureEvent $target 9101 1 'Cookdown story 009 fixture: unhealthy'
    Start-Sleep -Seconds 30
    Send-FixtureEvent $target 9100 4 'Cookdown story 009 fixture: healthy'
    Start-Sleep -Seconds 30
    # Rule alerts are suppressed on the description, so a message unique to this run gives a new alert.
    $alertMessage = "Cookdown story 009 fixture alert $($run.fixtureMadeAt)"
    Send-FixtureEvent $target 9001 2 $alertMessage
}
catch { Stop-Setup "send: $($_.Exception.Message)" }

$deadline = [DateTime]::UtcNow.AddMinutes(4)
$alert = $null
do {
    Start-Sleep -Seconds 10
    $alert = @(Get-SCOMAlert -Instance $target | Where-Object { $_.Description -eq $alertMessage -and (ConvertTo-ScomUtc $_.TimeRaised) -ge $madeAt })[0]
} while ($null -eq $alert -and [DateTime]::UtcNow -lt $deadline)
if ($null -eq $alert) { Stop-Setup "alert: no alert with the description '$alertMessage' appeared within 4 minutes." }
"ALERT $($alert.Id) raised $(& $Utc (ConvertTo-ScomUtc $alert.TimeRaised))"

$run | Add-Member -NotePropertyName alertId -NotePropertyValue "$($alert.Id)" -Force
$run | Add-Member -NotePropertyName taskBatchId -NotePropertyValue "$batchId" -Force
[IO.File]::WriteAllText($RunFile, ($run | ConvertTo-Json), (New-Object Text.UTF8Encoding($false)))

# The collected event can land a little after the alert; give it time before recording.
Start-Sleep -Seconds 30
"RECORD with Get-TimelineFixture.ps1"
& (Join-Path $PSScriptRoot 'Get-TimelineFixture.ps1') -ManagementServer $ManagementServer -AlertId $alert.Id -TaskBatchId $batchId -EventNumber 9001 -EventPublisher $Publisher -Since $run.fixtureMadeAt
exit $LASTEXITCODE
