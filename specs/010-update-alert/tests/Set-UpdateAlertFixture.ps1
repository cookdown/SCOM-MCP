<#
.SYNOPSIS
    Makes the story 010 alert update fixture on the story's own kept object, then records it.
    A lab write with -AllowLabWrite.
.DESCRIPTION
    The scripted version of specs/010-update-alert/quickstart.md steps 1 and 5 (research R11).
    Every alert it raises is on Cookdown.Lab.010.UpdateAlert, a Cookdown.Lab.Fixtures.Workbench
    object inserted once through the fixture connector and kept. It never touches another
    object's alerts.

    -Phase Object
        Inserts Cookdown.Lab.010.UpdateAlert through Cookdown.Lab.Fixtures.Connector, as one
        IncrementalDiscoveryData item, if it is missing. Otherwise leaves it as it is. After a new
        insert, wait several minutes before -Phase RuleAlert: an event sent 11 seconds after the
        insert was collected but raised no alert, while one sent 16 minutes later did (research
        R14, L4).

    -Phase RuleAlert
        Sends SDK event 9001 (Send-LabFixtureEvent.ps1 -Kind Warning) with a message unique to the
        run, waits for the new open alert on the object, and checks for 30 seconds that it holds
        still. Then reads the catalogue, picks the absent code (37 if absent, otherwise the lowest
        absent code from 2 to 246), and records objectId, ruleAlertId, ruleAlertRaisedAt,
        unknownResolutionState and closedStateName. A happy run closes the alert, so run this
        phase again before each happy run.

    -Phase MonitorAlert
        Sends SDK event 9101 (-Kind Unhealthy), waits the same way for the alert of
        Cookdown.Lab.Fixtures.Monitor.SdkEventHealth on the object, and records monitorAlertId.

    -Phase End
        Sends SDK event 9100 (-Kind Healthy), so the monitor is Healthy and its alert auto-resolves.

    Values go to tests/fixtures/local/expected-update-alert.json, read from SCOM, never from the
    tool under test. Keys already in the file are kept unless the phase records them again.

    Without -AllowLabWrite each phase reads SCOM and prints what it would do, changing nothing.
    It is never run by a build or a test script.

    Run inside tools/scom/Invoke-ScomPowerShell.ps1 (Windows PowerShell 5.1 with OperationsManager),
    as account B: it connects with SCOM_USERNAME and SCOM_PASSWORD when both are set.
.EXAMPLE
    .\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\010-update-alert\tests\Set-UpdateAlertFixture.ps1 -ManagementServer <server> -Phase Object -AllowLabWrite }
.EXAMPLE
    .\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\010-update-alert\tests\Set-UpdateAlertFixture.ps1 -ManagementServer <server> -Phase RuleAlert -AllowLabWrite }
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $ManagementServer,
    [Parameter(Mandatory)] [ValidateSet('Object', 'RuleAlert', 'MonitorAlert', 'End')] [string] $Phase,
    [switch] $AllowLabWrite
)

. (Join-Path $PSScriptRoot '..\..\..\tests\fixtures\lab\scripts\LabSetup.Common.ps1')

$ObjectName = 'Cookdown.Lab.010.UpdateAlert'
$ConnectorId = [guid]'3c6b9d2e-8f41-4a57-b0c2-6d1e0f7a9b13'
$MonitorName = 'Cookdown.Lab.Fixtures.Monitor.SdkEventHealth'
$SendEvent = Join-Path $LabRepoRoot 'tests\fixtures\lab\scripts\Send-LabFixtureEvent.ps1'
$RecordFile = Join-Path $LabRepoRoot 'tests\fixtures\local\expected-update-alert.json'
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

function Find-StoryObject {
    $class = Get-SCOMClass -Name 'Cookdown.Lab.Fixtures.Workbench'
    if ($null -eq $class) { Stop-Setup 'guard: Cookdown.Lab.Fixtures is not installed (Install-LabFixturePacks.ps1).' }
    $found = @(Get-SCOMClassInstance -Class $class | Where-Object { $_.DisplayName -ceq $ObjectName })
    if ($found.Count -gt 1) { Stop-Setup "guard: $ObjectName was found $($found.Count) times, not once." }
    if ($found.Count -eq 1) { return $found[0] }
    return $null
}

