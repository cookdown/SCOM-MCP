#Requires -Version 5.1
# Private native observations for Test-ScomLabSourceReads.ps1. Run in Windows PowerShell.
param([switch] $OverviewOnly)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$stage = 'native_connection'

function Get-Id($Item) { $Item.Id.ToString('D') }
function Get-Utc([datetime] $Date) { [datetime]::SpecifyKind($Date, [DateTimeKind]::Utc).ToString('o') }

function Get-Property($Group, [string] $Name) {
    [Microsoft.EnterpriseManagement.ManagementGroup].GetProperty($Name, [Reflection.BindingFlags]'Public, Instance, DeclaredOnly').GetValue($Group)
}

function Get-Monitors($Node) {
    if ($null -ne $Node.Item) { $Node.Item }
    foreach ($child in $Node.ChildNodes) { Get-Monitors $child }
}

try {
    foreach ($name in 'Core', 'Runtime', 'OperationsManager') {
        [void] [Reflection.Assembly]::LoadFrom((Join-Path $env:SCOM_SDK_PATH "Microsoft.EnterpriseManagement.$name.dll"))
    }
    $settings = [Microsoft.EnterpriseManagement.ManagementGroupConnectionSettings]::new($env:SCOM_SERVER)
    if ($env:SCOM_USERNAME) {
        $domain, $user = $env:SCOM_USERNAME -split '\\', 2
        $settings.Domain = $domain
        $settings.UserName = $user
        $settings.Password = ConvertTo-SecureString $env:SCOM_PASSWORD -AsPlainText -Force
    }
    $group = [Microsoft.EnterpriseManagement.ManagementGroup]::new($settings)
    $stage = 'native_alerts'
    $openCriteria = [Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertCriteria]::new('ResolutionState <> 255')
    $open = @($group.GetMonitoringAlerts($openCriteria))
    $fixture = [ordered]@{ group = $group.Name; identity = $group.GetUserName()
        open = @(foreach ($alert in $open) { @{ severity = [int] $alert.Severity; raised = Get-Utc $alert.TimeRaised } }) }
    if ($OverviewOnly) {
        ConvertTo-Json -InputObject $fixture -Depth 4 -Compress
        return
    }

    $stage = 'native_reader_selection'
    $monitoring = Get-Property $group 'Monitoring'
    $methods = [Microsoft.EnterpriseManagement.IEntityObjectsManagement].GetMethods()
    $objectType = [Microsoft.EnterpriseManagement.Monitoring.PartialMonitoringObject]
    $readClass = ($methods | Where-Object {
        $_.Name -eq 'GetObjectReader' -and $_.GetParameters().Count -eq 2 -and $_.GetParameters()[0].ParameterType.Name -eq 'ManagementPackClass'
    }).MakeGenericMethod($objectType)
    $getObject = ($methods | Where-Object {
        $_.Name -eq 'GetObject' -and $_.IsGenericMethodDefinition -and $_.GetParameters().Count -eq 2 -and $_.GetParameters()[0].ParameterType -eq [guid]
    }).MakeGenericMethod($objectType)
    $related = ($methods | Where-Object {
        $_.Name -eq 'GetRelatedObjects' -and $_.IsGenericMethodDefinition -and $_.GetParameters().Count -eq 3 -and $_.GetParameters()[0].ParameterType -eq [guid]
    }).MakeGenericMethod($objectType)
    $options = [Microsoft.EnterpriseManagement.Common.ObjectQueryOptions]::Default
    $one = [Microsoft.EnterpriseManagement.Common.TraversalDepth]::OneLevel

    function Read-Class([string] $Name) {
        $criteria = [Microsoft.EnterpriseManagement.Configuration.ManagementPackClassCriteria]::new("Name = '$Name'")
        $class = $group.EntityTypes.GetClasses($criteria) | Select-Object -First 1
        if ($class) { $readClass.Invoke($group.EntityObjects, [object[]] @($class.PSObject.BaseObject, $options)) }
    }

    $stage = 'native_management_status'
    $fixture.servers = @(foreach ($server in $group.Administration.GetAllManagementServers()) {
        if (-not $server.IsGateway) {
            $service = $server.HostedHealthService
            @{ id = Get-Id $server; version = [string] $server.Version
                healthId = $(if ($service) { Get-Id $service }); state = [string] $service.HealthState; available = $service.IsAvailable }
        }
    })
    $fixture.agents = @($group.Administration.GetPartialAgentManagedComputers()).Count

    $stage = 'native_alert_sources'
    $fixture.alerts = @(foreach ($kind in 'monitor', 'rule') {
        $wantMonitor = $kind -eq 'monitor'
        foreach ($alert in ($open | Where-Object IsMonitorAlert -EQ $wantMonitor | Sort-Object TimeRaised -Descending | Select-Object -First 25)) {
            try {
                $item = $getObject.Invoke($group.EntityObjects, [object[]] @($alert.MonitoringObjectId, $options))
                $workflow = if ($wantMonitor) { $monitoring.GetMonitor($alert.RuleId) } else { $monitoring.GetRule($alert.RuleId) }
                if ($null -eq $item -or $item.IsDeleted -or $null -eq $workflow) { continue }
                @{ id = Get-Id $alert; objectId = Get-Id $item; workflowId = Get-Id $workflow; kind = $kind
                    raised = Get-Utc $alert.TimeRaised; workflowName = $workflow.Name; workflowPack = $workflow.GetManagementPack().Name }
                break
            } catch [System.Management.Automation.MethodInvocationException] { continue }
        }
    })

    $stage = 'native_packs'
    $packs = $group.ManagementPacks
    $fixture.packs = @(foreach ($pack in $packs.GetManagementPacks()) {
        @{ id = Get-Id $pack; name = $pack.Name; version = $pack.Version.ToString(); sealed = [bool] $pack.Sealed }
    })

    $stage = 'native_inventory'
    $computer = Read-Class 'Microsoft.Windows.Server.Computer' | Where-Object { $_.Name -match '\.' } | Sort-Object Name | Select-Object -First 1
    if ($computer) {
        $fixture.computer = @{ id = Get-Id $computer; name = $computer.Name; display = $computer.DisplayName
            state = $computer.HealthState.ToString(); available = [bool] $computer.IsAvailable; maintenance = [bool] $computer.InMaintenanceMode }
    }

    $stage = 'native_group_membership'
    $groups = @(Read-Class 'Microsoft.SystemCenter.AllComputersGroup')
    if (-not $groups.Count) {
        $groupClass = $group.EntityTypes.GetClass([Microsoft.EnterpriseManagement.Configuration.SystemClass]::Group)
        $groups = @($readClass.Invoke($group.EntityObjects, [object[]] @($groupClass.PSObject.BaseObject, $options)) | Select-Object -First 12)
    }
    foreach ($item in $groups) {
        $members = @($related.Invoke($group.EntityObjects, [object[]] @($item.Id, $one, $options)) | Sort-Object Id -Unique)
        if (-not $members.Count) { continue }
        $fixture.memberGroup = @{ id = Get-Id $item; members = @(foreach ($member in $members) {
            @{ id = Get-Id $member; state = $member.HealthState.ToString(); available = [bool] $member.IsAvailable; maintenance = [bool] $member.InMaintenanceMode }
        }) }
        break
    }

    $stage = 'native_effective_workflows'
    $disk = Read-Class 'Microsoft.Windows.Server.LogicalDisk' | Where-Object { $_.DisplayName -eq 'C:' } | Sort-Object Id | Select-Object -First 1
    if ($disk) {
        $workflows = @(foreach ($kind in 'rule', 'monitor') {
            $items = if ($kind -eq 'rule') {
                $monitoring.GetRules($disk, [Microsoft.EnterpriseManagement.Configuration.ManagementPackRuleCriteria]::Empty)
            } else { Get-Monitors ($monitoring.GetMonitorHierarchy($disk)) }
            foreach ($workflow in ($items | Sort-Object Id -Unique)) {
                $effective = $workflow.Enabled.ToString()
                $properties = $group.Overrides.GetResultantOverrides($disk, $workflow).ResultantPropertyOverrides
                foreach ($property in $properties.GetEnumerator()) {
                    if ($property.Key.ToString() -ceq 'Enabled') { $effective = [string] $property.Value.EffectiveValue; break }
                }
                @{ id = Get-Id $workflow; name = $workflow.Name; kind = $kind; value = $effective }
            }
        })
        $fixture.effective = @{ id = Get-Id $disk; workflows = $workflows }
    }

    ConvertTo-Json -InputObject $fixture -Depth 8 -Compress
} catch {
    [Console]::Error.WriteLine("$stage $($_.Exception.GetBaseException().GetType().Name) line $($_.InvocationInfo.ScriptLineNumber)")
    exit 1
} finally {
    if ($group) { $group.Dispose() }
}
