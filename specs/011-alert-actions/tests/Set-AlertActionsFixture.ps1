<#
.SYNOPSIS
    Makes the story 011 alert actions fixture on the story's own kept object, then records it.
    A lab write with -AllowLabWrite.
.DESCRIPTION
    The scripted version of specs/011-alert-actions/quickstart.md step 1 (research R10). The alert
    it raises is on Cookdown.Lab.011.AlertActions, a Cookdown.Lab.AlertActions.Target object
    inserted once through the fixture connector and kept. It never touches another object or alert.

    -Phase Object
        Inserts Cookdown.Lab.011.AlertActions through Cookdown.Lab.Fixtures.Connector, as one
        IncrementalDiscoveryData item, if it is missing. Otherwise leaves it as it is. Records
        objectId and objectAddedAt, the object's TimeAdded as UTC.

    -Phase Alert
        When an open alert of Cookdown.Lab.AlertActions.Monitor.SdkEventHealth is on the object and
        the monitor is Critical, makes no lab write and records it. Otherwise, when the object is
        less than 15 minutes old, stops and says when to come back: an event sent too soon after
        the insert raises no alert (story 010's L4). Otherwise sends SDK event 9601, waits up to
        15 minutes for the open alert with the monitor Critical, and checks for 30 seconds that it
        holds still. Then records alertId, monitorName, monitorState, the diagnostic's and the two
        recoveries' IDs and declared Enabled values, and the task's ID and name.

    There is no end phase: the tool changes nothing, so the alert stays open from run to run.

    Values go to tests/fixtures/local/expected-alert-actions.json, read from SCOM, never from the
    tool under test. Keys already in the file are kept unless the phase records them again.

    Without -AllowLabWrite each phase reads SCOM and prints what it would do, changing nothing.
    It is never run by a build or a test script.

    Run inside tools/scom/Invoke-ScomPowerShell.ps1 (Windows PowerShell 5.1 with OperationsManager),
    as account B: it connects with SCOM_USERNAME and SCOM_PASSWORD when both are set.
.EXAMPLE
    .\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\011-alert-actions\tests\Set-AlertActionsFixture.ps1 -ManagementServer <server> -Phase Object -AllowLabWrite }
.EXAMPLE
    .\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\011-alert-actions\tests\Set-AlertActionsFixture.ps1 -ManagementServer <server> -Phase Alert -AllowLabWrite }
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $ManagementServer,
    [Parameter(Mandatory)] [ValidateSet('Object', 'Alert')] [string] $Phase,
    [switch] $AllowLabWrite
)

. (Join-Path $PSScriptRoot '..\..\..\tests\fixtures\lab\scripts\LabSetup.Common.ps1')

$PackName = 'Cookdown.Lab.AlertActions'
$ClassName = 'Cookdown.Lab.AlertActions.Target'
$ObjectName = 'Cookdown.Lab.011.AlertActions'
$ConnectorId = [guid]'3c6b9d2e-8f41-4a57-b0c2-6d1e0f7a9b13'
$MonitorName = 'Cookdown.Lab.AlertActions.Monitor.SdkEventHealth'
$DiagnosticName = 'Cookdown.Lab.AlertActions.Diagnostic.FixedMarker'
$ResettingRecoveryName = 'Cookdown.Lab.AlertActions.Recovery.ResetMarker'
$ChainedRecoveryName = 'Cookdown.Lab.AlertActions.Recovery.AfterDiagnostic'
$TaskName = 'Cookdown.Lab.AlertActions.Task.Marker'
$UnhealthyEvent = 9601
$MinimumObjectAgeMinutes = 15
$RecordFile = Join-Path $LabRepoRoot 'tests\fixtures\local\expected-alert-actions.json'
$Utc = { param($t) $t.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture) }

# SCOM returns UTC times with Kind Unspecified; mark them UTC without moving the ticks.
function ConvertTo-ScomUtc($t) {
    if ($null -eq $t) { return $null }
    if ($t.Kind -eq [DateTimeKind]::Local) { return $t.ToUniversalTime() }
    return [DateTime]::SpecifyKind($t, [DateTimeKind]::Utc)
}

