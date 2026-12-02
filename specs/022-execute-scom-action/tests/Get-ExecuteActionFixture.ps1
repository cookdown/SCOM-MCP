#Requires -Version 5.1
#Requires -PSEdition Desktop
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]+$')][string] $Profile,
    [ValidatePattern('^Cookdown\.Lab\.022\.(Removed|Recovered)\.[A-Za-z0-9-]+$')][string] $SecondObjectName,
    [guid] $OriginalSecondEventId = [guid]::Empty,
    [string] $OutputPath,
    [switch] $QualifyRecoveryCatalogue,
    [string] $SdkPath = (Join-Path $env:ProgramFiles 'Microsoft System Center/Operations Manager/Console/SDK Binaries')
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
try {
    $config = Get-Content -Raw -LiteralPath "$root/.claude/scom-$Profile.json" | ConvertFrom-Json
    $servers = @($config.mcpServers.PSObject.Properties)
    if ($servers.Count -ne 1) { throw }
    $settings = $servers[0].Value.env
    $endpoint = $settings.PSObject.Properties['SCOM_Scom__ManagementServer'].Value
    if ([string]::IsNullOrWhiteSpace($endpoint)) { throw }
} catch {
    throw 'A single local fixture profile with an explicit SCOM endpoint is required.'
}

