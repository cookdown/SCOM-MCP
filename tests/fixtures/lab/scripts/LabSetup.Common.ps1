# Shared helpers for the lab setup scripts in this folder. Dot-source it; it does nothing on its own.
# The scripts run inside tools/scom/Invoke-ScomPowerShell.ps1 (Windows PowerShell 5.1 with the
# OperationsManager module and the SDK loaded).

$ErrorActionPreference = 'Stop'

# The repository root: this file lives in tests/fixtures/lab/scripts.
$LabRepoRoot = Split-Path (Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent) -Parent

function Stop-Setup([string] $Reason) {
    "FAIL $Reason"
    exit 1
}

# Connects as the Windows user, or with SCOM_USERNAME and SCOM_PASSWORD when both are set, as the
# story fixture scripts do. Returns the SDK ManagementGroup.
function Connect-LabGroup([string] $ManagementServer) {
    if ($env:SCOM_USERNAME -and $env:SCOM_PASSWORD) {
        $secure = ConvertTo-SecureString $env:SCOM_PASSWORD -AsPlainText -Force
        $credential = New-Object System.Management.Automation.PSCredential($env:SCOM_USERNAME, $secure)
        New-SCOMManagementGroupConnection -ComputerName $ManagementServer -Credential $credential
    }
    else {
        New-SCOMManagementGroupConnection -ComputerName $ManagementServer
    }
    return Get-SCOMManagementGroup
}

# ManagementGroup.Monitoring hides a base-class property of the same name, so take the declared one.
function Get-LabMonitoring($Group) {
    return [Microsoft.EnterpriseManagement.ManagementGroup].GetProperty('Monitoring', [Reflection.BindingFlags]'Public, Instance, DeclaredOnly').GetValue($Group)
}

# Prints the plan-only notice. Every setup script reads SCOM and prints what it would change
# without -AllowLabWrite, and writes only with it.
function Write-PlanOnly {
    'PLAN only: nothing was changed. Run again with -AllowLabWrite to apply.'
}
