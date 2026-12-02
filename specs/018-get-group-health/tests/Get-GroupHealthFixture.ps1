#Requires -Version 5.1
#Requires -PSEdition Desktop
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]+$')][string] $Profile,
    [Parameter(Mandatory)][guid] $PrimaryId,
    [string] $SdkPath = (Join-Path $env:ProgramFiles 'Microsoft System Center/Operations Manager/Console/SDK Binaries')
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
$profilePath = Join-Path $root ".claude/scom-$Profile.json"
try { $config = Get-Content -Raw -LiteralPath $profilePath | ConvertFrom-Json }
catch { throw 'The local MCP profile is missing or invalid.' }
$servers = @($config.mcpServers.PSObject.Properties)
if ($servers.Count -ne 1) { throw 'The fixture profile must define one server.' }
$settings = $servers[0].Value.env
$names = 'SCOM_Scom__ManagementServer', 'SCOM_USERNAME', 'SCOM_PASSWORD'
$previous = @{}
foreach ($name in $names) {
    $previous[$name] = [Environment]::GetEnvironmentVariable($name)
    [Environment]::SetEnvironmentVariable($name, $settings.$name)
}

try {
    & "$root/tools/scom/Invoke-ScomSdkProbe.ps1" -ManagementServer $env:SCOM_Scom__ManagementServer -SdkPath $SdkPath -Probe {
        param($group)
        $objectManager = [Microsoft.EnterpriseManagement.IEntityObjectsManagement]
        $objectType = [Microsoft.EnterpriseManagement.Monitoring.PartialMonitoringObject]
        $groupClass = $group.EntityTypes.GetClass([Microsoft.EnterpriseManagement.Configuration.SystemClass]::Group)
        $containment = $group.EntityTypes.GetRelationshipClass([Microsoft.EnterpriseManagement.Configuration.SystemRelationship]::Containment)
        $oneLevel = [Microsoft.EnterpriseManagement.Common.TraversalDepth]::OneLevel
        $derived = [Microsoft.EnterpriseManagement.Configuration.DerivedClassTraversalDepth]::Recursive
        $methods = $objectManager.GetMethods()
        $get = ($methods | Where-Object {
            $_.Name -eq 'GetObject' -and $_.IsGenericMethodDefinition -and $_.GetParameters().Count -eq 2 -and $_.GetParameters()[0].ParameterType -eq [guid]
        }).MakeGenericMethod($objectType)
        $reader = ($methods | Where-Object {
            $_.Name -eq 'GetObjectReader' -and $_.GetParameters().Count -eq 2 -and $_.GetParameters()[0].ParameterType.Name -eq 'ManagementPackClass'
        }).MakeGenericMethod($objectType)
        $related = ($methods | Where-Object {
            $_.Name -eq 'GetRelatedObjects' -and $_.GetParameters().Count -eq 3 -and $_.GetParameters()[0].ParameterType -eq [guid]
        }).MakeGenericMethod($objectType)
        $relationships = ($methods | Where-Object {
            $_.Name -eq 'GetRelationshipObjectsWhereSource' -and $_.GetParameters().Count -eq 5 -and $_.GetParameters()[1].ParameterType.Name -eq 'ManagementPackRelationship'
        }).MakeGenericMethod($objectType)
        $queryType = [Microsoft.EnterpriseManagement.Common.ObjectQueryOptions]

        function Get-CheckoutClass([string] $classSuffix) {
            $class = @($group.EntityTypes.GetClasses([Microsoft.EnterpriseManagement.Configuration.ManagementPackClassCriteria]::new("Name = 'Cookdown.Lab.Party.Checkout.$classSuffix'")))
            if ($class.Count -ne 1) { throw "Expected one Party Checkout $classSuffix class." }
            $class[0]
        }

        function Read-Singleton([string] $classSuffix) {
            $class = Get-CheckoutClass $classSuffix
            $items = @($reader.Invoke($group.EntityObjects, [object[]]@($class, [Activator]::CreateInstance($queryType))))
            if ($items.Count -ne 1) { throw "Expected one Party Checkout $classSuffix instance." }
            $items[0]
        }

        function Convert-FixtureMember($member) {
            $state = [string]$member.HealthState
            $record = [ordered]@{
                id = $member.Id.ToString('D')
                displayName = [string]$member.DisplayName
                state = $state
                isAvailable = [bool]$member.IsAvailable
                inMaintenance = [bool]$member.InMaintenanceMode
            }
            if ($member.Path) { $record.path = [string]$member.Path }
            if ($null -ne $member.StateLastModified) {
                $date = [datetime]$member.StateLastModified
                if ($date.Kind -eq [DateTimeKind]::Local) { $date = $date.ToUniversalTime() }
                $record.stateLastModified = [datetime]::SpecifyKind($date, [DateTimeKind]::Utc).ToString('yyyy-MM-ddTHH:mm:ss.FFFFFFFZ', [cultureinfo]::InvariantCulture)
            }
            [pscustomobject]$record
        }

        function Read-FixtureGroup($item) {
            if (-not $item.IsInstanceOf($groupClass)) { throw "Expected a group for $($item.Id)." }
            $direct = @($related.Invoke($group.EntityObjects, [object[]]@($item.Id, $oneLevel, [Activator]::CreateInstance($queryType))) |
                Sort-Object Id -Unique | ForEach-Object { Convert-FixtureMember $_ })
            $independent = @($relationships.Invoke($group.EntityObjects, [object[]]@($item.Id, $containment, $derived, $oneLevel, [Activator]::CreateInstance($queryType))) |
                Where-Object { -not $_.IsDeleted } | ForEach-Object TargetObject |
                Sort-Object Id -Unique | ForEach-Object { Convert-FixtureMember $_ })
            if ((ConvertTo-Json -InputObject $direct -Compress) -cne (ConvertTo-Json -InputObject $independent -Compress)) {
                throw "One-level objects differ from the independent containment read for $($item.Id)."
            }
            [pscustomobject]@{ id = $item.Id.ToString('D'); displayName = [string]$item.DisplayName; members = $independent }
        }

        $primary = Read-FixtureGroup ($get.Invoke($group.EntityObjects, [object[]]@($PrimaryId, [Activator]::CreateInstance($queryType))))
        $eligible = @($primary.members | Where-Object state -notin 'Success', 'Uninitialized')
        $unhealthy = @($eligible | Where-Object state -in 'Warning', 'Error')
        if ($unhealthy.Count -lt 2 -or $eligible.Count -gt 25 -or $primary.members.Count -le $unhealthy.Count) {
            throw 'The primary group does not qualify for the default and limited member checks.'
        }
        $parent = Read-FixtureGroup (Read-Singleton 'ScopeParent')
        $nested = Read-Singleton 'ScopeNested'
        $endpoint = @($parent.members | Where-Object { $_.displayName -ceq 'Checkout API' -and $_.state -ceq 'Error' })
        if ($endpoint.Count -ne 1) { throw 'Expected one failed Checkout API direct member in the parent.' }
        $endpointObject = $get.Invoke($group.EntityObjects, [object[]]@([guid]$endpoint[0].id, [Activator]::CreateInstance($queryType)))
        if (-not $endpointObject.IsInstanceOf((Get-CheckoutClass 'Endpoint'))) { throw 'The failed direct member has the wrong type.' }
        $service = Read-Singleton 'Service'
        if ($service.IsInstanceOf($groupClass) -or -not $nested.IsInstanceOf($groupClass)) { throw 'The service or nested group has the wrong type.' }
        if ($parent.members.Count -ne 2 -or
            -not @($parent.members | Where-Object { $_.id -eq $nested.Id -and $_.state -ceq 'Uninitialized' }).Count) {
            throw 'The checkout parent does not contain the failed endpoint and Uninitialized nested group.'
        }
        [ordered]@{
            profile = $Profile
            group = $group.Name
            identity = $group.GetUserName()
            recordedAtUtc = [DateTime]::UtcNow.ToString('o')
            primary = $primary
            parent = $parent
            nonGroupId = $service.Id.ToString('D')
        } | ConvertTo-Json -Depth 7
    }
}
finally {
    foreach ($name in $names) { [Environment]::SetEnvironmentVariable($name, $previous[$name]) }
}