# Sends one event through Send-LabFixtureEvent.ps1, which finds the object by display name.
function Send-StoryEvent([string] $Kind, [string] $Message) {
    & $SendEvent -ManagementServer $ManagementServer -Object $ObjectName -Kind $Kind -Message $Message -AllowLabWrite
    if ($LASTEXITCODE -ne 0) { Stop-Setup "send: Send-LabFixtureEvent.ps1 -Kind $Kind exited $LASTEXITCODE." }
}

# Polls every 15 seconds for up to 15 minutes for one alert matching $Match, then checks for
# 30 seconds that its LastModified and RepeatCount hold still. Returns the alert and the wait.
function Wait-StoryAlert($Target, [scriptblock] $Match, [DateTime] $SentAt, [string] $What) {
    $deadline = $SentAt.AddMinutes(15)
    $alert = $null
    do {
        Start-Sleep -Seconds 15
        $alert = @(Get-SCOMAlert -Instance $Target | Where-Object $Match | Sort-Object TimeRaised -Descending)[0]
    } while ($null -eq $alert -and [DateTime]::UtcNow -lt $deadline)
    if ($null -eq $alert) { Stop-Setup "alert: no $What appeared on $ObjectName within 15 minutes." }
    $seenAt = [DateTime]::UtcNow
    $before = "$($alert.LastModified)|$($alert.RepeatCount)"
    Start-Sleep -Seconds 30
    $alert = Get-SCOMAlert -Id $alert.Id
    $after = "$($alert.LastModified)|$($alert.RepeatCount)"
    if ($before -ne $after) { Stop-Setup "alert: $What $($alert.Id) changed during the 30-second hold ($before, then $after)." }
    # Write-Host, so that the function's output is the alert alone.
    Write-Host "ALERT $What $($alert.Id) raised $(& $Utc (ConvertTo-ScomUtc $alert.TimeRaised)), seen $([int]($seenAt - $SentAt).TotalSeconds) s after its event"
    return $alert
}

$group = Connect-LabGroup $ManagementServer

