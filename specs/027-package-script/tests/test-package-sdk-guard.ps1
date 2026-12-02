#Requires -Version 7
# Story 027, named failure: the build output holds a file named Microsoft.EnterpriseManagement.Core.dll
# (a renamed .config, not an SDK binary). The package script must stop with an error naming it and
# leave no zip. No server exists to call, so this check makes no client call (plan, Complexity Tracking).
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[a-zA-Z0-9_-]+$')]
    [string] $Profile
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/PackageCheck.ps1"
$root = $script:StoryRoot

$assigned = Get-Story026Server $Profile
$release = Split-Path $script:Exe -Parent
if (-not (Test-Path -LiteralPath $script:Exe -PathType Leaf)) { throw "BLOCKED: build the host in Release first ($script:Exe)." }
$lines = @()
$scratch = New-ScratchFolder 'guard'
try {
    $output = Join-Path $scratch 'output'
    Copy-Item -LiteralPath $release -Destination $output -Recurse
    Copy-Item -LiteralPath (Join-Path $output 'cookdown-scom-mcp.exe.config') -Destination (Join-Path $output 'Microsoft.EnterpriseManagement.Core.dll')
    $out = Join-Path $scratch 'out'
    $package = Invoke-PackageScript @('-NoBuild', '-BuildOutput', $output, '-OutputPath', $out)
    $written = @(Get-ChildItem -LiteralPath $out -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '*.zip' -or $_.Name -like '*.partial' })
} finally {
    Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
}

$errorLine = @($package.Output | Where-Object { $_ -match 'New-CookdownScomMcpPackage:' }) | Select-Object -First 1
$lines += if ($package.ExitCode -ne 0) { "PASS the package script exits non-zero ($($package.ExitCode))" } else { 'FAIL the package script exits non-zero: it exited 0' }
$lines += if ($errorLine -match 'Microsoft\.EnterpriseManagement\.Core\.dll') { 'PASS the error names Microsoft.EnterpriseManagement.Core.dll' } else { "FAIL the error names Microsoft.EnterpriseManagement.Core.dll: '$errorLine'" }
$lines += if ($written.Count -eq 0) { 'PASS no zip or .partial file at the output path' } else { "FAIL no zip at the output path: found $(($written | ForEach-Object Name) -join ', ')" }

$summary = [ordered]@{
    profile         = $Profile
    tool            = 'New-CookdownScomMcpPackage.ps1'
    planted         = 'Microsoft.EnterpriseManagement.Core.dll (a renamed cookdown-scom-mcp.exe.config)'
    packageExitCode = $package.ExitCode
    errorLine       = if ($errorLine) { $errorLine.Trim() } else { $null }
    filesWritten    = @($written | ForEach-Object Name)
    clientCalls     = 0
}
$summary | ConvertTo-Json -Depth 5
$lines

if ($lines -match '^FAIL ') { exit 1 }

& "$root/tests/Save-McpTestResult.ps1" -Summary ([pscustomobject] $summary) -ProfilePath $assigned.Path `
    -ResultPath "$root/specs/027-package-script/tests/results/test-package-sdk-guard.json" `
    -Test test-package-sdk-guard -Assertions $lines -Notes @{
        windowsAccount = [Security.Principal.WindowsIdentity]::GetCurrent().Name
        shell          = "PowerShell $($PSVersionTable.PSVersion)"
    }
exit $LASTEXITCODE
