#Requires -Version 7.5
param([Parameter(Mandatory)][string] $Profile, [string] $FixturePath, [string] $ResultPath)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/ManagementGroupStatusCheck.ps1"
$trace = Invoke-ManagementGroupStatusCheck $Profile 'Filter'
Assert-StatusValue $trace.result @{
    code='unknown_argument'; tool=$tool; unknownArguments=@('managementServer'); acceptedArguments=@()
    recovery="Use the advertised input schema or call scom_get_help for this tool's accepted arguments."
} 'Unknown argument result'
Save-ManagementGroupStatusCheck $trace 'test-management-group-status-server-filter' @(
    'The client sent exactly managementServer with the independently recorded server name.'
    'The matched MCP error named managementServer as unsupported and listed no accepted keys or management group status.'
)
exit $LASTEXITCODE