switch ($Phase) {
    'Object' {
        $existing = Find-StoryObject
        if ($null -ne $existing) {
            "EXISTS workbench $ObjectName ($($existing.Id))"
            'PASS the story object exists'
            exit 0
        }
        "INSERT workbench $ObjectName"
        if (-not $AllowLabWrite) { Write-PlanOnly; exit 0 }

        $classes = @{}
        foreach ($name in 'System.Entity', 'Cookdown.Lab.Fixtures.Workbench') {
            $found = @($group.EntityTypes.GetClasses([Microsoft.EnterpriseManagement.Configuration.ManagementPackClassCriteria]::new("Name = '$name'")))
            if ($found.Count -ne 1) { Stop-Setup "guard: class $name was found $($found.Count) times." }
            $classes[$name] = $found[0]
        }
        try {
            $connector = $group.ConnectorFramework.GetConnector($ConnectorId)
            if (-not $connector.Initialized) { Stop-Setup 'guard: the fixture connector is not initialised (Add-LabFixtureObjects.ps1).' }
            $workbench = $classes['Cookdown.Lab.Fixtures.Workbench']
            $o = New-Object Microsoft.EnterpriseManagement.Common.CreatableEnterpriseManagementObject($group, $workbench)
            $o.Item($workbench.PropertyCollection['FixtureName']).Value = $ObjectName
            $o.Item($classes['System.Entity'].PropertyCollection['DisplayName']).Value = $ObjectName
            $data = New-Object Microsoft.EnterpriseManagement.ConnectorFramework.IncrementalDiscoveryData
            $data.Add($o)
            $data.Commit($connector)
        }
        catch { Stop-Setup "insert: $($_.Exception.Message)" }

        $deadline = [DateTime]::UtcNow.AddSeconds(60)
        do {
            Start-Sleep -Seconds 3
            $existing = Find-StoryObject
        } while ($null -eq $existing -and [DateTime]::UtcNow -lt $deadline)
        if ($null -eq $existing) { Stop-Setup "read-back: $ObjectName still missing after 60 seconds." }
        "PASS inserted $ObjectName ($($existing.Id))"
        exit 0
    }

    'RuleAlert' {
        $target = Find-StoryObject
        if ($null -eq $target) { Stop-Setup "guard: $ObjectName is missing. Run -Phase Object first." }
        $runStamp = [DateTime]::UtcNow.ToString('yyyyMMddHHmmss', [Globalization.CultureInfo]::InvariantCulture)
        $message = "Cookdown story 010 rule alert $runStamp"
        "SEND event 9001 (Warning) to $ObjectName with the message '$message'"
        if (-not $AllowLabWrite) { Write-PlanOnly; exit 0 }

        $sentAt = [DateTime]::UtcNow
        Send-StoryEvent 'Warning' $message
        $alert = Wait-StoryAlert $target { $_.Description -ceq $message -and $_.ResolutionState -ne 255 -and -not $_.IsMonitorAlert } $sentAt 'rule alert'

        $states = @($group.OperationalData.GetMonitoringAlertResolutionStates())
        $codes = @($states | ForEach-Object { [int]$_.ResolutionState })
        $absent = if ($codes -notcontains 37) { 37 } else { @(2..246 | Where-Object { $codes -notcontains $_ })[0] }
        if ($null -eq $absent) { Stop-Setup 'catalogue: every code from 2 to 246 is in use.' }
        $closed = @($states | Where-Object { [int]$_.ResolutionState -eq 255 })[0]
        if ($null -eq $closed) { Stop-Setup 'catalogue: no state 255.' }

        $record = Read-Record
        Set-RecordValue $record 'objectId' "$($target.Id)"
        Set-RecordValue $record 'ruleAlertId' "$($alert.Id)"
        Set-RecordValue $record 'ruleAlertRaisedAt' (& $Utc (ConvertTo-ScomUtc $alert.TimeRaised))
        Set-RecordValue $record 'unknownResolutionState' $absent
        Set-RecordValue $record 'closedStateName' "$($closed.Name)"
        Save-Record $record
        "PASS rule alert $($alert.Id); absent code $absent; 255 is '$($closed.Name)'"
        exit 0
    }

    'MonitorAlert' {
        $target = Find-StoryObject
        if ($null -eq $target) { Stop-Setup "guard: $ObjectName is missing. Run -Phase Object first." }
        $monitor = Get-SCOMMonitor -Name $MonitorName
        if ($null -eq $monitor) { Stop-Setup "guard: monitor $MonitorName was not found." }
        "SEND event 9101 (Unhealthy) to $ObjectName"
        if (-not $AllowLabWrite) { Write-PlanOnly; exit 0 }

        $sentAt = [DateTime]::UtcNow
        Send-StoryEvent 'Unhealthy' "Cookdown story 010 monitor unhealthy $($sentAt.ToString('yyyyMMddHHmmss'))"
        $monitorId = $monitor.Id
        $alert = Wait-StoryAlert $target { $_.IsMonitorAlert -and $_.MonitoringRuleId -eq $monitorId -and $_.ResolutionState -ne 255 } $sentAt 'monitor alert'

        $record = Read-Record
        Set-RecordValue $record 'objectId' "$($target.Id)"
        Set-RecordValue $record 'monitorAlertId' "$($alert.Id)"
        Save-Record $record
        "PASS monitor alert $($alert.Id)"
        exit 0
    }

    'End' {
        $target = Find-StoryObject
        if ($null -eq $target) { Stop-Setup "guard: $ObjectName is missing." }
        "SEND event 9100 (Healthy) to $ObjectName"
        if (-not $AllowLabWrite) { Write-PlanOnly; exit 0 }
        Send-StoryEvent 'Healthy' "Cookdown story 010 monitor healthy $([DateTime]::UtcNow.ToString('yyyyMMddHHmmss'))"
        'PASS the monitor goes back to Healthy, and its alert auto-resolves'
        exit 0
    }
}