function Read-Record {
    if (Test-Path -LiteralPath $RecordFile) { return (Get-Content -LiteralPath $RecordFile -Raw | ConvertFrom-Json) }
    return [pscustomobject]@{}
}

function Save-Record($Record) {
    $dir = Split-Path -Parent $RecordFile
    if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir) }
    [IO.File]::WriteAllText($RecordFile, ($Record | ConvertTo-Json), (New-Object Text.UTF8Encoding($false)))
    "RECORD $RecordFile"
}

function Set-RecordValue($Record, [string] $Name, $Value) {
    $Record | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force
}

# The console's words for a health state, as story 007's ObjectOperations.Words gives them.
function Get-StateWords($State) {
    switch ("$State") {
        'Success' { 'Healthy' }
        'Warning' { 'Warning' }
        'Error' { 'Critical' }
        default { 'Not monitored' }
    }
}

function Find-Single($Items, [string] $What) {
    $list = @($Items)
    if ($list.Count -ne 1) { Stop-Setup "guard: $What was found $($list.Count) times, not once." }
    return $list[0]
}

function Find-StoryObject($Class) {
    $found = @(Get-SCOMClassInstance -Class $Class | Where-Object { $_.DisplayName -ceq $ObjectName })
    if ($found.Count -gt 1) { Stop-Setup "guard: $ObjectName was found $($found.Count) times, not once." }
    if ($found.Count -eq 1) { return $found[0] }
    return $null
}

# The monitor's stored state on the object, or $null when SCOM holds no stored row.
function Get-MonitorState($Target, $Monitor) {
    $list = New-Object 'System.Collections.Generic.List[Microsoft.EnterpriseManagement.Configuration.ManagementPackMonitor]'
    $list.Add($Monitor)
    $row = @($Target.GetMonitoringStates([System.Collections.Generic.IEnumerable[Microsoft.EnterpriseManagement.Configuration.ManagementPackMonitor]] $list))[0]
    if ($null -eq $row -or $null -eq $row.Id) { return $null }
    return $row
}

function Get-OpenAlert($Target, [Guid] $MonitorId) {
    return @(Get-SCOMAlert -Instance $Target |
        Where-Object { $_.IsMonitorAlert -and $_.MonitoringRuleId -eq $MonitorId -and $_.ResolutionState -ne 255 } |
        Sort-Object TimeRaised -Descending)[0]
}

$group = Connect-LabGroup $ManagementServer

# --- The guard: the pack and its class.
$pack = @($group.ManagementPacks.GetManagementPacks([Microsoft.EnterpriseManagement.Configuration.ManagementPackCriteria]::new("Name = '$PackName'")))
if ($pack.Count -ne 1) { Stop-Setup "guard: $PackName is not installed. Run lab setup's tests/fixtures/lab/scripts/Install-LabFixturePacks.ps1." }
$class = Get-SCOMClass -Name $ClassName
if ($null -eq $class) { Stop-Setup "guard: class $ClassName is not installed. Run lab setup's tests/fixtures/lab/scripts/Install-LabFixturePacks.ps1." }

