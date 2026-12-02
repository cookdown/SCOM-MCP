#Requires -Version 5.1

[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [scriptblock]$Command
)

$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') {
    throw 'The SCOM Operations console and Windows PowerShell are required on this machine.'
}

# Sysnative reaches the 64-bit executable even from a 32-bit Windows process.
$systemDirectory = if ([Environment]::Is64BitProcess) { 'System32' } else { 'Sysnative' }
$windowsPowerShell = Join-Path $env:WINDIR "$systemDirectory\WindowsPowerShell\v1.0\powershell.exe"

$loadScom = {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'

    $consoleKey = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\System Center Operations Manager\12\Setup\Console'
    $consolePath = Get-ItemProperty -LiteralPath $consoleKey -Name InstallDirectory -ErrorAction SilentlyContinue |
        Select-Object -ExpandProperty InstallDirectory
    if (-not $consolePath) {
        $consolePath = Join-Path $env:ProgramFiles 'Microsoft System Center\Operations Manager\Console'
    }

    $installPath = Split-Path -Parent ($consolePath.TrimEnd('\', '/'))
    $manifest = Join-Path $installPath 'PowerShell\OperationsManager\OperationsManager.psd1'
    $sdkPath = Join-Path $consolePath 'SDK Binaries'
    foreach ($path in @(
        $manifest
        (Join-Path $sdkPath 'Microsoft.EnterpriseManagement.Core.dll')
        (Join-Path $sdkPath 'Microsoft.EnterpriseManagement.OperationsManager.dll')
    )) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "SCOM component missing at '$path'. Install or repair the SCOM Operations console."
        }
    }

    $env:SCOM_SDK_PATH = $sdkPath
    Import-Module -Name $manifest -Global
}

# Encode the complete child command so Windows PowerShell receives multiline code and quotes intact.
$childScript = @"
try {
    & {
$loadScom
    }
} catch {
    Write-Error -ErrorRecord `$_ -ErrorAction Continue
    exit 1
}
"@
$childArguments = @('-NoLogo', '-NoProfile', '-OutputFormat', 'Text')
if ($null -eq $Command) {
    $childArguments += '-NoExit'
} else {
    $childScript += @"

`$ErrorActionPreference = 'Stop'
`$global:LASTEXITCODE = 0
& {
$Command
}
exit `$LASTEXITCODE
"@
}

$encodedCommand = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($childScript))
& $windowsPowerShell @childArguments -EncodedCommand $encodedCommand
exit $LASTEXITCODE
