#Requires -Version 7.5
param([Parameter(Mandatory)][string] $Profile, [string] $FixturePath, [string] $ResultPath)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/ManagementGroupStatusCheck.ps1"
$trace = Invoke-ManagementGroupStatusCheck $Profile 'Compare'
Assert-StatusValue $trace.result @{
    managementGroupStatus = @{ managementServers=$trace.before.managementServers; agents=$trace.before.agents }
} 'Management group status'
Save-ManagementGroupStatusCheck $trace 'test-management-group-status-compare' @(
    'The client sent an empty argument object.'
    'Each server row and typed severity count matched independently traversed and deduplicated alerts.'
    'All eight typed agent counts matched the independent Administration and health-service record with qualifying maintenance.'
)
exit $LASTEXITCODE
