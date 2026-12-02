#Requires -Version 5.1
#Requires -PSEdition Desktop
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]+$')][string] $Profile,
    [Parameter(Mandatory)][string] $ExpectedGroup
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../../..')).Path
$profilePath = Join-Path $root ".claude/scom-$Profile.json"
try {
    $servers = @((Get-Content -LiteralPath $profilePath -Raw | ConvertFrom-Json).mcpServers.PSObject.Properties)
} catch {
    throw 'The assigned MCP profile could not be read.'
}
if ($servers.Count -ne 1) { throw 'The MCP profile must contain exactly one server.' }
$config = $servers[0].Value.env
if (!$config.SCOM_Scom__ManagementServer -or !$config.SCOM_USERNAME -or !$config.SCOM_PASSWORD) {
    throw 'The assigned profile must specify a management server and explicit identity.'
}

$previousUser = $env:SCOM_USERNAME
$previousPassword = $env:SCOM_PASSWORD
try {
    $env:SCOM_USERNAME = $config.SCOM_USERNAME
    $env:SCOM_PASSWORD = $config.SCOM_PASSWORD
    $record = & (Join-Path $root 'tools/scom/Invoke-ScomSdkProbe.ps1') -ManagementServer $config.SCOM_Scom__ManagementServer -Probe {
        param($group)
        $identity = $group.GetUserName()
        if ($group.Name -cne $ExpectedGroup -or $identity -ine $config.SCOM_USERNAME) {
            throw 'The SDK did not report the assigned management group and identity.'
        }

        $observedStartUtc = [datetime]::UtcNow
        $columns = [Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertProperty[]]@(
            [Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertProperty]::Id,
            [Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertProperty]::ResolutionState,
            [Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertProperty]::Severity,
            [Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertProperty]::Priority,
            [Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertProperty]::TimeRaised,
            [Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertProperty]::LastModified
        )
        # ResolutionState is a byte. This includes every retained state, including Closed.
        $criterion = [Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertCriteria]::new('ResolutionState >= 0')
        $reader = $group.OperationalData.GetPartialMonitoringAlertReader($criterion, $null, $columns)
        $ids = [Collections.Generic.HashSet[guid]]::new()
        try {
            $reader.BufferSize = 100
            $rows = @(while ($reader.Read()) {
                $values = $reader.GetPartialMonitoringAlert()
                foreach ($column in $columns) {
                    if (!$values.ContainsKey($column) -or $null -eq $values[$column] -or $values[$column] -is [DBNull]) {
                        throw "The partial alert reader omitted $column."
                    }
                }
                $id = [guid]$values[$columns[0]]
                if ($id -eq [guid]::Empty -or !$ids.Add($id)) { throw 'The partial alert reader returned an invalid or duplicate alert ID.' }
                [ordered]@{
                    id = $id.ToString('D')
                    resolutionState = [int]$values[$columns[1]]
                    severity = [int]$values[$columns[2]]
                    priority = [int]$values[$columns[3]]
                    timeRaised = [datetime]::SpecifyKind([datetime]$values[$columns[4]], 'Utc').ToString('o')
                    lastModified = [datetime]::SpecifyKind([datetime]$values[$columns[5]], 'Utc').ToString('o')
                }
            })
        } finally {
            $reader.Dispose()
        }
        [ordered]@{
            profile = $Profile
            managementGroup = $group.Name
            identity = $identity
            observedStartUtc = $observedStartUtc.ToString('o')
            observedEndUtc = [datetime]::UtcNow.ToString('o')
            alerts = $rows
        }
    }
} finally {
    $env:SCOM_USERNAME = $previousUser
    $env:SCOM_PASSWORD = $previousPassword
}
$record | ConvertTo-Json -Depth 5