switch ($Phase) {
    'Object' {
        $existing = Find-StoryObject $class
        if ($null -eq $existing) {
            "INSERT $ClassName $ObjectName"
            if (-not $AllowLabWrite) { Write-PlanOnly; exit 0 }

            $entityClass = Find-Single $group.EntityTypes.GetClasses([Microsoft.EnterpriseManagement.Configuration.ManagementPackClassCriteria]::new("Name = 'System.Entity'")) 'class System.Entity'
            $targetClass = Find-Single $group.EntityTypes.GetClasses([Microsoft.EnterpriseManagement.Configuration.ManagementPackClassCriteria]::new("Name = '$ClassName'")) "class $ClassName"
            try {
                $connector = $group.ConnectorFramework.GetConnector($ConnectorId)
                if (-not $connector.Initialized) { Stop-Setup 'guard: the fixture connector is not initialised (Add-LabFixtureObjects.ps1).' }
                $o = New-Object Microsoft.EnterpriseManagement.Common.CreatableEnterpriseManagementObject($group, $targetClass)
                $o.Item($targetClass.PropertyCollection['TargetName']).Value = $ObjectName
                $o.Item($entityClass.PropertyCollection['DisplayName']).Value = $ObjectName
                $data = New-Object Microsoft.EnterpriseManagement.ConnectorFramework.IncrementalDiscoveryData
                $data.Add($o)
                $data.Commit($connector)
            }
            catch { Stop-Setup "insert: $($_.Exception.Message)" }

            $deadline = [DateTime]::UtcNow.AddSeconds(60)
            do {
                Start-Sleep -Seconds 3
                $existing = Find-StoryObject $class
            } while ($null -eq $existing -and [DateTime]::UtcNow -lt $deadline)
            if ($null -eq $existing) { Stop-Setup "read-back: $ObjectName still missing after 60 seconds." }
            "PASS inserted $ObjectName ($($existing.Id))"
        }
        else {
            "EXISTS $ClassName $ObjectName ($($existing.Id))"
        }

        $addedAt = ConvertTo-ScomUtc $existing.TimeAdded
        if (-not $AllowLabWrite) {
            "PLAN would record objectId $($existing.Id) and objectAddedAt $(& $Utc $addedAt)"
            Write-PlanOnly
            exit 0
        }
        $record = Read-Record
        Set-RecordValue $record 'objectId' "$($existing.Id)"
        Set-RecordValue $record 'objectAddedAt' (& $Utc $addedAt)
        Save-Record $record
        "PASS the story object exists, added $(& $Utc $addedAt)"
        exit 0
    }

    'Alert' {
        $target = Find-StoryObject $class
        if ($null -eq $target) { Stop-Setup "guard: $ObjectName is missing. Run -Phase Object first." }
        $monitoring = Get-LabMonitoring $group
        $monitor = Find-Single $monitoring.GetMonitors([Microsoft.EnterpriseManagement.Configuration.ManagementPackMonitorCriteria]::new("Name = '$MonitorName'")) "monitor $MonitorName"

        $alert = Get-OpenAlert $target $monitor.Id
        $state = Get-MonitorState $target $monitor
        $stillUp = $null -ne $alert -and $null -ne $state -and "$($state.HealthState)" -eq 'Error'

        if ($stillUp) {
            "FOUND open alert $($alert.Id) with the monitor Critical; no lab write"
        }
        else {
            $addedAt = ConvertTo-ScomUtc $target.TimeAdded
            $readyAt = $addedAt.AddMinutes($MinimumObjectAgeMinutes)
            if ([DateTime]::UtcNow -lt $readyAt) {
                Stop-Setup "wait: $ObjectName was added at $(& $Utc $addedAt). Come back at $(& $Utc $readyAt), once it is $MinimumObjectAgeMinutes minutes old."
            }
            $why = if ($null -eq $alert) { 'no open alert' } else { "open alert $($alert.Id), but the monitor is $(if ($null -eq $state) { 'not monitored' } else { Get-StateWords $state.HealthState })" }
            "SEND event $UnhealthyEvent to $ObjectName ($why)"
            if (-not $AllowLabWrite) { Write-PlanOnly; exit 0 }

            $sentAt = [DateTime]::UtcNow
            try {
                $event = New-Object Microsoft.EnterpriseManagement.Monitoring.CustomMonitoringEvent($PackName, $UnhealthyEvent)
                $event.Message = New-Object Microsoft.EnterpriseManagement.Monitoring.CustomMonitoringEventMessage("Cookdown story 011 monitor unhealthy $(& $Utc $sentAt)")
                $event.Channel = 'Application'
                $event.LoggingComputer = $env:COMPUTERNAME
                $event.User = [Security.Principal.WindowsIdentity]::GetCurrent().Name
                $event.LevelId = 1
                $event.Parameters.Add('fixture')
                $event.TimeGenerated = $sentAt
                $target.InsertCustomMonitoringEvent($event)
            }
            catch { Stop-Setup "send: $($_.Exception.Message)" }

            # Polls every 15 seconds for up to 15 minutes for the open alert with the monitor Critical.
            $deadline = $sentAt.AddMinutes(15)
            do {
                Start-Sleep -Seconds 15
                $alert = Get-OpenAlert $target $monitor.Id
                $state = Get-MonitorState $target $monitor
                $up = $null -ne $alert -and $null -ne $state -and "$($state.HealthState)" -eq 'Error'
            } while (-not $up -and [DateTime]::UtcNow -lt $deadline)
            if (-not $up) { Stop-Setup "alert: no open alert of $MonitorName with the monitor Critical appeared on $ObjectName within 15 minutes of event $UnhealthyEvent." }
            $seenAt = [DateTime]::UtcNow

            # Checks for 30 seconds that the alert holds still.
            $before = "$($alert.LastModified)|$($alert.RepeatCount)"
            Start-Sleep -Seconds 30
            $alert = Get-SCOMAlert -Id $alert.Id
            $after = "$($alert.LastModified)|$($alert.RepeatCount)"
            if ($before -ne $after) { Stop-Setup "alert: $($alert.Id) changed during the 30-second hold ($before, then $after)." }
            "ALERT $($alert.Id) raised $(& $Utc (ConvertTo-ScomUtc $alert.TimeRaised)), seen $([int]($seenAt - $sentAt).TotalSeconds) s after its event"
            $state = Get-MonitorState $target $monitor
        }

        $diagnostic = Find-Single $monitoring.GetDiagnostics([Microsoft.EnterpriseManagement.Configuration.ManagementPackDiagnosticCriteria]::new("Name = '$DiagnosticName'")) "diagnostic $DiagnosticName"
        $resetting = Find-Single $monitoring.GetRecoveries([Microsoft.EnterpriseManagement.Configuration.ManagementPackRecoveryCriteria]::new("Name = '$ResettingRecoveryName'")) "recovery $ResettingRecoveryName"
        $chained = Find-Single $monitoring.GetRecoveries([Microsoft.EnterpriseManagement.Configuration.ManagementPackRecoveryCriteria]::new("Name = '$ChainedRecoveryName'")) "recovery $ChainedRecoveryName"
        $task = Find-Single $group.TaskConfiguration.GetTasks([Microsoft.EnterpriseManagement.Configuration.ManagementPackTaskCriteria]::new("Name = '$TaskName'")) "task $TaskName"
        $notFalse = { param($level) "$level" -ne 'false' }

        $stateWords = if ($null -eq $state) { 'Not monitored' } else { Get-StateWords $state.HealthState }
        if (-not $AllowLabWrite) {
            "PLAN would record alertId $($alert.Id), monitorState $stateWords"
            Write-PlanOnly
            exit 0
        }
        $record = Read-Record
        Set-RecordValue $record 'objectId' "$($target.Id)"
        Set-RecordValue $record 'alertId' "$($alert.Id)"
        Set-RecordValue $record 'monitorName' "$($monitor.Name)"
        Set-RecordValue $record 'monitorState' $stateWords
        Set-RecordValue $record 'diagnosticId' "$($diagnostic.Id)"
        Set-RecordValue $record 'diagnosticEnabled' (& $notFalse $diagnostic.Enabled)
        Set-RecordValue $record 'resettingRecoveryId' "$($resetting.Id)"
        Set-RecordValue $record 'chainedRecoveryId' "$($chained.Id)"
        Set-RecordValue $record 'resettingRecoveryEnabled' (& $notFalse $resetting.Enabled)
        Set-RecordValue $record 'chainedRecoveryEnabled' (& $notFalse $chained.Enabled)
        Set-RecordValue $record 'taskId' "$($task.Id)"
        Set-RecordValue $record 'taskName' "$($task.Name)"
        Save-Record $record
        "PASS alert $($alert.Id) open, monitor $stateWords"
        exit 0
    }
}
