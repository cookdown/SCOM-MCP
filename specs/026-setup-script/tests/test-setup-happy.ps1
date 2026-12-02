#Requires -Version 7
# Story 026, happy path: the setup script runs unattended, then Claude Code calls scom_test_connection
# on the entry it registered and connects as the saved account. No file the script wrote holds the
# password, and -Remove undoes the setup.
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
$identityCheck = 'unverified'
$call = $null
$setup = $null
$removal = $null
$registeredKeys = @()
$cleaned = @()
try {
    $setup = Invoke-SetupScript @{
        ManagementServer = $run.Server
        Credential       = $run.Credential
        SdkPath          = $fixture.sdkPath
        ExePath          = $script:Exe
        Client           = 'Code'
        Name             = $run.Name
        CredentialTarget = $run.Name
    }
    $lines += if ($setup.ExitCode -eq 0) { 'PASS setup exits 0' } else { "FAIL setup exits 0: exit $($setup.ExitCode): $(($setup.Output | Select-Object -Last 3) -join ' | ')" }

    $entry = Get-ClaudeUserEntry $run.Name
    if ($null -eq $entry) {
        $lines += 'FAIL registered entry: no user-scope entry in .claude.json'
    } else {
        $problems = @()
        $envBlock = if ($entry.Contains('env')) { $entry.env } else { @{} }
        $registeredKeys = @($envBlock.Keys | Sort-Object)
        if ($entry.command -ne $script:Exe -and $entry.command -ne (Resolve-Path $script:Exe).ProviderPath) { $problems += "command is '$($entry.command)'" }
        if ($envBlock['SCOM_Scom__ManagementServer'] -ne $run.Server) { $problems += 'SCOM_Scom__ManagementServer is not the lab server' }
        if ($envBlock['SCOM_SDK_PATH'] -ne (Resolve-Path $fixture.sdkPath).ProviderPath.TrimEnd('\')) { $problems += 'SCOM_SDK_PATH is not the SDK copy' }
        if ($envBlock['SCOM_CREDENTIAL_TARGET'] -ne $run.Name) { $problems += 'SCOM_CREDENTIAL_TARGET is not the story target' }
        foreach ($name in 'SCOM_USERNAME', 'SCOM_PASSWORD') { if ($envBlock.Contains($name)) { $problems += "env holds $name" } }
        if (-not (Test-ClaudeRegistration $run.Name)) { $problems += 'claude mcp get does not find it' }
        $lines += if ($problems.Count -eq 0) { 'PASS registered entry carries the server, SDK and target, and no credential variables' } else { "FAIL registered entry: $($problems -join ', ')" }

        $call = Invoke-RegisteredEntryCall $run $entry 'Call the scom_test_connection tool once, then report its result.'
        $summary = $call.Summary
        if ($call.HarnessExitCode -ne 0) {
            $lines += "FAIL harness: $($summary.failure)"
        } else {
            $lines += if ($summary.toolCalls -eq 1) { 'PASS exactly 1 call' } else { "FAIL exactly 1 call: toolCalls is $($summary.toolCalls)" }
            $results = if ($null -eq $summary.results) { @() } else { @($summary.results) }
            $r = if ($results.Count -ge 1) { $results[0] } else { $null }
            if ($null -eq $r) {
                $lines += 'FAIL connected as the saved account: no structured result'
            } else {
                $problems = @()
                $isConnected = Get-ResultField $r 'isConnected'
                $group = Get-ResultField $r 'managementGroup'
                $identity = Get-ResultField $r 'identity'
                if (-not ($isConnected -is [bool] -and $isConnected)) { $problems += 'isConnected is not JSON true' }
                if (-not ($group -is [string] -and $group.Length -gt 0)) { $problems += 'managementGroup is not a non-empty string' }
                if (-not ($identity -is [string])) {
                    $problems += 'identity is missing or not a string'
                } else {
                    if ($identity -ine $run.AccountB) { $problems += "identity '$identity' is not $($run.AccountB)" }
                    if ($identity -ieq $run.AccountA) { $problems += 'identity is the Windows account running the check' }
                    # An ordinal match with the stored form cannot be told apart from an echo (story 001's trap).
                    $identityCheck = if ($identity -ceq $run.StoredUserName) { 'unverified' } else { 'verified' }
                }
                $lines += if ($problems.Count -eq 0) { 'PASS connected as the saved account' } else { "FAIL connected as the saved account: $($problems -join ', ')" }
            }
            $lines += if ($summary.mcpErrors -eq 0) { 'PASS no MCP errors' } else { "FAIL no MCP errors: mcpErrors is $($summary.mcpErrors)" }
        }
    }

    $historyFolder = Join-Path $env:APPDATA 'Microsoft/Windows/PowerShell/PSReadLine'
    $searched = @(Join-Path $HOME '.claude.json') +
        @(Get-ChildItem -LiteralPath (Split-Path $script:Exe -Parent) -File -Recurse | ForEach-Object FullName) +
        @(Get-ChildItem -LiteralPath $historyFolder -Filter '*_history.txt' -File -ErrorAction SilentlyContinue | ForEach-Object FullName)
    $found = @(Find-Password $searched $run.Password)
    $lines += if ($found.Count -eq 0) { "PASS password absent from $($searched.Count) files (.claude.json, the exe folder, PSReadLine history)" } else { "FAIL password found in: $($found -join ', ')" }
    $lines += if (($setup.Output -join "`n").Contains($run.Password)) { 'FAIL password appears in the script output' } else { 'PASS password absent from the script output' }

    $removal = Invoke-SetupScript @{ Remove = $true; Name = $run.Name; CredentialTarget = $run.Name; Client = 'Code' }
    $problems = @()
    if ($removal.ExitCode -ne 0) { $problems += "exit $($removal.ExitCode)" }
    if ([Story026.Vault]::Exists($run.Name)) { $problems += 'the Credential Manager entry remains' }
    if ($null -ne (Get-ClaudeUserEntry $run.Name) -or (Test-ClaudeRegistration $run.Name)) { $problems += 'the Claude Code entry remains' }
    $lines += if ($problems.Count -eq 0) { 'PASS -Remove leaves no entry or registration' } else { "FAIL -Remove: $($problems -join ', ')" }
} finally {
    $cleaned = Complete-Story026Run $run
}
if ($cleaned.Count -gt 0) { $lines += "FAIL cleanup was needed after the run: $($cleaned -join ', ')" }
$lines += "INFO identity check $identityCheck (stored '$($run.StoredUserName)')"

if ($null -ne $call) { $call.Summary | ConvertTo-Json -Depth 20 }
$lines

if ($lines -match '^FAIL ') { exit 1 }

$checkLine = @($setup.Output | Where-Object { $_ -match '^\s*Check:' }) | Select-Object -First 1
& "$root/tests/Save-McpTestResult.ps1" -Summary $call.Summary -ProfilePath $run.Profile.Path `
    -ResultPath "$root/specs/026-setup-script/tests/results/test-setup-happy.json" `
    -Test test-setup-happy -Assertions $lines -Notes @{
        windowsAccount  = $run.AccountA
        entryName       = $run.Name
        entryTarget     = $run.Name
        storedUserName  = $run.StoredUserName
        identityCheck   = $identityCheck
        registeredEnv   = $registeredKeys
        sdkVersion      = (Get-Item -LiteralPath (Join-Path $fixture.sdkPath 'Microsoft.EnterpriseManagement.Core.dll')).VersionInfo.FileVersion
        setupSelfCheck  = if ($checkLine) { $checkLine.Trim() } else { $null }
        setupShell      = "PowerShell $($PSVersionTable.PSVersion)"
    }
exit $LASTEXITCODE
