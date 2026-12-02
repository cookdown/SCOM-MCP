#Requires -Version 7.4
[CmdletBinding()]
param([Parameter(Mandatory)][string] $HostExecutable)

$ErrorActionPreference = 'Stop'
$launcher = [Diagnostics.ProcessStartInfo]::new((Resolve-Path -LiteralPath $HostExecutable).Path)
$launcher.UseShellExecute = $false
$launcher.CreateNoWindow = $true
[void] $launcher.ArgumentList.Add('--disable-data-warehouse')
foreach ($name in 'SCOM_Scom__ManagementServer', 'SCOM_PASSWORD', 'SCOM_CREDENTIAL_TARGET') {
    [void] $launcher.Environment.Remove($name)
}
# A partial synthetic credential keeps a possible validation regression offline.
$launcher.Environment['SCOM_SERVER'] = '127.0.0.1'
$launcher.Environment['SCOM_USERNAME'] = 'TEST\offline'
$stdio = "$PSScriptRoot/Invoke-McpStdio.ps1"
$offline = @{ Profile = 'offline'; LocalLauncher = $launcher }

$contracts = @{
    scom_find_alerts = @{
        Required = @()
        Properties = @('cursor', 'entityDisplayName', 'limit', 'nameContains', 'raisedWithinHours', 'resolutionState', 'resolutionStates', 'severities')
    }
    scom_get_alert = @{
        Required = @('id')
        Properties = @('id', 'includeContext', 'includeCustomFields', 'includeHistory', 'includeKnowledge')
    }
    scom_list_maintenance = @{
        Required = @()
        Properties = @('endingWithinHours', 'limit', 'nameContains')
    }
    scom_find_objects = @{
        Required = @()
        Properties = @('className', 'healthStates', 'inMaintenanceMode', 'includeDerived', 'limit', 'nameContains', 'pathContains')
    }
    scom_get_health = @{
        Required = @('entity')
        Properties = @('entity', 'includeHealthy', 'limit', 'maxDepth')
    }
    scom_get_state_changes = @{
        Required = @('entity')
        Properties = @('entity', 'limit', 'monitorId', 'monitorNameContains', 'withinHours')
    }
}

$listed = & $stdio @offline -ListTools | Out-String | ConvertFrom-Json -AsHashtable
foreach ($name in $contracts.Keys) {
    $contract = $contracts[$name]
    $tool = $listed.tools | Where-Object name -CEQ $name
    if ($null -eq $tool -or $tool.annotations.readOnlyHint -ne $true -or $tool.inputSchema.additionalProperties -ne $false -or
        (($tool.inputSchema.properties.Keys | Sort-Object) -join ',') -cne (($contract.Properties | Sort-Object) -join ',') -or
        ($tool.inputSchema.required -join ',') -cne ($contract.Required -join ',')) {
        throw "Read-only discovery or argument contract mismatch for $name."
    }
}

$detail = ($listed.tools | Where-Object name -CEQ 'scom_get_alert').inputSchema.properties
if ($detail.includeContext.default -ne $true -or $detail.includeCustomFields.default -ne $false -or
    $detail.includeHistory.default -ne $false -or $detail.includeKnowledge.default -ne $false) {
    throw 'Alert detail defaults no longer match the optional SDK read contract.'
}

$checks = @(
    @{ Tool = 'scom_find_alerts'; Arguments = @{ resolutionState = 0; resolutionStates = @(0, 255) }; Code = 'invalid_resolution_state' }
    @{ Tool = 'scom_find_alerts'; Arguments = @{ severities = @('1') }; Code = 'invalid_severity' }
    @{ Tool = 'scom_find_alerts'; Arguments = @{ raisedWithinHours = 0 }; Code = 'invalid_lookback' }
    @{ Tool = 'scom_get_alert'; Arguments = @{ id = 'not-a-guid' }; Error = 'id must be an alert GUID' }
    @{ Tool = 'scom_list_maintenance'; Arguments = @{ endingWithinHours = 0 }; Error = 'endingWithinHours must be' }
    @{ Tool = 'scom_find_objects'; Arguments = @{ healthStates = @(4) }; Error = 'healthStates must contain' }
    @{ Tool = 'scom_get_health'; Arguments = @{ entity = 'example'; maxDepth = 51 }; Error = 'maxDepth must be' }
    @{ Tool = 'scom_get_state_changes'; Arguments = @{ entity = 'example'; monitorId = '11111111-1111-1111-1111-111111111111'; monitorNameContains = 'Disk' }; Error = 'Give a monitor GUID' }
)

foreach ($check in $checks) {
    $reply = & $stdio @offline -Tool $check.Tool -Arguments $check.Arguments | Out-String | ConvertFrom-Json -AsHashtable
    if ($check.Code) {
        if (-not $reply.isError -or $reply.structuredContent.code -cne $check.Code) {
            throw "Wrong validation code for $($check.Tool). Expected $($check.Code)."
        }
    } elseif ($reply.structuredContent.error -cnotlike "*$($check.Error)*") {
        throw "Wrong validation message for $($check.Tool). Expected text '$($check.Error)'."
    }
}

Write-Output 'Passed six operator read discovery checks, alert detail defaults and eight offline validation cases.'
exit 0
