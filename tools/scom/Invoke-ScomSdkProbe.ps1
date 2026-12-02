<#
.SYNOPSIS
    Try a SCOM SDK call in 64-bit Windows PowerShell, using the lab's SDK DLLs.
.DESCRIPTION
    By default, loads the SDK for offline inspection. Supplying -ManagementServer
    opens one SDK connection and passes the ManagementGroup to the probe. Select
    the values you need inside the block, before the connection is disposed.
    Use a read-only SCOM lab account for exploration. Live calls use the Windows
    identity or the same SCOM_USERNAME and SCOM_PASSWORD pair as the MCP host.

    Run from Windows PowerShell (powershell.exe). Set SCOM_SDK_PATH to the SDK
    Binaries directory or pass -SdkPath. Keep scratch scripts and output in the
    temporary directory. Tool acceptance still runs through the MCP client.
.EXAMPLE
    .\tools\scom\Invoke-ScomSdkProbe.ps1 -Probe {
        [Microsoft.EnterpriseManagement.ManagementGroup].GetProperty('OperationalData').PropertyType.GetMethods() |
            Where-Object Name -eq 'GetMonitoringAlertsCount' | ForEach-Object { $_.ToString() }
    }

    Inspect the overloads available in the installed SDK without connecting.
.EXAMPLE
    .\tools\scom\Invoke-ScomSdkProbe.ps1 -ManagementServer $env:SCOM_Scom__ManagementServer -Probe {
        param($group)
        $group.OperationalData.GetMonitoringAlertResolutionStates() |
            Select-Object ResolutionState, Name, IsSystem
    }

    Read the live state catalogue. The optional OperationsManager cmdlet module
    offers Get-SCOMAlertResolutionState for comparing results with the SDK.
.LINK
    https://learn.microsoft.com/en-us/powershell/module/operationsmanager/get-scomalertresolutionstate
#>

#Requires -Version 5.1
#Requires -PSEdition Desktop

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [scriptblock] $Probe,
    [ValidateNotNullOrEmpty()] [string] $ManagementServer,
    [string] $SdkPath = $env:SCOM_SDK_PATH
)

$ErrorActionPreference = 'Stop'
if (-not [Environment]::Is64BitProcess) { throw 'Run this probe in 64-bit Windows PowerShell.' }
if ([string]::IsNullOrWhiteSpace($SdkPath)) { throw 'Set SCOM_SDK_PATH or pass -SdkPath for the SDK Binaries directory.' }
foreach ($file in 'Microsoft.EnterpriseManagement.Core.dll', 'Microsoft.EnterpriseManagement.OperationsManager.dll') {
    $dll = Get-Item -LiteralPath (Join-Path $SdkPath $file)
    [void][Reflection.Assembly]::LoadFrom($dll.FullName)
}

if (-not $PSBoundParameters.ContainsKey('ManagementServer')) {
    & $Probe
    return
}
if ([string]::IsNullOrWhiteSpace($ManagementServer)) { throw 'Supply a management server for a live probe.' }
$settings = [Microsoft.EnterpriseManagement.ManagementGroupConnectionSettings]::new($ManagementServer)
$securePassword = $null
$group = $null
try {
    if ($env:SCOM_USERNAME -or $env:SCOM_PASSWORD) {
        if (-not $env:SCOM_PASSWORD -or $env:SCOM_USERNAME -notmatch '^([^\\]+)\\([^\\]+)$') {
            throw 'Set SCOM_USERNAME (DOMAIN\user) and SCOM_PASSWORD together, or omit both for Windows authentication.'
        }
        $settings.Domain = $Matches[1]
        $settings.UserName = $Matches[2]
        $securePassword = ConvertTo-SecureString $env:SCOM_PASSWORD -AsPlainText -Force
        $settings.Password = $securePassword
    }
    $group = [Microsoft.EnterpriseManagement.ManagementGroup]::new($settings)
    & $Probe $group
}
finally {
    try { if ($null -ne $group) { $group.Dispose() } }
    finally { if ($null -ne $securePassword) { $securePassword.Dispose() } }
}
