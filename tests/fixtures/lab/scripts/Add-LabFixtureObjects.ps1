<#
.SYNOPSIS
    Inserts the Cookdown.Lab.Fixtures objects through the lab's fixture connector. A lab write with -AllowLabWrite.
.DESCRIPTION
    The Cookdown.Lab.Fixtures pack defines its classes but no discovery for them: its objects are
    inserted through the SDK by a connector, as the prototype lab did. This script:

    - sets up and initialises the connector Cookdown.Lab.Fixtures.Connector, with the prototype's
      fixed ID, if it is missing;
    - inserts any of these objects that are missing:
        Computer: Computer01, Computer02, MaintenanceTarget, each hosting an operating system,
                  which hosts disk C:
        Workbench: Unrelated, Parameterised, CustomFields, History
      Names are prefixed with Cookdown.Lab.Fixtures., as in the prototype lab.

    Objects that already exist are left as they are. Nothing is ever removed.

    The pack's rules and monitor act on SDK events sent to these objects: see
    Send-LabFixtureEvent.ps1. Import the pack first (Install-LabFixturePacks.ps1).

    Without -AllowLabWrite it only reads SCOM and prints what it would insert.

    Run inside tools/scom/Invoke-ScomPowerShell.ps1. Guide: tests/fixtures/lab/README.md.
.EXAMPLE
    .\tools\scom\Invoke-ScomPowerShell.ps1 { & .\tests\fixtures\lab\scripts\Add-LabFixtureObjects.ps1 -ManagementServer <server> -AllowLabWrite }
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $ManagementServer,
    [switch] $AllowLabWrite
)

. (Join-Path $PSScriptRoot 'LabSetup.Common.ps1')

$ConnectorId = [guid]'3c6b9d2e-8f41-4a57-b0c2-6d1e0f7a9b13'
$ConnectorName = 'Cookdown.Lab.Fixtures.Connector'
$Prefix = 'Cookdown.Lab.Fixtures.'
$Computers = @('Computer01', 'Computer02', 'MaintenanceTarget')
$Workbenches = @('Unrelated', 'Parameterised', 'CustomFields', 'History')

$group = Connect-LabGroup $ManagementServer

function Get-ClassByName([string] $Name) {
    $found = @($group.EntityTypes.GetClasses([Microsoft.EnterpriseManagement.Configuration.ManagementPackClassCriteria]::new("Name = '$Name'")))
    if ($found.Count -ne 1) { Stop-Setup "guard: class $Name was found $($found.Count) times. Import Cookdown.Lab.Fixtures first (Install-LabFixturePacks.ps1)." }
    return $found[0]
}
$entityClass = Get-ClassByName 'System.Entity'
$computerClass = Get-ClassByName 'Cookdown.Lab.Fixtures.Computer'
$osClass = Get-ClassByName 'Cookdown.Lab.Fixtures.OperatingSystem'
$diskClass = Get-ClassByName 'Cookdown.Lab.Fixtures.Disk'
$workbenchClass = Get-ClassByName 'Cookdown.Lab.Fixtures.Workbench'

# Sets one property through the class's own property object, which works in Windows PowerShell 5.1.
function Set-Prop($Object, $Class, [string] $Name, [string] $Value) {
    $property = $Class.PropertyCollection[$Name]
    if ($null -eq $property) { Stop-Setup "guard: class $($Class.Name) has no property $Name." }
    $Object.Item($property).Value = $Value
}

function Get-DisplayNames($Class) {
    return @(Get-SCOMClassInstance -Class (Get-SCOMClass -Id $Class.Id) | ForEach-Object { $_.DisplayName })
}

# --- Connector.
$connector = $null
try { $connector = $group.ConnectorFramework.GetConnector($ConnectorId) }
catch [Microsoft.EnterpriseManagement.Common.ObjectNotFoundException] { $connector = $null }
if ($null -eq $connector) { "SETUP connector $ConnectorName ($ConnectorId)" }
elseif (-not $connector.Initialized) { "INITIALISE connector $ConnectorName" }
else { "EXISTS connector $ConnectorName" }

