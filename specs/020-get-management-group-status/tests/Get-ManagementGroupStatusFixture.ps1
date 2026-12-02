#Requires -Version 5.1
#Requires -PSEdition Desktop
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]+$')][string] $Profile,
    [string] $OutputPath,
    [string] $SdkPath = (Join-Path $env:ProgramFiles 'Microsoft System Center/Operations Manager/Console/SDK Binaries')
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
try {
    $config = Get-Content -Raw -LiteralPath "$root/.claude/scom-$Profile.json" | ConvertFrom-Json
    $servers = @($config.mcpServers.PSObject.Properties)
    if ($servers.Count -ne 1) { throw }
    $settings = $servers[0].Value.env
} catch { throw 'The local MCP profile must name exactly one lab server.' }

$names = 'SCOM_Scom__ManagementServer', 'SCOM_USERNAME', 'SCOM_PASSWORD'
$previous = @{}
foreach ($name in $names) {
    $previous[$name] = [Environment]::GetEnvironmentVariable($name)
    [Environment]::SetEnvironmentVariable($name, $settings.$name)
}

try {
    $record = & "$root/tools/scom/Invoke-ScomSdkProbe.ps1" -ManagementServer $env:SCOM_Scom__ManagementServer -SdkPath $SdkPath -Probe {
        param($group)
        $begin = [DateTime]::UtcNow.ToString('o')
        $pmo = [Microsoft.EnterpriseManagement.Monitoring.PartialMonitoringObject]
        $methods = [Microsoft.EnterpriseManagement.IEntityObjectsManagement].GetMethods()
        $get = ($methods | Where-Object {
            $_.Name -eq 'GetObject' -and $_.IsGenericMethodDefinition -and $_.GetParameters().Count -eq 2 -and
            $_.GetParameters()[0].ParameterType -eq [guid]
        }).MakeGenericMethod($pmo)
        $classReader = ($methods | Where-Object {
            $_.Name -eq 'GetObjectReader' -and $_.GetParameters().Count -eq 2 -and
            $_.GetParameters()[0].ParameterType.Name -eq 'ManagementPackClass'
        }).MakeGenericMethod($pmo)
        $filteredReader = ($methods | Where-Object {
            $_.Name -eq 'GetObjectReader' -and $_.GetParameters().Count -eq 3 -and
            $_.GetParameters()[0].ParameterType.Name -eq 'EnterpriseManagementObjectGenericCriteria' -and
            $_.GetParameters()[1].ParameterType.Name -eq 'ManagementPackClass'
        }).MakeGenericMethod($pmo)
        $options = [Microsoft.EnterpriseManagement.Common.ObjectQueryOptions]::Default

        function Get-FixtureClass([string] $Name) {
            $matches = @($group.EntityTypes.GetClasses([Microsoft.EnterpriseManagement.Configuration.ManagementPackClassCriteria]::new("Name = '$Name'")))
            if ($matches.Count -ne 1) { throw "Expected one class for $Name." }
            $matches[0]
        }

        function Read-FixtureObject([guid] $Id) {
            $object = $get.Invoke($group.EntityObjects, [object[]] @($Id, $options))
            if (!$object -or $object.Id -ne $Id -or $object.IsDeleted) { throw "Unavailable fixture object $Id." }
            $object
        }

        $watcherClass = Get-FixtureClass 'Microsoft.SystemCenter.HealthServiceWatcher'
        $watchers = @(foreach ($watcher in $classReader.Invoke($group.EntityObjects, [object[]] @($watcherClass, $options))) { $watcher })
        $open = [Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertCriteria]::new('ResolutionState <> 255')
        $nonGateways = [Collections.Generic.List[object]]::new()
        foreach ($server in $group.Administration.GetAllManagementServers()) {
            if (!$server.IsGateway) { $nonGateways.Add($server) }
        }
        $nonGateways.Sort([Comparison[object]]{
            param($Left, $Right)
            $byName = [StringComparer]::OrdinalIgnoreCase.Compare($Left.DisplayName, $Right.DisplayName)
            if ($byName) { return $byName }
            [StringComparer]::Ordinal.Compare($Left.Id.ToString('D'), $Right.Id.ToString('D'))
        })
        if (!$nonGateways.Count) { throw 'No qualifying management server.' }

        $serverDetails = @(foreach ($server in $nonGateways) {
            if (!$server.HostedHealthService) { throw "Missing hosted health service for $($server.Id)." }
            $service = Read-FixtureObject $server.HostedHealthService.Id
            $computer = Read-FixtureObject $server.Id
            $matched = @($watchers | Where-Object { $_.Name -ieq $service.Id.ToString('D') })
            if ($matched.Count -ne 1) { throw "Expected exactly one watcher for $($service.Id)." }
            $one = [Microsoft.EnterpriseManagement.Common.TraversalDepth]::OneLevel
            $recursive = [Microsoft.EnterpriseManagement.Common.TraversalDepth]::Recursive
            $computerAlerts = @($group.OperationalData.GetMonitoringAlerts($computer.Id, $open, $recursive, $null))
            $watcherAlerts = @($group.OperationalData.GetMonitoringAlerts($matched[0].Id, $open, $one, $null))
            $unique = @{}
            foreach ($alert in ($computerAlerts + $watcherAlerts)) {
                $id = $alert.Id.ToString('D')
                $row = [ordered]@{ id = $id; severity = [int]$alert.Severity; resolution = [int]$alert.ResolutionState }
                if ($row.resolution -eq 255 -or ($unique.ContainsKey($id) -and
                    ($unique[$id].severity -ne $row.severity -or $unique[$id].resolution -ne $row.resolution))) {
                    throw "Alert $id changed during the scope reads."
                }
                $unique[$id] = $row
            }
            $counts = [ordered]@{ error = 0; warning = 0; information = 0 }
            foreach ($row in $unique.Values) {
                switch ($row.severity) {
                    0 { $counts.information++ }
                    1 { $counts.warning++ }
                    2 { $counts.error++ }
                    default { throw 'The fixture has an unknown open alert severity.' }
                }
            }
            $projected = [ordered]@{
                displayName = [string]$server.DisplayName; computerId = $computer.Id.ToString('D')
                healthServiceId = $service.Id.ToString('D'); state = $service.HealthState.ToString()
                isAvailable = [bool]$service.IsAvailable
            }
            if ($server.Version) { $projected.reportedVersion = [string]$server.Version }
            $projected.openAlerts = $counts
            [pscustomobject]@{
                server = $projected; watcherId = $matched[0].Id.ToString('D')
                alerts = @($unique.Keys | Sort-Object | ForEach-Object { $unique[$_] })
            }
        })

        $agentClass = Get-FixtureClass 'Microsoft.SystemCenter.Agent'
        $nullCriteria = [Microsoft.EnterpriseManagement.Monitoring.MonitoringObjectGenericCriteria]::new('IsAvailable IS NULL')
        $nullIds = [Collections.Generic.HashSet[guid]]::new()
        foreach ($row in $filteredReader.Invoke($group.EntityObjects, [object[]] @($nullCriteria, $agentClass, $options))) {
            [void]$nullIds.Add($row.Id)
        }
        $seen = [Collections.Generic.HashSet[guid]]::new()
        $agentCounts = [ordered]@{ total = 0; available = 0; notAvailable = 0; success = 0; warning = 0; error = 0; uninitialized = 0; inMaintenance = 0 }
        $agents = @(foreach ($row in ($group.Administration.GetPartialAgentManagedComputers() | Sort-Object HealthServiceId)) {
            $agent = Read-FixtureObject $row.HealthServiceId
            if (!$seen.Add($agent.Id) -or !$agent.IsInstanceOf($agentClass) -or $row.HealthState -ne $agent.HealthState) {
                throw "Administration and Agent object differ for $($agent.Id)."
            }
            $isAvailable = if (!$nullIds.Contains($agent.Id)) { [bool]$row.IsAvailable } else { $null }
            if ($null -ne $isAvailable -and $isAvailable -ne [bool]$agent.IsAvailable) { throw "Availability differs for $($agent.Id)." }
            $agentCounts.total++
            switch ($agent.HealthState.ToString()) {
                'Success' { $agentCounts.success++ }
                'Warning' { $agentCounts.warning++ }
                'Error' { $agentCounts.error++ }
                default { $agentCounts.uninitialized++ }
            }
            if ($null -ne $isAvailable) {
                if ($isAvailable) { $agentCounts.available++ } else { $agentCounts.notAvailable++ }
            }
            if ($agent.InMaintenanceMode) { $agentCounts.inMaintenance++ }
            [pscustomobject]@{
                id = $agent.Id.ToString('D'); name = [string]$row.Name; state = $agent.HealthState.ToString()
                isAvailable = $isAvailable; inMaintenance = [bool]$agent.InMaintenanceMode
            }
        })
        if (!$nullIds.IsSubsetOf($seen)) { throw 'The Administration population omits an agent with missing availability.' }
        [ordered]@{
            profile = $Profile; group = $group.Name; identity = $group.GetUserName()
            startedAtUtc = $begin; recordedAtUtc = [DateTime]::UtcNow.ToString('o')
            managementServers = @($serverDetails | ForEach-Object server); agents = $agentCounts
            serverEvidence = $serverDetails; agentEvidence = $agents
        }
    }
    $json = ConvertTo-Json -InputObject $record -Depth 10
    if ($OutputPath) { [IO.File]::WriteAllText([IO.Path]::GetFullPath($OutputPath), $json, [Text.UTF8Encoding]::new($false)) }
    $json
} finally {
    foreach ($name in $names) { [Environment]::SetEnvironmentVariable($name, $previous[$name]) }
}
