<#
.SYNOPSIS
    Sends one SDK event to a Cookdown.Lab.Fixtures object, to raise an alert or change its health. A lab write with -AllowLabWrite.
.DESCRIPTION
    The Cookdown.Lab.Fixtures pack reacts to SDK events sent to its objects:

      -Kind Warning        event 9001  rule alert, warning   (description: -Message)
      -Kind Critical       event 9002  rule alert, critical  (description: -Message)
      -Kind Parameterised  event 9003  rule alert named "... parameterised alert <Parameter>", with a {n} placeholder filled
      -Kind Unhealthy      event 9101  the SdkEventHealth monitor goes to Error and raises an alert
      -Kind Healthy        event 9100  the monitor goes back to Healthy and its alert auto-resolves

    Rule alerts are suppressed on the description, so send a different -Message to get a new
    alert rather than a repeat count. Use this to build alert fixtures, for example story 004's
    ordered alerts in a time window.

    Without -AllowLabWrite it only finds the object and prints the event it would send.

    Run inside tools/scom/Invoke-ScomPowerShell.ps1. Guide: tests/fixtures/lab/README.md.
.EXAMPLE
    .\tools\scom\Invoke-ScomPowerShell.ps1 { & .\tests\fixtures\lab\scripts\Send-LabFixtureEvent.ps1 -ManagementServer <server> -Object Cookdown.Lab.Fixtures.Computer01 -Kind Warning -Message 'Fixture alert 1' -AllowLabWrite }
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $ManagementServer,
    [Parameter(Mandatory)] [string] $Object,
    [Parameter(Mandatory)] [ValidateSet('Warning', 'Critical', 'Parameterised', 'Unhealthy', 'Healthy')] [string] $Kind,
    [string] $Message = 'Cookdown lab fixture event',
    [string] $Parameter = 'fixture',
    [switch] $AllowLabWrite
)

. (Join-Path $PSScriptRoot 'LabSetup.Common.ps1')

$Numbers = @{ Warning = 9001; Critical = 9002; Parameterised = 9003; Unhealthy = 9101; Healthy = 9100 }
$Publisher = 'Cookdown.Lab.Fixtures'

[void](Connect-LabGroup $ManagementServer)
$entity = Get-SCOMClass -Name 'Cookdown.Lab.Fixtures.Entity'
if ($null -eq $entity) { Stop-Setup 'guard: Cookdown.Lab.Fixtures is not installed (Install-LabFixturePacks.ps1).' }
$found = @(Get-SCOMClassInstance -Class $entity | Where-Object { $_.DisplayName -ceq $Object })
if ($found.Count -ne 1) { Stop-Setup "guard: object '$Object' was found $($found.Count) times among Cookdown.Lab.Fixtures objects, not once." }
# Get-SCOMClassInstance returns a MonitoringObject, which can take an SDK event directly.
$target = $found[0]

"SEND event $($Numbers[$Kind]) ($Kind) to $Object ($($target.Id))"
if (-not $AllowLabWrite) {
    Write-PlanOnly
    exit 0
}

try {
    $event = New-Object Microsoft.EnterpriseManagement.Monitoring.CustomMonitoringEvent($Publisher, $Numbers[$Kind])
    $event.Message = New-Object Microsoft.EnterpriseManagement.Monitoring.CustomMonitoringEventMessage($Message)
    $event.Channel = 'Application'
    $event.LoggingComputer = $env:COMPUTERNAME
    $event.User = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $event.LevelId = if ($Kind -in 'Critical', 'Unhealthy') { 1 } elseif ($Kind -eq 'Healthy') { 4 } else { 2 }
    $event.Parameters.Add($Parameter)
    $event.TimeGenerated = [DateTime]::UtcNow
    $target.InsertCustomMonitoringEvent($event)
}
catch { Stop-Setup "send: $($_.Exception.Message)" }
"PASS event sent at $([DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')). The alert or state change follows within a minute."
exit 0
