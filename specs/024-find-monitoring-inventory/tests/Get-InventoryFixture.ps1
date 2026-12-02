#Requires -Version 5.1
#Requires -PSEdition Desktop
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]+$')][string] $Profile,
    [Parameter(Mandatory)][string] $ExpectedGroup
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$profilePath = Join-Path $repo ".claude/scom-$Profile.json"
try {
    $servers = @((Get-Content -LiteralPath $profilePath -Raw | ConvertFrom-Json).mcpServers.PSObject.Properties)
} catch {
    throw 'The assigned MCP profile could not be read.'
}
if ($servers.Count -ne 1) { throw 'The assigned profile must name one server.' }
$config = $servers[0].Value.env
if (!$config.SCOM_USERNAME -or !$config.SCOM_PASSWORD -or !$config.SCOM_Scom__ManagementServer) {
    throw 'The assigned profile lacks explicit connection details.'
}
$oldUser = $env:SCOM_USERNAME
$oldPassword = $env:SCOM_PASSWORD
try {
    $env:SCOM_USERNAME = $config.SCOM_USERNAME
    $env:SCOM_PASSWORD = $config.SCOM_PASSWORD
    $result = & (Join-Path $repo 'tools/scom/Invoke-ScomSdkProbe.ps1') -ManagementServer $config.SCOM_Scom__ManagementServer -Probe {
        param($group)
        if ($group.Name -cne $ExpectedGroup -or $group.GetUserName() -ine $config.SCOM_USERNAME) { throw 'The lab identity did not match the assignment.' }
        $type = [Microsoft.EnterpriseManagement.Monitoring.PartialMonitoringObject]
        $methods = $group.EntityObjects.GetType().GetMethods()
        $reader = ($methods | Where-Object { $_.Name -eq 'GetObjectReader' -and $_.GetParameters()[0].ParameterType.Name -eq 'ManagementPackClass' }).MakeGenericMethod($type)
        $get = ($methods | Where-Object { $_.Name -eq 'GetObject' -and $_.IsGenericMethod }).MakeGenericMethod($type)
        $readEdges = ($methods | Where-Object { $_.Name -eq 'GetRelationshipObjectsWhereSource' -and $_.GetParameters()[1].ParameterType.Name.StartsWith('ICollection') }).MakeGenericMethod($type)
        function Read-Class($Name) {
            $criterion = [Microsoft.EnterpriseManagement.Configuration.ManagementPackClassCriteria]::new("Name = '$Name'")
            $group.EntityTypes.GetClasses($criterion)
        }
        function Read-Objects($Class) {
            $reader.Invoke($group.EntityObjects, [object[]]@($Class.PSObject.BaseObject, [Microsoft.EnterpriseManagement.Common.ObjectQueryOptions]::new()))
        }
        # Read the role views by class and computer key, independently of inventory's graph walk.
        function New-Row($Item) {
            [ordered]@{
                id=$Item.Id.ToString('D'); displayName=$Item.DisplayName; name=$Item.Name; path=$Item.Path
                fullName=$Item.FullName; health=$Item.HealthState.ToString()
                class=@($Item.GetMostDerivedClasses() | Select-Object -ExpandProperty Name)
            }
        }
        $families = [ordered]@{
            Windows='Microsoft.Windows.Server.Computer'; Unix='Microsoft.Unix.Computer'; Linux='Microsoft.Linux.Computer'
            OS='Microsoft.Windows.Server.OperatingSystem'; Disk='Microsoft.Windows.Server.LogicalDisk'; Filesystem='Microsoft.Unix.LogicalDisk'
            Adapter='Microsoft.Windows.Server.NetworkAdapter'; ComputerAdapter='Microsoft.Windows.ComputerNetworkAdapter'
            IIS='Microsoft.Windows.InternetInformationServices.WebSite'
            IIS10='Microsoft.Windows.InternetInformationServices.10.0.WebSite'; Database='Microsoft.SQLServer.Windows.Database'
        }
        $classes=[ordered]@{}; $rows=[ordered]@{}
        foreach ($key in $families.Keys) {
            $class = Read-Class $families[$key]
            if ($class) {
                $classes[$key] = @($class.Name) + @($class.GetDerivedTypes() | Select-Object -ExpandProperty Name)
                $rows[$key] = @(Read-Objects $class | ForEach-Object { New-Row $_ })
            } else {
                $classes[$key] = $null
                $rows[$key] = @()
            }
        }
        $web = @($rows.Windows | Where-Object { ($_.name -split '\.', 2)[0] -ieq 'WEB01' })
        if ($web.Count -ne 1) { throw 'Expected exactly one Windows server named WEB01.' }
        $selectedDisk = @($rows.Disk | Where-Object { $_.path -ieq $web[0].name -and $_.displayName -ceq 'C:' })
        if ($selectedDisk.Count -ne 1) { throw 'Expected one C: drive in the WEB01 disk view.' }
        $selected = [guid]$selectedDisk[0].id
        $disk = $get.Invoke($group.EntityObjects, [object[]]@($selected,[Microsoft.EnterpriseManagement.Common.ObjectQueryOptions]::new()))
        $service = @(Read-Class 'Microsoft.SystemCenter.HealthService' | ForEach-Object { Read-Objects $_ } | Where-Object DisplayName -eq $web[0].displayName | ForEach-Object { New-Row $_ })
        if (!$service.Count) { throw 'No same-name non-server is visible.' }
        function Monitor-Tree($node) {
            if ($node.Item) { $node.Item }
            foreach ($child in $node.ChildNodes) { Monitor-Tree $child }
        }
        $rules = @($group.Monitoring.GetRules($disk,[Microsoft.EnterpriseManagement.Configuration.ManagementPackRuleCriteria]::Empty))
        $monitors = @(Monitor-Tree ($group.Monitoring.GetMonitorHierarchy($disk)) | Sort-Object Id -Unique)
        $workflows = foreach ($kind in 'rule','monitor') {
            $items = if ($kind -eq 'rule') { $rules } else { $monitors }
            foreach ($wf in $items) {
                $set = $group.Overrides.GetResultantOverrides($disk,$wf)
                $enabled = $wf.Enabled.ToString()
                foreach ($property in $set.ResultantPropertyOverrides.GetEnumerator()) {
                    if ($property.Key.ToString() -ceq 'Enabled') { $enabled = [string]$property.Value.EffectiveValue; break }
                }
                [ordered]@{ id=$wf.Id.ToString('D'); name=$wf.Name; displayName=$wf.DisplayName; kind=$kind; effective=$enabled }
            }
        }
        $active = $group.OperationalData.GetMonitoringAlerts([Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertCriteria]::new('ResolutionState <> 255'), $null)
        $alert = $active | Select-Object -First 1
        if (!$alert) { throw 'No visible alert is available for the unresolved-root check.' }
        try {
            $null = $get.Invoke($group.EntityObjects,[object[]]@($alert.Id,[Microsoft.EnterpriseManagement.Common.ObjectQueryOptions]::new()))
            throw 'The negative fixture resolves to an object.'
        } catch {
            if ($_.Exception.GetBaseException().GetType().Name -ne 'ObjectNotFoundException') { throw }
        }
        $relations = [Collections.Generic.List[Microsoft.EnterpriseManagement.Configuration.ManagementPackRelationship]]::new()
        $relations.Add($group.EntityTypes.GetRelationshipClass([Microsoft.EnterpriseManagement.Configuration.SystemRelationship]::Hosting))
        $relClasses = $group.EntityTypes.GetRelationshipClasses([Microsoft.EnterpriseManagement.Configuration.ManagementPackRelationshipCriteria]::new("Name = 'Microsoft.SQLServer.Windows.ServerComputerContainsDBEngine'"))
        foreach ($r in $relClasses) { $relations.Add($r) }
        $wide = foreach ($computer in $rows.Windows) {
            $watch=[Diagnostics.Stopwatch]::StartNew()
            $edges = $readEdges.Invoke($group.EntityObjects,[object[]]@([guid]$computer.id,$relations,[Microsoft.EnterpriseManagement.Configuration.DerivedClassTraversalDepth]::Recursive,[Microsoft.EnterpriseManagement.Common.TraversalDepth]::OneLevel,[Microsoft.EnterpriseManagement.Common.ObjectQueryOptions]::new()))
            [ordered]@{ computer=$computer.displayName; elapsedMs=$watch.ElapsedMilliseconds; edgeCount=$edges.Count; relationshipClass=@($edges | ForEach-Object { $group.EntityTypes.GetRelationshipClass($_.RelationshipId).Name } | Sort-Object -Unique) }
        }
        [ordered]@{ observedAtUtc=[datetime]::UtcNow.ToString('o'); managementGroup=$group.Name; identity=$group.GetUserName(); profile=$profile; roles=$rows; classes=$classes; web=$web[0]; disk=New-Row $disk; diskActiveAlerts=@($active | Where-Object MonitoringObjectId -eq $selected).Count; sameNameService=$service; workflows=@($workflows); alertId=$alert.Id.ToString('D'); wide=@($wide) }
    }
} finally {
    $env:SCOM_USERNAME = $oldUser
    $env:SCOM_PASSWORD = $oldPassword
}
$result | ConvertTo-Json -Depth 12
