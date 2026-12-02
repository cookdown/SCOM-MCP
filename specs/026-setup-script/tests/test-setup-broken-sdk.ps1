#Requires -Version 7
# Story 026, named failure: the SDK folder lacks Microsoft.EnterpriseManagement.Runtime.dll. The script
# must stop with an error naming that file, before saving an entry or registering the server. There is
# no server to call, so this check makes no client call (plan, Complexity Tracking).
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[a-zA-Z0-9_-]+$')]
    [string] $Profile
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/SetupScriptCheck.ps1"
$root = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent

$fixture = Get-Story026Fixture
$run = Start-Story026Run $Profile
$lines = @()
$setup = $null
$entryPresent = $null
$registered = $null
$cleaned = @()
try {
    $setup = Invoke-SetupScript @{
        ManagementServer = $run.Server
        Credential       = $run.Credential
        SdkPath          = $fixture.brokenSdkPath
        ExePath          = $script:Exe
        Client           = 'Code'
        Name             = $run.Name
        CredentialTarget = $run.Name
    }
    $entryPresent = [Story026.Vault]::Exists($run.Name)
    $registered = ($null -ne (Get-ClaudeUserEntry $run.Name)) -or (Test-ClaudeRegistration $run.Name)
} finally {
    $cleaned = Complete-Story026Run $run
}

$errorLine = @($setup.Output | Where-Object { $_ -match 'Install-CookdownScomMcp:' }) | Select-Object -First 1
$lines += if ($setup.ExitCode -ne 0) { "PASS setup exits non-zero ($($setup.ExitCode))" } else { 'FAIL setup exits non-zero: it exited 0' }
$lines += if ($errorLine -match 'Microsoft\.EnterpriseManagement\.Runtime\.dll') { 'PASS the error names Microsoft.EnterpriseManagement.Runtime.dll' } else { "FAIL the error names Microsoft.EnterpriseManagement.Runtime.dll: '$errorLine'" }
$lines += if (-not $entryPresent) { 'PASS no Credential Manager entry under the target' } else { 'FAIL no Credential Manager entry under the target: one was saved' }
$lines += if (-not $registered) { 'PASS no Claude Code registration' } else { 'FAIL no Claude Code registration: the entry was registered' }
$lines += if (-not (($setup.Output -join "`n").Contains($run.Password))) { 'PASS password absent from the script output' } else { 'FAIL password appears in the script output' }
if ($cleaned.Count -gt 0) { $lines += "INFO cleaned up after the failure: $($cleaned -join ', ')" }

$summary = [ordered]@{
    profile        = $Profile
    tool           = 'Install-CookdownScomMcp.ps1'
    sdkPath        = $fixture.brokenSdkPath
    setupExitCode  = $setup.ExitCode
    errorLine      = if ($errorLine) { $errorLine.Trim() } else { $null }
    entryPresent   = $entryPresent
    registered     = $registered
    clientCalls    = 0
}
$summary | ConvertTo-Json -Depth 5
$lines

if ($lines -match '^FAIL ') { exit 1 }

& "$root/tests/Save-McpTestResult.ps1" -Summary ([pscustomobject] $summary) -ProfilePath $run.Profile.Path `
    -ResultPath "$root/specs/026-setup-script/tests/results/test-setup-broken-sdk.json" `
    -Test test-setup-broken-sdk -Assertions $lines -Notes @{
        windowsAccount = $run.AccountA
        entryName      = $run.Name
        entryTarget    = $run.Name
        setupShell     = "PowerShell $($PSVersionTable.PSVersion)"
    }
exit $LASTEXITCODE
