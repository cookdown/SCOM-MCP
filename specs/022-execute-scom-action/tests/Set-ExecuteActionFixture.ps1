#Requires -Version 5.1
#Requires -PSEdition Desktop
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $ManagementServer,
    [Parameter(Mandatory)][string] $ExpectedGroup,
    [Parameter(Mandatory)][ValidateSet('CreateSecond','RaiseSecond','RecoverSecond','RemoveSecond')][string] $Phase,
    [Parameter(Mandatory)][ValidatePattern('^Cookdown\.Lab\.022\.(Removed|Recovered)\.[A-Za-z0-9-]+$')][string] $SecondObjectName,
    [guid] $ExpectedObjectId = [guid]::Empty,
    [guid] $ExpectedErrorEventId = [guid]::Empty,
    [guid] $ExpectedDiagnosticId = [guid]::Empty,
    [string] $PreviewExpiresUtc,
    [switch] $AllowLabWrite
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../../../tests/fixtures/lab/scripts/LabSetup.Common.ps1')

try {
    $group = Connect-LabGroup $ManagementServer
    if ($group.Name -ine $ExpectedGroup) { throw 'Wrong management group.' }

    $packName = 'Cookdown.Lab.AlertActions'
    $packCriteria = [Microsoft.EnterpriseManagement.Configuration.ManagementPackCriteria]::new("Name = '$packName'")
    $packs = @($group.ManagementPacks.GetManagementPacks($packCriteria))
    if ($packs.Count -ne 1 -or [string]$packs[0].Version -ne '1.0.2.0') { throw 'Incorrect fixture pack version.' }
    $className = "$packName.Target"
    $targetClass = Get-SCOMClass -Name $className
    if (!$targetClass) { throw 'Missing fixture class.' }
    $connector = $group.ConnectorFramework.GetConnector([guid]'3c6b9d2e-8f41-4a57-b0c2-6d1e0f7a9b13')
    if (!$connector.Initialized) { throw 'Missing initialized fixture connector.' }
    $matches = @(Get-SCOMClassInstance -Class $targetClass |
        Where-Object { -not $_.IsDeleted -and $_.DisplayName -ceq $SecondObjectName })
    if ($matches.Count -gt 1) { throw 'Secondary fixture name must identify at most one object.' }
    $target = if ($matches.Count) { $matches[0] } else { $null }

    if ($Phase -eq 'CreateSecond') {
        if ($target -or $ExpectedObjectId -ne [guid]::Empty) { throw 'Create requires a new owned name.' }
        if (!$AllowLabWrite) { Write-PlanOnly; return }
        $entityClass = Get-SCOMClass -Name 'System.Entity'
        $new = New-Object Microsoft.EnterpriseManagement.Common.CreatableEnterpriseManagementObject($group, $targetClass)
        $new.Item($targetClass.PropertyCollection['TargetName']).Value = $SecondObjectName
        $new.Item($entityClass.PropertyCollection['DisplayName']).Value = $SecondObjectName
        $data = New-Object Microsoft.EnterpriseManagement.ConnectorFramework.IncrementalDiscoveryData
        $data.Add($new)
        $data.Commit($connector)
        "PASS submitted connector discovery for $SecondObjectName. Record the resulting ID and wait for stored monitor state."
        return
    }

    if (!$target -or $ExpectedObjectId -eq [guid]::Empty -or $target.Id -ne $ExpectedObjectId) {
        throw 'The supplied secondary fixture ID and name do not match.'
    }
    if ($Phase -eq 'RemoveSecond') {
        if (!$AllowLabWrite) { Write-PlanOnly; return }
        $data = New-Object Microsoft.EnterpriseManagement.ConnectorFramework.IncrementalDiscoveryData
        $data.Remove($target)
        $data.Commit($connector)
        "PASS submitted owned connector removal for $ExpectedObjectId. Verify absence and the kept fixture baseline independently."
        return
    }

    $monitoring = Get-LabMonitoring $group
    $monitors = @($monitoring.GetMonitors([Microsoft.EnterpriseManagement.Configuration.ManagementPackMonitorCriteria]::new(
        "Name = '$packName.Monitor.SdkEventHealth'")))
    if ($monitors.Count -ne 1) { throw 'Missing unique fixture monitor.' }
    $monitorList = New-Object 'System.Collections.Generic.List[Microsoft.EnterpriseManagement.Configuration.ManagementPackMonitor]'
    $monitorList.Add($monitors[0])
    $stored = @($target.GetMonitoringStates(
        [System.Collections.Generic.IEnumerable[Microsoft.EnterpriseManagement.Configuration.ManagementPackMonitor]]$monitorList))
    if ($stored.Count -ne 1 -or !$stored[0].Id) { throw 'Wait for the dedicated fixture to have stored monitor state.' }
    $state = $stored[0]
    if ($Phase -eq 'RaiseSecond') {
        if ([string]$state.HealthState -ceq 'Error') { throw 'The second object is already in Error.' }
        $number = 9601
    } else {
        $latest = @($state.GetStateChangeEvents() | Sort-Object TimeGenerated -Descending | Select-Object -First 1)
        if ($latest.Count -ne 1 -or $ExpectedErrorEventId -eq [guid]::Empty -or
            $latest[0].Id -ne $ExpectedErrorEventId -or [string]$state.HealthState -cne 'Error' -or
            [string]$latest[0].NewHealthState -cne 'Error') { throw 'The approved preview Error event is no longer the dedicated fixture state.' }
        $expectedDiagnostic = $monitoring.GetDiagnostic($ExpectedDiagnosticId)
        if (!$expectedDiagnostic -or $expectedDiagnostic.Id -ne $ExpectedDiagnosticId -or
            $expectedDiagnostic.Name -cne "$packName.Diagnostic.StandaloneMarker") {
            throw 'The exact standalone diagnostic ID is required.'
        }
        $now = [DateTimeOffset]::UtcNow
        $expiry = [DateTimeOffset]::MinValue
        if (!$PreviewExpiresUtc -or !$PreviewExpiresUtc.EndsWith('Z', [StringComparison]::Ordinal) -or
            ![DateTimeOffset]::TryParse($PreviewExpiresUtc, [Globalization.CultureInfo]::InvariantCulture,
                [Globalization.DateTimeStyles]::None, [ref]$expiry) -or $expiry -le $now -or $expiry -gt $now.AddMinutes(15)) {
            throw 'The exact current preview expiry is required.'
        }
        $number = 9600
    }
    if (!$AllowLabWrite) { Write-PlanOnly; return }
    $event = New-Object Microsoft.EnterpriseManagement.Monitoring.CustomMonitoringEvent($packName, $number)
    $event.Message = New-Object Microsoft.EnterpriseManagement.Monitoring.CustomMonitoringEventMessage('Cookdown 022 dedicated fixture state change.')
    $event.Channel = 'Application'
    $event.LoggingComputer = $env:COMPUTERNAME
    $event.User = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $event.LevelId = 1
    $event.Parameters.Add('fixture')
    $event.TimeGenerated = [DateTime]::UtcNow
    $target.InsertCustomMonitoringEvent($event)
    "PASS sent fixed event $number to $ExpectedObjectId. Verify the retained state change before proceeding."
}
catch {
    # Do not print SDK exception details or local launch configuration.
    Stop-Setup 'The story 022 provider fixture operation stopped. Verify the exact group, pack, connector, object and state before taking another step.'
}
