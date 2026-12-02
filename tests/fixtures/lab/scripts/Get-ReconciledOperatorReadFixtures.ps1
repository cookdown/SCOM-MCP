#Requires -Version 5.1
# Used by Test-ScomLabOperatorReads.ps1. Stdout carries private fixture data to that caller only.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$stage = 'SDK load'

function Utc([datetime] $Value) {
    [datetime]::SpecifyKind($Value, [DateTimeKind]::Utc).ToString('o')
}

function Quote-Value([string] $Value) { "'" + $Value.Replace("'", "''") + "'" }

function Get-LocalStates($Node, [int] $Depth = 0) {
    if ($null -eq $Node -or $null -eq $Node.Item -or $Depth -gt 50) { return }
    @{ state = $Node.Item; depth = $Depth }
    foreach ($child in $Node.ChildNodes) { Get-LocalStates $child ($Depth + 1) }
}

function Convert-Alert($Alert) {
    @{
        id = $Alert.Id.ToString('D')
        sourceId = $Alert.MonitoringObjectId.ToString('D')
        source = $Alert.MonitoringObjectDisplayName
        name = $Alert.Name
        severity = [int] $Alert.Severity
        state = [int] $Alert.ResolutionState
        raised = Utc $Alert.TimeRaised
        modified = Utc $Alert.LastModified
        monitor = [bool] $Alert.IsMonitorAlert
    }
}

function Get-AlertDetailFixture($Alert, $Monitoring) {
    if ($null -eq $Alert) { return }
    $workflow = if ($Alert.IsMonitorAlert) { $Monitoring.GetMonitor($Alert.RuleId) } else { $Monitoring.GetRule($Alert.RuleId) }
    $article = $null
    $articleText = $null
    if ($workflow) {
        foreach ($culture in @([Globalization.CultureInfo]::CurrentUICulture, [Globalization.CultureInfo]::GetCultureInfo('en-US'))) {
            try { $article = $workflow.GetKnowledgeArticle($culture) } catch [Microsoft.EnterpriseManagement.Common.ObjectNotFoundException] { }
            if ($article) {
                $markup = [string]$article.MamlContent + [string]$article.HtmlContent
                $articleText = [Net.WebUtility]::HtmlDecode([regex]::Replace($markup, '<[^>]*>', ' '))
                if ($articleText -match '[\p{L}\p{N}]') { break }
            }
        }
    }
    $custom = @{}
    foreach ($index in 1..10) {
        $value = $Alert."CustomField$index"
        if ($value) { $custom["customField$index"] = $value }
    }
    $auditRows = @(foreach ($entry in ($Alert.GetMonitoringAlertHistory() | Sort-Object @{Expression = 'TimeModified'; Descending = $true}, Id | Select-Object -First 200)) {
        @{ time = Utc $entry.TimeModified; modifiedBy = $entry.ModifiedBy; code = [int] $entry.ResolutionState; comments = $entry.Comments }
    })
    @{
        id = $Alert.Id.ToString('D'); sourceId = $Alert.MonitoringObjectId.ToString('D')
        workflowId = $Alert.RuleId.ToString('D'); kind = $(if ($Alert.IsMonitorAlert) { 'monitor' } else { 'rule' })
        pack = [string] $(if ($workflow) { $workflow.GetManagementPack().Name })
        context = $Alert.Context; customFields = $custom; history = $auditRows
        knowledgeLanguage = [string] $(if ($article -and $articleText -match '[\p{L}\p{N}]') { $article.LanguageCode })
    }
}

function Get-ObjectFixture($Object) {
    @{
        id = $Object.Id.ToString('D'); displayName = $Object.DisplayName; path = $Object.Path
        health = $Object.HealthState.ToString(); maintenance = [bool] $Object.InMaintenanceMode
    }
}

function Get-NativeTransitions($State, [datetime] $Since) {
    if (-not $State.Id) { return }
    try {
        $State.GetStateChangeEvents() | Where-Object TimeGenerated -GE $Since |
            Sort-Object @{Expression = 'TimeGenerated'; Descending = $true}, Id | ForEach-Object {
                @{ id = $_.Id.ToString('D'); time = Utc $_.TimeGenerated; old = $_.OldHealthState.ToString(); new = $_.NewHealthState.ToString() }
            }
    } catch [Microsoft.EnterpriseManagement.Common.ObjectNotFoundException] { }
}

