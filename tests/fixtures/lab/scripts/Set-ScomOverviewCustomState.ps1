#Requires -Version 5.1
#Requires -PSEdition Desktop
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $ManagementServer,
    [Parameter(Mandatory)][string] $ExpectedGroup,
    [Parameter(Mandatory)][guid] $AlertId,
    [Parameter(Mandatory)][guid] $ObjectId,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string] $Message,
    [switch] $AllowLabWrite
)

. (Join-Path $PSScriptRoot 'LabSetup.Common.ps1')

if (!$env:SCOM_USERNAME -or !$env:SCOM_PASSWORD) { throw 'Set the assigned lab identity before running this script.' }
if ($AlertId -eq [guid]::Empty -or $ObjectId -eq [guid]::Empty) { throw 'Supply the exact generated alert and target object IDs.' }

$group = Connect-LabGroup $ManagementServer
$identity = $group.GetUserName()
if ($group.Name -cne $ExpectedGroup -or $identity -ine $env:SCOM_USERNAME) {
    throw 'The SDK did not confirm the assigned lab group and identity.'
}
$ruleCriteria = [Microsoft.EnterpriseManagement.Configuration.ManagementPackRuleCriteria]::new(
    "Name = 'Cookdown.Lab.Fixtures.Rule.RaiseWarningAlert'"
)
$rules = @((Get-LabMonitoring $group).GetRules($ruleCriteria) | ForEach-Object { $_ })
$states = @($group.OperationalData.GetMonitoringAlertResolutionStates() | Where-Object ResolutionState -eq 160)
if ($rules.Count -ne 1 -or $states.Count -ne 1 -or $states[0].Name -cne 'Cookdown.Lab.Fixtures.Investigating') {
    throw 'The lab Warning rule and custom state 160 must resolve uniquely.'
}

$criteria = [Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertCriteria]::new("Id = '$($AlertId.ToString('D'))'")
function Read-GeneratedWarning {
    $matches = @($group.OperationalData.GetMonitoringAlerts($criteria, $null) | ForEach-Object { $_ })
    if ($matches.Count -ne 1) { throw 'The generated alert ID did not resolve to exactly one row.' }
    $row = $matches[0]
    if ($row.Id -ne $AlertId -or $row.MonitoringObjectId -ne $ObjectId -or
        $row.MonitoringRuleId -ne $rules[0].Id -or $row.IsMonitorAlert -or
        [int]$row.Severity -ne 1 -or $row.Description -cne $Message) {
        throw 'The alert does not match the generated Warning fixture.'
    }
    $row
}

$alert = Read-GeneratedWarning
$originalState = [int]$alert.ResolutionState
if ($originalState -notin 0,160) { throw 'The generated fixture is neither New nor already in state 160.' }
if ($AllowLabWrite -and $originalState -eq 0) {
    $alert.ResolutionState = [byte]160
    $alert.Update('Story 021 generated Warning fixture')
    $alert = Read-GeneratedWarning
    if ($alert.ResolutionState -ne 160) { throw 'The generated alert did not read back in state 160.' }
}
[pscustomobject]@{
    managementGroup = $group.Name
    identity = $identity
    alertId = $AlertId
    objectId = $ObjectId
    originalState = $originalState
    observedState = [int]$alert.ResolutionState
    targetState = 160
    applied = [bool]($AllowLabWrite -and $originalState -eq 0)
}