# --- Objects to insert.
$haveComputers = Get-DisplayNames $computerClass
$haveOs = Get-DisplayNames $osClass
$haveDisks = Get-DisplayNames $diskClass
$haveWorkbenches = Get-DisplayNames $workbenchClass
$plan = @()
foreach ($c in $Computers) {
    $name = $Prefix + $c
    $plan += [pscustomobject]@{ Kind = 'computer'; Name = $name; Missing = $haveComputers -notcontains $name }
    $plan += [pscustomobject]@{ Kind = 'os'; Name = $name; Missing = $haveOs -notcontains "$name operating system" }
    $plan += [pscustomobject]@{ Kind = 'disk'; Name = $name; Missing = $haveDisks -notcontains "$name disk C:" }
}
foreach ($w in $Workbenches) {
    $name = $Prefix + $w
    $plan += [pscustomobject]@{ Kind = 'workbench'; Name = $name; Missing = $haveWorkbenches -notcontains $name }
}
foreach ($p in $plan) { if ($p.Missing) { "INSERT $($p.Kind) $($p.Name)" } else { "EXISTS $($p.Kind) $($p.Name)" } }
$missing = @($plan | Where-Object Missing)

if (-not $AllowLabWrite) {
    Write-PlanOnly
    exit 0
}

try {
    if ($null -eq $connector) {
        $info = New-Object Microsoft.EnterpriseManagement.ConnectorFramework.ConnectorInfo
        $info.Name = $ConnectorName
        $info.DisplayName = $ConnectorName
        $info.Description = 'Inserts the Cookdown lab fixture objects (tests/fixtures/lab).'
        $info.DiscoveryDataIsManaged = $true
        $connector = $group.ConnectorFramework.Setup($info, $ConnectorId)
    }
    if (-not $connector.Initialized) { $connector.Initialize() }
}
catch { Stop-Setup "connector: $($_.Exception.Message)" }

if ($missing.Count -gt 0) {
    $data = New-Object Microsoft.EnterpriseManagement.ConnectorFramework.IncrementalDiscoveryData
    foreach ($p in $missing) {
        switch ($p.Kind) {
            'computer' {
                $o = New-Object Microsoft.EnterpriseManagement.Common.CreatableEnterpriseManagementObject($group, $computerClass)
                Set-Prop $o $computerClass 'FixtureName' ($p.Name)
                Set-Prop $o $entityClass 'DisplayName' ($p.Name)
            }
            'os' {
                $o = New-Object Microsoft.EnterpriseManagement.Common.CreatableEnterpriseManagementObject($group, $osClass)
                Set-Prop $o $computerClass 'FixtureName' ($p.Name)
                Set-Prop $o $entityClass 'DisplayName' ("$($p.Name) operating system")
            }
            'disk' {
                $o = New-Object Microsoft.EnterpriseManagement.Common.CreatableEnterpriseManagementObject($group, $diskClass)
                Set-Prop $o $computerClass 'FixtureName' ($p.Name)
                Set-Prop $o $diskClass 'DeviceId' ('C:')
                Set-Prop $o $entityClass 'DisplayName' ("$($p.Name) disk C:")
            }
            'workbench' {
                $o = New-Object Microsoft.EnterpriseManagement.Common.CreatableEnterpriseManagementObject($group, $workbenchClass)
                Set-Prop $o $workbenchClass 'FixtureName' ($p.Name)
                Set-Prop $o $entityClass 'DisplayName' ($p.Name)
            }
        }
        $data.Add($o)
    }
    try { $data.Commit($connector) }
    catch { Stop-Setup "insert: $($_.Exception.Message)" }
}

# --- Read back. Inserted objects can take a few seconds to appear.
$deadline = [DateTime]::UtcNow.AddSeconds(60)
do {
    $haveComputers = Get-DisplayNames $computerClass
    $haveOs = Get-DisplayNames $osClass
    $haveDisks = Get-DisplayNames $diskClass
    $haveWorkbenches = Get-DisplayNames $workbenchClass
    $gaps = @()
    foreach ($c in $Computers) {
        $name = $Prefix + $c
        if ($haveComputers -notcontains $name) { $gaps += $name }
        if ($haveOs -notcontains "$name operating system") { $gaps += "$name operating system" }
        if ($haveDisks -notcontains "$name disk C:") { $gaps += "$name disk C:" }
    }
    foreach ($w in $Workbenches) { if ($haveWorkbenches -notcontains ($Prefix + $w)) { $gaps += $Prefix + $w } }
    if ($gaps.Count -eq 0) { break }
    Start-Sleep -Seconds 3
} while ([DateTime]::UtcNow -lt $deadline)
if ($gaps.Count -gt 0) { Stop-Setup "read-back: still missing after 60 seconds: $($gaps -join ', ')" }
'PASS every fixture object exists'
exit 0