$names = 'SCOM_USERNAME', 'SCOM_PASSWORD'
$previous = @{}
foreach ($name in $names) {
    $previous[$name] = [Environment]::GetEnvironmentVariable($name)
    $setting = $settings.PSObject.Properties[$name]
    $value = if ($setting) { [string]$setting.Value } else { $null }
    [Environment]::SetEnvironmentVariable($name, $value)
}
try {
    [void][Reflection.Assembly]::LoadFrom((Join-Path $SdkPath 'Microsoft.EnterpriseManagement.Runtime.dll'))
    $record = & "$root/tools/scom/Invoke-ScomSdkProbe.ps1" -ManagementServer $endpoint -SdkPath $SdkPath -Probe {
        param($group)

        function Utc($Time) {
            if ($null -eq $Time) { return $null }
            if ($Time.Kind -eq 'Local') { return $Time.ToUniversalTime().ToString('o') }
            return [DateTime]::SpecifyKind($Time, [DateTimeKind]::Utc).ToString('o')
        }

        function Read-One($Rows, [string] $Label) {
            $found = @($Rows)
            if ($found.Count -ne 1) { throw "Expected one fixture $Label." }
            $found[0]
        }

        function Map-Event($Event) {
            if ($null -eq $Event) { return $null }
            [ordered]@{ id = $Event.Id.ToString('D'); time = Utc $Event.TimeGenerated
                oldState = [string]$Event.OldHealthState; newState = [string]$Event.NewHealthState }
        }

        function Map-Row($Row, [guid] $ActionId, [switch] $Task) {
            $result = [ordered]@{
                id = $Row.Id.ToString('D'); runId = $Row.Id.ToString('D'); actionId = $ActionId.ToString('D')
                objectId = $Row.TargetObjectId.ToString('D'); status = [string]$Row.Status
                scheduled = Utc $Row.TimeScheduled; finished = Utc $Row.TimeFinished
            }
            if ($Task) {
                $result.runId = $Row.BatchId.ToString('D')
                $result.locationId = if ($Row.LocationId) { [string]$Row.LocationId } else { $null }
            }
            $result
        }

        $packName = 'Cookdown.Lab.AlertActions'
        $packCriteria = [Microsoft.EnterpriseManagement.Configuration.ManagementPackCriteria]::new("Name = '$packName'")
        $pack = Read-One $group.ManagementPacks.GetManagementPacks($packCriteria) 'management pack'
        if ([string]$pack.Version -ne '1.0.2.0') { throw 'The story 022 pack upgrade is required.' }
        $targetName = "$packName.Target"
        $classCriteria = [Microsoft.EnterpriseManagement.Configuration.ManagementPackClassCriteria]::new("Name = '$targetName'")
        $class = Read-One $group.EntityTypes.GetClasses($classCriteria) 'target class'
        $monitoring = [Microsoft.EnterpriseManagement.ManagementGroup].GetProperty('Monitoring',
            [Reflection.BindingFlags]'Public, Instance, DeclaredOnly').GetValue($group)
        $monitor = Read-One $monitoring.GetMonitors([Microsoft.EnterpriseManagement.Configuration.ManagementPackMonitorCriteria]::new(
            "Name = '$packName.Monitor.SdkEventHealth'")) 'monitor'
        $task = Read-One $group.TaskConfiguration.GetTasks([Microsoft.EnterpriseManagement.Configuration.ManagementPackTaskCriteria]::new(
            "Name = '$packName.Task.Marker'")) 'task'
        $fixedDiagnostic = Read-One $monitoring.GetDiagnostics([Microsoft.EnterpriseManagement.Configuration.ManagementPackDiagnosticCriteria]::new(
            "Name = '$packName.Diagnostic.FixedMarker'")) 'original linked diagnostic'
        $standaloneDiagnostic = Read-One $monitoring.GetDiagnostics([Microsoft.EnterpriseManagement.Configuration.ManagementPackDiagnosticCriteria]::new(
            "Name = '$packName.Diagnostic.StandaloneMarker'")) 'standalone diagnostic'
        $recoveries = @{}
        foreach ($suffix in 'EventMarker', 'ResetMarker', 'AfterDiagnostic') {
            $recoveries[$suffix] = Read-One $monitoring.GetRecoveries(
                [Microsoft.EnterpriseManagement.Configuration.ManagementPackRecoveryCriteria]::new("Name = '$packName.Recovery.$suffix'")) "recovery $suffix"
        }

        $catalogue = @($monitoring.GetRecoveries([Microsoft.EnterpriseManagement.Configuration.ManagementPackRecoveryCriteria]::Empty))
        $globalIds = [Collections.Generic.HashSet[guid]]::new()
        foreach ($definition in $catalogue) {
            if (!$definition -or $definition.Id -eq [guid]::Empty -or !$globalIds.Add($definition.Id) -or
                ($definition.ExecuteOnDiagnostic -and $definition.ExecuteOnDiagnostic.Id -eq [guid]::Empty)) {
                throw 'The global recovery catalogue contains incomplete or duplicate definitions.'
            }
        }
        $standaloneLinks = @($catalogue | Where-Object { $_.ExecuteOnDiagnostic.Id -eq $standaloneDiagnostic.Id })
        $fixedLinks = @($catalogue | Where-Object { $_.ExecuteOnDiagnostic.Id -eq $fixedDiagnostic.Id })
        if ($standaloneLinks.Count -or $fixedLinks.Count -ne 1 -or $fixedLinks[0].Id -ne $recoveries.AfterDiagnostic.Id) {
            throw 'The distinct standalone diagnostic or preserved linked diagnostic did not qualify.'
        }
        $packCount = $null
        $packDefinitionCount = $null
        if ($QualifyRecoveryCatalogue) {
            $installed = @($group.ManagementPacks.GetManagementPacks())
            $fromPacks = [Collections.Generic.HashSet[guid]]::new()
            foreach ($entry in $installed) {
                $definitions = $entry.GetRecoveries()
                if ($null -eq $definitions) { throw 'An installed pack recovery collection is unavailable.' }
                foreach ($definition in $definitions) {
                    if (!$definition -or !$fromPacks.Add($definition.Id)) { throw 'Installed definitions are incomplete or duplicated.' }
                }
            }
            if (!$fromPacks.SetEquals($globalIds)) { throw 'The global recovery catalogue and installed pack sets differ.' }
            $packCount = $installed.Count
            $packDefinitionCount = $fromPacks.Count
        }

        $reader = ([Microsoft.EnterpriseManagement.IEntityObjectsManagement].GetMethods() | Where-Object {
            $_.Name -eq 'GetObjectReader' -and $_.IsGenericMethodDefinition -and $_.GetParameters().Count -eq 2 -and
            $_.GetParameters()[0].ParameterType.Name -eq 'ManagementPackClass'
        }).MakeGenericMethod([Microsoft.EnterpriseManagement.Monitoring.PartialMonitoringObject])
        $objects = @($reader.Invoke($group.EntityObjects, [object[]]@($class, [Microsoft.EnterpriseManagement.Common.ObjectQueryOptions]::Default)))
        $monitorList = New-Object 'System.Collections.Generic.List[Microsoft.EnterpriseManagement.Configuration.ManagementPackMonitor]'
        $monitorList.Add($monitor)

        function Read-Target([string] $Name, [guid] $OriginalEventId = [guid]::Empty, [switch] $Kept) {
            $target = Read-One ($objects | Where-Object { -not $_.IsDeleted -and $_.DisplayName -ceq $Name }) 'target object'
            $monitorState = Read-One $target.GetMonitoringStates(
                [System.Collections.Generic.IEnumerable[Microsoft.EnterpriseManagement.Configuration.ManagementPackMonitor]]$monitorList) 'monitor state'
            if (!$monitorState.Id) { throw 'The fixture monitor has no stored state.' }
            $events = @($monitorState.GetStateChangeEvents() | Sort-Object -Property @{Expression='TimeGenerated'; Descending=$true}, Id)
            $latest = if ($events.Count) { $events[0] } else { $null }
            $actionEvent = if ($OriginalEventId -ne [guid]::Empty) {
                Read-One ($events | Where-Object Id -EQ $OriginalEventId) 'original Error event'
            } else {
                $events | Where-Object { [string]$_.NewHealthState -ceq 'Error' } | Select-Object -First 1
            }
            if (!$actionEvent) { throw 'No retained fixture Error event.' }

            $one = [Microsoft.EnterpriseManagement.Common.TraversalDepth]::OneLevel
            $alertCriteria = [Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertCriteria]::new(
                "ResolutionState <> 255 AND MonitoringRuleId = '$($monitor.Id)'")
            $alerts = @($group.OperationalData.GetMonitoringAlerts($target.Id, $alertCriteria, $one, $null) |
                Where-Object MonitoringObjectId -EQ $target.Id)
            if ($alerts.Count -gt 1) { throw 'More than one open fixture monitor alert.' }
            $alertId = if ($alerts.Count) { [string]$alerts[0].Id } else { $null }

            $diagnosticCriteria = [Microsoft.EnterpriseManagement.Monitoring.DiagnosticResultCriteria]::new(
                "StateChangeEventId = '$($actionEvent.Id)'")
            $diagnostics = @($monitoring.GetDiagnosticResults($diagnosticCriteria) | Where-Object TargetObjectId -EQ $target.Id)
            $standaloneRows = @($diagnostics | Where-Object DiagnosticId -EQ $standaloneDiagnostic.Id |
                ForEach-Object { Map-Row $_ $_.DiagnosticId })
            $fixedRows = @($diagnostics | Where-Object DiagnosticId -EQ $fixedDiagnostic.Id |
                ForEach-Object { Map-Row $_ $_.DiagnosticId })
            $standaloneObjectCriteria = [Microsoft.EnterpriseManagement.Monitoring.DiagnosticResultCriteria]::new(
                "DiagnosticId = '$($standaloneDiagnostic.Id)' AND TargetObjectId = '$($target.Id)'")
            $standaloneObjectRows = @($monitoring.GetDiagnosticResults($standaloneObjectCriteria) |
                Where-Object { $_.DiagnosticId -eq $standaloneDiagnostic.Id -and $_.TargetObjectId -eq $target.Id } |
                ForEach-Object { Map-Row $_ $_.DiagnosticId })
            $snapshot = [ordered]@{
                objectId = $target.Id.ToString('D'); displayName = [string]$target.DisplayName; path = $target.Path
                monitor = [ordered]@{ id = [string]$monitor.Id; name = [string]$monitor.Name; displayName = $monitor.DisplayName }
                monitorState = [string]$monitorState.HealthState; alertId = $alertId
                latestEvent = Map-Event $latest; actionEvent = Map-Event $actionEvent
                standaloneDiagnosticRows = $standaloneRows; fixedDiagnosticRows = $fixedRows
                objectStandaloneDiagnosticRows = $standaloneObjectRows
            }

            if ($Kept) {
                if (!$alertId -or $snapshot.monitorState -cne 'Error' -or $latest.Id -ne $actionEvent.Id) {
                    throw 'The kept fixture requires its open monitor alert and latest Error event.'
                }
                $taskCriteria = [Microsoft.EnterpriseManagement.Runtime.TaskResultCriteria]::new(
                    "TaskId = '$($task.Id)' AND TargetObjectId = '$($target.Id)'")
                $snapshot.taskRows = @($group.TaskRuntime.GetTaskResults($taskCriteria) |
                    Where-Object { $_.TaskId -eq $task.Id -and $_.TargetObjectId -eq $target.Id } |
                    ForEach-Object { Map-Row $_ $_.TaskId -Task })
                $recoveryCriteria = [Microsoft.EnterpriseManagement.Monitoring.RecoveryResultCriteria]::new(
                    "StateChangeEventId = '$($actionEvent.Id)'")
                $snapshot.recoveryRows = @($monitoring.GetRecoveryResults($recoveryCriteria) |
                    Where-Object TargetObjectId -EQ $target.Id | ForEach-Object { Map-Row $_ $_.RecoveryId })
                $snapshot.chainedRecoveryRows = @($snapshot.recoveryRows | Where-Object actionId -EQ ([string]$recoveries.AfterDiagnostic.Id))
                $snapshot.plainRecoveryRows = @($snapshot.recoveryRows | Where-Object actionId -EQ ([string]$recoveries.EventMarker.Id))
                $markers = @(
                    @{ number=9604; description='COOKDOWN-011-CHAINED-OK'; id=$recoveries.AfterDiagnostic.Id }
                    @{ number=9608; description='COOKDOWN-022-RECOVERY-OK'; id=$recoveries.EventMarker.Id }
                )
                foreach ($marker in $markers) {
                    $criterion = [Microsoft.EnterpriseManagement.Monitoring.MonitoringEventCriteria]::new("Number = $($marker.number)")
                    $snapshot["events$($marker.number)"] = @($target.GetMonitoringEvents($criterion, $one) |
                        Where-Object { $_.MonitoringObjectId -eq $target.Id -and $_.MonitoringRuleId -eq $marker.id -and
                            $_.Description -ceq $marker.description } | ForEach-Object { $_.Id.ToString('D') })
                }
            }
            $snapshot
        }

        $kept = Read-Target -Name 'Cookdown.Lab.011.AlertActions' -Kept
        $second = if ($SecondObjectName) { Read-Target -Name $SecondObjectName -OriginalEventId $OriginalSecondEventId } else { $null }
        [ordered]@{
            profile = $Profile; group = [string]$group.Name; identity = $group.GetUserName()
            recordedAtUtc = [DateTime]::UtcNow.ToString('o'); packVersion = [string]$pack.Version
            taskId = [string]$task.Id; diagnosticId = [string]$fixedDiagnostic.Id
            standaloneDiagnosticId = [string]$standaloneDiagnostic.Id
            recoveryCatalogue = [ordered]@{ definitions=$globalIds.Count; packs=$packCount; packDefinitions=$packDefinitionCount
                fixedLinks=@($fixedLinks | ForEach-Object { [string]$_.Id }); standaloneLinks=@() }
            recoveryId = [string]$recoveries.EventMarker.Id
            resettingRecoveryId = [string]$recoveries.ResetMarker.Id
            chainedRecoveryId = [string]$recoveries.AfterDiagnostic.Id
            actionDefinitions = @(
                [ordered]@{ id = [string]$task.Id; name = [string]$task.Name; displayName = $task.DisplayName; disabled = -not $task.Enabled }
                [ordered]@{ id = [string]$standaloneDiagnostic.Id; name = [string]$standaloneDiagnostic.Name; displayName = $standaloneDiagnostic.DisplayName; disabled = ([string]$standaloneDiagnostic.Enabled -ceq 'false') }
                [ordered]@{ id = [string]$recoveries.EventMarker.Id; name = [string]$recoveries.EventMarker.Name; displayName = $recoveries.EventMarker.DisplayName; disabled = ([string]$recoveries.EventMarker.Enabled -ceq 'false') }
            )
            kept = $kept; second = $second
        }
    }
    $json = ConvertTo-Json -InputObject $record -Depth 13
    if ($OutputPath) { [IO.File]::WriteAllText([IO.Path]::GetFullPath($OutputPath), $json, [Text.UTF8Encoding]::new($false)) }
    $json
} catch {
    throw 'The read-only story 022 fixture recorder could not produce an exact snapshot.'
} finally {
    foreach ($name in $names) { [Environment]::SetEnvironmentVariable($name, $previous[$name]) }
}
