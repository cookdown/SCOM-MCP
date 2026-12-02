#Requires -Version 5.1
#Requires -PSEdition Desktop
<#
.SYNOPSIS
    Records a read-only SDK observation of story 023's exact Computer02 fixture.
.DESCRIPTION
    Run in 64-bit Windows PowerShell under the coordinator's assigned lab access.
    Pass independently selected Computer and OS IDs. The recorder checks both
    class/name roles and their exact hosting relationship. It emits only JSON and
    never sends an event. Save Error-mode proof records under fixtures/local/.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]+$')][string] $Profile,
    [Parameter(Mandatory)][string] $ExpectedGroup,
    [Parameter(Mandatory)][guid] $ComputerId,
    [Parameter(Mandatory)][guid] $OperatingSystemId,
    [Parameter(Mandatory)][ValidateSet('Baseline', 'Error', 'Restored')][string] $Phase,
    [guid] $GeneratedAlertId = [guid]::Empty,
    [guid] $KnownAlertId = [guid]::Empty
)

$ErrorActionPreference = 'Stop'
if ($ComputerId -eq [guid]::Empty -or $OperatingSystemId -eq [guid]::Empty -or $ComputerId -eq $OperatingSystemId) {
    throw 'Supply two distinct, nonempty fixture object IDs.'
}
if ($Phase -eq 'Restored' -and $GeneratedAlertId -eq [guid]::Empty) {
    throw 'Restored requires the exact generated alert ID from the Error observation.'
}
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../../..')).Path
try {
    $profileFile = Join-Path $root ".claude/scom-$Profile.json"
    $servers = @((Get-Content -LiteralPath $profileFile -Raw | ConvertFrom-Json).mcpServers.PSObject.Properties)
    if ($servers.Count -ne 1) { throw 'Expected one configured server.' }
    $config = $servers[0].Value.env
    if (!$config.SCOM_Scom__ManagementServer -or !$config.SCOM_USERNAME -or !$config.SCOM_PASSWORD) {
        throw 'Expected management server and explicit identity.'
    }
} catch {
    throw 'The assigned local MCP profile could not be read or is incomplete.'
}
if ($KnownAlertId -eq [guid]::Empty) {
    $alertFile = Join-Path $root 'tests/fixtures/local/expected-alert-details.json'
    $KnownAlertId = [guid](Get-Content -LiteralPath $alertFile -Raw | ConvertFrom-Json).monitorAlert.id
    if ($KnownAlertId -eq [guid]::Empty) { throw 'Story 005 monitorAlert.id is empty.' }
}