try {
    foreach ($name in 'Core', 'Runtime', 'OperationsManager') {
        [void] [Reflection.Assembly]::LoadFrom((Join-Path $env:SCOM_SDK_PATH "Microsoft.EnterpriseManagement.$name.dll"))
    }
    $stage = 'native SDK connection'
    $settings = [Microsoft.EnterpriseManagement.ManagementGroupConnectionSettings]::new($env:SCOM_SERVER)
    if ($env:SCOM_USERNAME) {
        $domain, $user = $env:SCOM_USERNAME -split '\\', 2
        $settings.Domain = $domain
        $settings.UserName = $user
        $settings.Password = ConvertTo-SecureString $env:SCOM_PASSWORD -AsPlainText -Force
    }
    $group = [Microsoft.EnterpriseManagement.ManagementGroup]::new($settings)
    $monitoring = [Microsoft.EnterpriseManagement.ManagementGroup].GetProperty('Monitoring', [Reflection.BindingFlags]'Public, Instance, DeclaredOnly').GetValue($group)

    $stage = 'native alert discovery'
    $now = [datetime]::UtcNow
    $sampledHours = 720
    $since = [datetime]::new($now.AddHours(-24).Ticks - ($now.Ticks % [TimeSpan]::TicksPerSecond), [DateTimeKind]::Utc)
    $alerts = @($group.GetMonitoringAlerts([Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertCriteria]::new(
        "TimeRaised >= '" + $now.AddHours(-$sampledHours - 1).ToString('yyyy-MM-ddTHH:mm:ss') + "'")))
    $active = @($group.GetMonitoringAlerts([Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertCriteria]::new('ResolutionState <> 255')))
    $recent = @($alerts | Where-Object TimeRaised -GE $since | Sort-Object @{Expression = 'TimeRaised'; Descending = $true}, Id | ForEach-Object { Convert-Alert $_ })
    $activeRows = @($active | Sort-Object @{Expression = 'TimeRaised'; Descending = $true}, Id | ForEach-Object { Convert-Alert $_ })
    $configuredStates = @($group.GetMonitoringAlertResolutionStates() | ForEach-Object { [int] $_.ResolutionState } | Sort-Object -Unique)

    $stage = 'native alert detail fixtures'
    $detailRows = @()
    foreach ($isMonitor in @($true, $false)) {
        $typeCandidates = @($active + $alerts | Where-Object IsMonitorAlert -EQ $isMonitor | Sort-Object @{Expression = 'TimeRaised'; Descending = $true}, Id | Select-Object -First 20)
        $selected = $null
        foreach ($candidate in $typeCandidates) {
            try {
                $detail = Get-AlertDetailFixture $candidate $monitoring
                if ($detail.pack) {
                    if (-not $selected) { $selected = $detail }
                    if ($detail.knowledgeLanguage -and $detail.context) { $selected = $detail; break }
                }
            } catch [Microsoft.EnterpriseManagement.Common.ObjectNotFoundException] { }
        }
        if ($selected) { $detailRows += $selected }
    }
    if (-not ($detailRows | Where-Object { $_.customFields.Count })) {
        $knownIds = @($detailRows.id)
        $populated = $active + $alerts | Where-Object {
            $alert = $_
            $alert.Id.ToString('D') -cnotin $knownIds -and (1..10 | Where-Object { $alert."CustomField$_" } | Select-Object -First 1)
        } | Select-Object -First 1
        if ($populated) {
            try { $detailRows += Get-AlertDetailFixture $populated $monitoring } catch [Microsoft.EnterpriseManagement.Common.ObjectNotFoundException] { }
        }
    }

    $stage = 'native estate and local monitor fixtures'
    $computerClass = $group.GetMonitoringClasses([Microsoft.EnterpriseManagement.Configuration.MonitoringClassCriteria]::new("Name = 'Microsoft.Windows.Computer'"))[0]
    $computers = @($group.GetMonitoringObjects($computerClass) | Sort-Object DisplayName, Id)
    $estate = $null
    foreach ($computer in $computers) {
        $exactName = Quote-Value $computer.DisplayName
        $duplicate = @($group.GetMonitoringObjects([Microsoft.EnterpriseManagement.Monitoring.MonitoringObjectGenericCriteria]::new("DisplayName = $exactName")) | Sort-Object Id)
        if (-not $estate -or $duplicate.Count -gt 1) {
            $estate = @{
                className = $computerClass.Name; computer = (Get-ObjectFixture $computer)
                duplicates = @($duplicate | ForEach-Object { Get-ObjectFixture $_ })
                classIsMostDerived = [bool] @($computer.GetMostDerivedClasses() | Where-Object Id -EQ $computerClass.Id).Count
            }
        }
        if ($duplicate.Count -gt 1) { break }
    }

    $local = $null
    $transition = $null
    $flapping = $null
    $recovered = $null
    $dependency = $null
    $sourceIds = @($active | Where-Object IsMonitorAlert | Select-Object -ExpandProperty MonitoringObjectId -Unique -First 10)
    foreach ($id in @($sourceIds + @($computers | Select-Object -ExpandProperty Id -First 5) | Select-Object -Unique)) {
        try {
            $object = $group.GetMonitoringObject($id)
            $states = @(Get-LocalStates $object.GetStateHierarchy())
        } catch [Microsoft.EnterpriseManagement.Common.ObjectNotFoundException] { continue }
        if ($states.Count -lt 2) { continue }
        $unhealthy = @($states | Where-Object { $_.state.HealthState -in 'Warning', 'Error' } | Sort-Object -Property @{Expression = { $_.depth }; Descending = $true} | Select-Object -First 1)
        $hasHealthy = [bool] @($states | Where-Object { $_.state.HealthState -eq 'Success' } | Select-Object -First 1).Count
        if (-not $local -or ($unhealthy.Count -and $hasHealthy -and -not ($local.unhealthy -and $local.hasHealthy))) {
            $unhealthyMonitor = $null
            if ($unhealthy.Count) {
                $unhealthyMonitor = @{ id = $unhealthy[0].state.MonitorId.ToString('D'); health = $unhealthy[0].state.HealthState.ToString(); depth = $unhealthy[0].depth }
            }
            $local = @{
                id = $id.ToString('D'); hasHealthy = $hasHealthy; root = $states[0].state.MonitorId.ToString('D')
                unhealthy = $unhealthyMonitor
            }
        }
        if (-not $dependency) {
            foreach ($row in ($states | Where-Object { $_.state -is [Microsoft.EnterpriseManagement.Monitoring.ExternalRollupMonitoringState] -and $_.state.HealthState -in 'Warning', 'Error' } | Select-Object -First 3)) {
                try {
                    $members = @($row.state.GetExternalStateHierarchies() | Where-Object { $_.Item -and $_.Item.ObjectId -ne $id -and $_.Item.HealthState -in 'Warning', 'Error' })
                    if ($members.Count) { $dependency = @{ objectId = $id.ToString('D'); memberIds = @($members | ForEach-Object { $_.Item.ObjectId.ToString('D') }) }; break }
                } catch [Microsoft.EnterpriseManagement.Common.ObjectNotFoundException] { }
            }
        }
        if (-not $flapping -or -not $recovered) {
            $from = $now.AddHours(-168)
            $topLevelEvents = @(Get-NativeTransitions $states[0].state $from)
            foreach ($row in ($states | Where-Object { $_.depth -gt 0 -and $_.state.Id } | Select-Object -First 15)) {
                $events = @(Get-NativeTransitions $row.state $from)
                if ($events.Count -and (-not $transition -or $events.Count -gt $transition.events.Count)) {
                    $transition = @{ objectId = $id.ToString('D'); monitorId = $row.state.MonitorId.ToString('D'); events = $events }
                }
                if (-not $recovered -and $events.Count -and $row.state.HealthState -eq 'Success') {
                    $recovered = @{ objectId = $id.ToString('D'); monitorId = $row.state.MonitorId.ToString('D'); events = $events }
                }
                if (-not $flapping -and $events.Count -ge 2) {
                    $oldest = [datetimeoffset]$events[-1].time
                    $latest = [datetimeoffset]$events[0].time
                    if (-not ($topLevelEvents | Where-Object { [datetimeoffset]$_.time -ge $oldest -and [datetimeoffset]$_.time -le $latest })) {
                        $flapping = @{ objectId = $id.ToString('D'); monitorId = $row.state.MonitorId.ToString('D'); events = $events }
                    }
                }
                if ($flapping -and $recovered) { break }
            }
            if (-not $transition -and $topLevelEvents.Count) {
                $transition = @{ objectId = $id.ToString('D'); monitorId = $states[0].state.MonitorId.ToString('D'); events = $topLevelEvents }
            }
        }
        if ($local.unhealthy -and $local.hasHealthy -and $flapping -and $recovered -and $dependency) { break }
    }

    $stage = 'native maintenance fixtures'
    $maintenance = @($group.GetMonitoringObjects([Microsoft.EnterpriseManagement.Monitoring.MonitoringObjectGenericCriteria]::new("InMaintenanceMode = 'True'")) | ForEach-Object {
        try {
            $window = $_.GetMaintenanceWindow()
            if ($window) {
                @{ id = $_.Id.ToString('D'); name = $_.DisplayName; windowObject = $window.MonitoringObjectId.ToString('D')
                    end = Utc $window.ScheduledEndTime; reason = $window.Reason.ToString(); user = $window.User }
            }
        } catch [Microsoft.EnterpriseManagement.Common.ObjectNotFoundException] { }
    })

    $stage = 'native fixture output'
    @{
        managementGroup = $group.Name; since = Utc $since; configuredStates = $configuredStates
        recent = $recent; active = $activeRows; sampledHours = $sampledHours; sampledAlerts = @($alerts | ForEach-Object { Convert-Alert $_ })
        details = $detailRows; estate = $estate; local = $local; transition = $transition; flapping = $flapping; recovered = $recovered
        dependency = $dependency; maintenance = $maintenance
    } | ConvertTo-Json -Depth 15 -Compress
} catch {
    [Console]::Error.WriteLine("$stage failed ($($_.Exception.GetType().Name), line $($_.InvocationInfo.ScriptLineNumber)).")
    exit 1
} finally {
    if ($group) { $group.Dispose() }
}