$priorUser = $env:SCOM_USERNAME
$priorPassword = $env:SCOM_PASSWORD
try {
    $env:SCOM_USERNAME = $config.SCOM_USERNAME
    $env:SCOM_PASSWORD = $config.SCOM_PASSWORD
    $record = & (Join-Path $root 'tools/scom/Invoke-ScomSdkProbe.ps1') -ManagementServer $config.SCOM_Scom__ManagementServer -Probe {
        param($group)
        $start = [datetime]::UtcNow
        $identity = $group.GetUserName()
        if ($group.Name -cne $ExpectedGroup -or $identity -ine $config.SCOM_USERNAME) {
            throw 'The SDK reported a different management group or effective identity.'
        }

        $partial = [Microsoft.EnterpriseManagement.Monitoring.PartialMonitoringObject]
        $entityApi = [Microsoft.EnterpriseManagement.IEntityObjectsManagement]
        $objectById = ($entityApi.GetMethods() | Where-Object {
            $_.Name -eq 'GetObject' -and $_.IsGenericMethodDefinition -and $_.GetParameters().Count -eq 2 -and
            $_.GetParameters()[0].ParameterType -eq [guid]
        }).MakeGenericMethod($partial)
        $relationshipReader = ($entityApi.GetMethods() | Where-Object {
            $_.Name -eq 'GetRelationshipObjectsWhereSource' -and $_.IsGenericMethodDefinition -and
            $_.GetParameters().Count -eq 5 -and $_.GetParameters()[1].ParameterType.Name -eq 'ManagementPackRelationship'
        }).MakeGenericMethod($partial)
        $monitoring = [Microsoft.EnterpriseManagement.EnterpriseManagementGroup].GetProperty('Monitoring', [Reflection.BindingFlags]'Public, Instance, DeclaredOnly').GetValue($group)
        $prefix = 'Cookdown.Lab.Fixtures.'
        $entityState = 'System.Health.EntityState'
        $availability = 'System.Health.AvailabilityState'
        $dependency = $prefix + 'Monitor.ComputerFromOperatingSystem'
        $unit = $prefix + 'Monitor.SdkEventHealth'
        $definitions = @{}
        $objects = @{}
        $observedNodes = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)
        $dependencyCalls = [Collections.Generic.List[object]]::new()

        function Read-Object([guid] $Id) {
            if (!$objects.ContainsKey($Id)) {
                $options = [Microsoft.EnterpriseManagement.Common.ObjectQueryOptions]::new()
                $objects[$Id] = $objectById.Invoke($group.EntityObjects, [object[]]@($Id, $options))
            }
            $objects[$Id]
        }

        function Assert-Role($Object, [string] $Class, [string] $DisplayName) {
            $classNames = @($Object.GetMostDerivedClasses() | ForEach-Object Name)
            if ($Object.IsDeleted -or $Object.DisplayName -cne $DisplayName -or $Class -cnotin $classNames) {
                throw "Object $($Object.Id) does not match the exact fixture role $DisplayName."
            }
        }

        function Read-Definition([guid] $Id) {
            if (!$definitions.ContainsKey($Id)) {
                $definition = $monitoring.GetMonitor($Id)
                if (!$definition -or [string]::IsNullOrEmpty($definition.Name)) { throw "Missing monitor definition $Id." }
                $kind = $definition.GetType().Name
                $row = [ordered]@{ id = $Id.ToString('D'); name = $definition.Name }
                if (![string]::IsNullOrEmpty($definition.DisplayName)) { $row.displayName = $definition.DisplayName }
                switch ($kind) {
                    'ManagementPackUnitMonitor' { $row.kind = 'unit' }
                    'ManagementPackAggregateMonitor' {
                        $row.kind = 'aggregate'
                        $row.rollup = [ordered]@{ algorithm = [string]$definition.Algorithm }
                    }
                    'ManagementPackDependencyMonitor' {
                        $row.kind = 'dependency'
                        $row.rollup = [ordered]@{ algorithm = [string]$definition.Algorithm }
                        if (![string]::IsNullOrEmpty($definition.AlgorithmParameter)) { $row.rollup.algorithmParameter = $definition.AlgorithmParameter }
                        if ($null -ne $definition.MemberInMaintenance) { $row.rollup.memberInMaintenance = [string]$definition.MemberInMaintenance }
                        if ($null -ne $definition.MemberUnAvailable) { $row.rollup.memberUnavailable = [string]$definition.MemberUnAvailable }
                    }
                    default { throw "Unexpected monitor type $kind for $Id." }
                }
                $definitions[$Id] = $row
            }
            $definitions[$Id]
        }

        function Get-NodeKey($Node) {
            '{0:D}/{1:D}' -f [guid]$Node.Item.ObjectId, [guid]$Node.Item.MonitorId
        }

        function Find-StateNode($Tree, [string] $Name) {
            if ((Read-Definition $Tree.Item.MonitorId).name -ceq $Name) { $Tree }
            foreach ($child in $Tree.ChildNodes) { Find-StateNode $child $Name }
        }

        function Require-StateNode($Tree, [string] $Name, [guid] $OwnerId, [string] $State) {
            $matches = @(Find-StateNode $Tree $Name)
            if ($matches.Count -ne 1 -or $matches[0].Item.ObjectId -ne $OwnerId -or [string]$matches[0].Item.HealthState -cne $State) {
                throw "Expected one $Name on $OwnerId in $State."
            }
            $matches[0]
        }

        function Read-ObjectFacts([guid] $Id) {
            $object = Read-Object $Id
            if ($object.IsDeleted -or $null -eq $object.InMaintenanceMode -or $null -eq $object.IsAvailable) {
                throw "Missing required object facts on $Id."
            }
            $facts = [ordered]@{
                id = $Id.ToString('D')
                displayName = $object.DisplayName
                inMaintenance = [bool]$object.InMaintenanceMode
                isAvailable = [bool]$object.IsAvailable
            }
            if (![string]::IsNullOrEmpty($object.Path)) { $facts.path = $object.Path }
            $facts
        }

        # Read a complete filtered adjacency table independently of output order and limits.
        # This small fixture must fit the default; halt rather than exploring a different estate.
        function Read-Graph($Tree) {
            $key = Get-NodeKey $Tree
            if ($observedNodes.ContainsKey($key)) { return }
            if ($observedNodes.Count -ge 25) { throw 'The fixture exceeds the default retained-node bound.' }
            $definition = Read-Definition $Tree.Item.MonitorId
            $state = [string]$Tree.Item.HealthState
            $row = [ordered]@{
                key = $key
                objectId = $Tree.Item.ObjectId.ToString('D')
                monitor = $definition
                state = $state
                childKeys = @()
            }
            $observedNodes.Add($key, $row)
            if ($state -cnotin @('Warning', 'Error')) { return }

            $children = @($Tree.ChildNodes | Where-Object { $null -ne $_ })
            if ($Tree.Item -is [Microsoft.EnterpriseManagement.Monitoring.ExternalRollupMonitoringState]) {
                if ($dependencyCalls.Count -ge 50) { throw 'The fixture exceeds the dependency-read budget.' }
                if ($treeClock.Elapsed.TotalSeconds -ge 30) { throw 'The independent walk reached the dependency deadline.' }
                if ($children.Count) { throw "Dependency $key unexpectedly has in-tree children." }
                $timer = [Diagnostics.Stopwatch]::StartNew()
                $children = @($Tree.Item.GetExternalStateHierarchies())
                $row.memberCount = $children.Count
                $dependencyCalls.Add([ordered]@{ key = $key; members = $children.Count; elapsedMs = $timer.Elapsed.TotalMilliseconds })
            }
            $unhealthy = @($children | Where-Object { [string]$_.Item.HealthState -cin @('Warning', 'Error') })
            if ($row.Contains('memberCount') -and $unhealthy.Count -gt 100) { throw "Dependency $key exceeds the member bound." }
            $row.childKeys = @($unhealthy | ForEach-Object { Get-NodeKey $_ })
            foreach ($child in $unhealthy) { Read-Graph $child }
        }

        # Number the recorded graph only after all edges are known. The independent
        # DFS above never selects nodes using the tool's traversal order or result.
        function Get-GraphOrder([string] $RootKey) {
            $comparison = [Comparison[string]]{
                param($Left, $Right)
                $a = $observedNodes[$Left]
                $b = $observedNodes[$Right]
                if ($a.state -cne $b.state) {
                    if ($a.state -ceq 'Error') { return -1 }
                    return 1
                }
                $byName = [StringComparer]::Ordinal.Compare($a.monitor.name, $b.monitor.name)
                if ($byName) { return $byName }
                $byObject = [StringComparer]::Ordinal.Compare($a.objectId, $b.objectId)
                if ($byObject) { return $byObject }
                [StringComparer]::Ordinal.Compare($a.monitor.id, $b.monitor.id)
            }
            $visited = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
            $hop = @($RootKey)
            while ($hop.Count) {
                $queue = [Collections.Generic.Queue[string]]::new()
                $nextHop = [Collections.Generic.List[string]]::new()
                foreach ($key in $hop) { $queue.Enqueue($key) }
                while ($queue.Count) {
                    $key = $queue.Dequeue()
                    if (!$visited.Add($key)) { continue }
                    $key
                    $row = $observedNodes[$key]
                    $sorted = [string[]]@($row.childKeys)
                    [Array]::Sort($sorted, $comparison)
                    if ($row.monitor.kind -ceq 'dependency') {
                        $nextHop.AddRange($sorted)
                    } else {
                        foreach ($child in $sorted) { $queue.Enqueue($child) }
                    }
                }
                $hop = $nextHop.ToArray()
            }
        }

        $computer = Read-Object $ComputerId
        $os = Read-Object $OperatingSystemId
        Assert-Role $computer ($prefix + 'Computer') ($prefix + 'Computer02')
        Assert-Role $os ($prefix + 'OperatingSystem') ($prefix + 'Computer02 operating system')
        $relationName = $prefix + 'ComputerHostsOperatingSystem'
        $criteria = [Microsoft.EnterpriseManagement.Configuration.ManagementPackRelationshipCriteria]::new("Name = '$relationName'")
        $relationTypes = @($group.EntityTypes.GetRelationshipClasses($criteria))
        if ($relationTypes.Count -ne 1) { throw "Expected one relationship class $relationName." }
        $relations = @($relationshipReader.Invoke($group.EntityObjects, [object[]]@(
            $ComputerId, $relationTypes[0], [Microsoft.EnterpriseManagement.Configuration.DerivedClassTraversalDepth]::None,
            [Microsoft.EnterpriseManagement.Common.TraversalDepth]::OneLevel,
            [Microsoft.EnterpriseManagement.Common.ObjectQueryOptions]::new()
        )) | Where-Object { !$_.IsDeleted })
        if ($relations.Count -ne 1 -or $relations[0].TargetObject.Id -ne $OperatingSystemId) {
            throw 'Computer02 does not have exactly the selected hosted OS.'
        }

        $expectedState = if ($Phase -eq 'Error') { 'Error' } else { 'Success' }
        $computerFacts = Read-ObjectFacts $ComputerId
        $osFacts = Read-ObjectFacts $OperatingSystemId
        if ($computerFacts.inMaintenance -or $osFacts.inMaintenance -or !$computerFacts.isAvailable -or !$osFacts.isAvailable) {
            throw 'The selected fixture objects must be available and outside maintenance.'
        }
        $osTree = $os.GetStateHierarchy()
        $osAvailability = Require-StateNode $osTree $availability $OperatingSystemId $expectedState
        $osUnit = Require-StateNode $osAvailability $unit $OperatingSystemId $expectedState
        $treeStart = [datetime]::UtcNow
        $treeClock = [Diagnostics.Stopwatch]::StartNew()
        $tree = $computer.GetStateHierarchy()
        $rootReadMs = $treeClock.Elapsed.TotalMilliseconds
        Read-Graph $tree
        $graphElapsedMs = $treeClock.Elapsed.TotalMilliseconds
        $top = Require-StateNode $tree $entityState $ComputerId $expectedState
        $computerAvailability = Require-StateNode $top $availability $ComputerId $expectedState
        $computerDependency = Require-StateNode $computerAvailability $dependency $ComputerId $expectedState
        $def = Read-Definition $computerDependency.Item.MonitorId
        if ($def.rollup.algorithm -cne 'WorstOf' -or $computerDependency.Item.RelationshipId -ne $relationTypes[0].Id -or
            $computerDependency.Item.TargetMonitorId -ne $osAvailability.Item.MonitorId) {
            throw 'The dependency definition or target monitor differs from the required WorstOf OS route.'
        }
        $pathKeys = @(@($top, $computerAvailability, $computerDependency, $osAvailability, $osUnit) | ForEach-Object { Get-NodeKey $_ })
        if ($Phase -eq 'Error') {
            for ($i = 0; $i -lt $pathKeys.Count - 1; $i++) {
                $parent = $observedNodes[$pathKeys[$i]]
                if (!$parent -or $pathKeys[$i + 1] -cnotin $parent.childKeys) { throw 'The recorded Error path is missing an expected direct edge.' }
            }
            $leaf = $observedNodes[$pathKeys[-1]]
            if ($leaf.state -cne 'Error' -or $leaf.childKeys.Count) { throw 'The OS unit must be an Error leaf.' }
        }

        $open = [Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertCriteria]::new('ResolutionState <> 255')
        $openTargetAlerts = @($group.OperationalData.GetMonitoringAlerts(
            $OperatingSystemId, $open, [Microsoft.EnterpriseManagement.Common.TraversalDepth]::OneLevel, $null
        ) | Where-Object {
            $_.IsMonitorAlert -and $_.MonitoringObjectId -eq $OperatingSystemId -and $_.MonitoringRuleId -eq $osUnit.Item.MonitorId
        })
        $alert = $null
        if ($Phase -eq 'Error') {
            if ($openTargetAlerts.Count -ne 1) { throw 'Expected exactly one open monitor alert for the OS unit.' }
            $alert = $openTargetAlerts[0]
            if ($GeneratedAlertId -ne [guid]::Empty -and $alert.Id -ne $GeneratedAlertId) { throw 'The open alert ID differs from the owned alert.' }
        } elseif ($openTargetAlerts.Count) {
            throw 'The OS unit has a pre-existing or unclosed monitor alert.'
        }
        if ($Phase -eq 'Restored') {
            $alert = $group.OperationalData.GetMonitoringAlert($GeneratedAlertId)
            if (!$alert.IsMonitorAlert -or $alert.MonitoringObjectId -ne $OperatingSystemId -or
                $alert.MonitoringRuleId -ne $osUnit.Item.MonitorId -or $alert.ResolutionState -ne 255) {
                throw 'The exact generated OS monitor alert has not auto-resolved.'
            }
        }

        $knownAlert = $group.OperationalData.GetMonitoringAlert($KnownAlertId)
        if (!$knownAlert.IsMonitorAlert -or ($alert -and $alert.Id -eq $KnownAlertId) -or $knownAlert.MonitoringObjectId -eq $OperatingSystemId) {
            throw 'The independently known alert is not the separate story 005 monitor fixture.'
        }
        try {
            $null = Read-Object $KnownAlertId
            throw 'The recorded known alert ID unexpectedly resolved as an object.'
        } catch {
            $failure = $_.Exception
            while ($failure.InnerException) { $failure = $failure.InnerException }
            if ($failure -isnot [Microsoft.EnterpriseManagement.Common.ObjectNotFoundException]) { throw }
        }

        $rootKey = Get-NodeKey $tree
        $orderedKeys = @(Get-GraphOrder $rootKey)
        if ($orderedKeys.Count -ne $observedNodes.Count) { throw 'The graph contains an unnumbered node.' }
        $cutLimit = $null
        if ($Phase -eq 'Error') {
            $cutLimit = [Array]::IndexOf($orderedKeys, $pathKeys[2]) + 1
            if ($cutLimit -lt 1 -or $cutLimit -ge $orderedKeys.Count) { throw 'The required dependency is not an interior node.' }
        }
        $keys = [string[]]@($observedNodes.Keys)
        [Array]::Sort($keys, [StringComparer]::Ordinal)
        $objectIds = [string[]]@($keys | ForEach-Object { $observedNodes[$_].objectId } | Select-Object -Unique)
        [Array]::Sort($objectIds, [StringComparer]::Ordinal)
        [ordered]@{
            profile = $Profile
            managementGroup = $group.Name
            identity = $identity
            phase = $Phase
            observedStartUtc = $start.ToString('o')
            observedEndUtc = [datetime]::UtcNow.ToString('o')
            treeStartUtc = $treeStart.ToString('o')
            computer = $computerFacts
            operatingSystem = $osFacts
            relationshipId = $relationTypes[0].Id.ToString('D')
            rootKey = $rootKey
            orderedKeys = $orderedKeys
            cutLimit = $cutLimit
            requiredPath = $pathKeys
            requiredPathState = $expectedState
            nodes = @($keys | ForEach-Object { $observedNodes[$_] })
            objectFacts = @($objectIds | ForEach-Object { Read-ObjectFacts ([guid]$_) })
            knownAlertId = $KnownAlertId.ToString('D')
            fixtureAlert = $(if ($alert) {
                [ordered]@{
                    id = $alert.Id.ToString('D')
                    objectId = $alert.MonitoringObjectId.ToString('D')
                    monitorId = $alert.MonitoringRuleId.ToString('D')
                    resolutionState = [int]$alert.ResolutionState
                    timeRaisedUtc = [datetime]::SpecifyKind($alert.TimeRaised, [DateTimeKind]::Utc).ToString('o')
                }
            })
            sdkReadMetrics = [ordered]@{
                rootTreeElapsedMs = $rootReadMs
                independentGraphElapsedMs = $graphElapsedMs
                dependencyCalls = $dependencyCalls.ToArray()
            }
        }
    }
} finally {
    $env:SCOM_USERNAME = $priorUser
    $env:SCOM_PASSWORD = $priorPassword
}
$record | ConvertTo-Json -Depth 12
