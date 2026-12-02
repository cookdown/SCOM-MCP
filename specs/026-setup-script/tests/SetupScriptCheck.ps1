#Requires -Version 7
# Shared helper for story 026's checks. It runs the setup script as an operator would, unattended,
# with story-owned names, so it never touches the operator's own cookdown-scom-mcp entries.
# It follows story 025's helper; it is copied rather than dot-sourced, so the stories stay independent.

Set-StrictMode -Version Latest

if (-not ('Story026.Vault' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

namespace Story026
{
    // Test-only: says whether a generic entry exists and deletes one. The password is never read.
    public static class Vault
    {
        [DllImport("advapi32.dll", EntryPoint = "CredReadW", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool CredRead(string target, int type, int flags, out IntPtr credential);

        [DllImport("advapi32.dll", EntryPoint = "CredDeleteW", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool CredDelete(string target, int type, int flags);

        [DllImport("advapi32.dll")]
        private static extern void CredFree(IntPtr buffer);

        public static bool Exists(string target)
        {
            IntPtr pointer;
            if (CredRead(target, 1, 0, out pointer)) { CredFree(pointer); return true; }
            var error = Marshal.GetLastWin32Error();
            if (error == 1168) return false;
            throw new Win32Exception(error);
        }

        public static bool Delete(string target)
        {
            if (CredDelete(target, 1, 0)) return true;
            var error = Marshal.GetLastWin32Error();
            if (error == 1168) return false;
            throw new Win32Exception(error);
        }
    }
}
'@
}

$script:StoryRoot = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
$script:SetupScript = Join-Path $script:StoryRoot 'tools/setup/Install-CookdownScomMcp.ps1'
$script:Exe = Join-Path $script:StoryRoot 'src/CookdownCommunity.Scom.Mcp.Host/bin/Release/net48/cookdown-scom-mcp.exe'
$script:StoryName = 'cookdown-scom-mcp-story026'
$script:CredentialVariables = 'SCOM_USERNAME', 'SCOM_PASSWORD', 'SCOM_CREDENTIAL_TARGET'

function Get-Story026Server([string] $Profile) {
    $path = Join-Path $script:StoryRoot ".claude/scom-$Profile.json"
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Profile '$Profile' was not found in .claude." }
    $config = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable
    if ($config.mcpServers -isnot [System.Collections.IDictionary] -or $config.mcpServers.Count -ne 1) {
        throw "Profile '$Profile' must name exactly one server in mcpServers."
    }
    [pscustomobject]@{ Path = $path; Key = @($config.mcpServers.Keys)[0]; Server = @($config.mcpServers.Values)[0] }
}

# The SDK copies, from the checkout's ignored fixture record (tests/fixtures/README.md#setup-script).
function Get-Story026Fixture {
    $path = Join-Path $script:StoryRoot 'tests/fixtures/local/setup-script.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "BLOCKED: the fixture record tests/fixtures/local/setup-script.json is missing." }
    $fixture = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
    foreach ($folder in $fixture.sdkPath, $fixture.brokenSdkPath) {
        if (-not (Test-Path -LiteralPath $folder -PathType Container)) { throw "BLOCKED: the SDK fixture folder '$folder' is missing." }
    }
    $fixture
}

# A property's value, or $null when it is absent. Safe under StrictMode, where reading a missing
# property would end the statement and silently skip the assertion that contains it.
function Get-ResultField($Object, [string] $Name) {
    if ($null -eq $Object) { return $null }
    $property = $Object.PSObject.Properties[$Name]
    if ($null -eq $property) { return $null }
    # The comma stops PowerShell unrolling an array, so [true] stays an array and fails a [bool] check.
    return , $property.Value
}

# Same account, a different letter case: DOMAIN upper-cased, user part lower-cased.
function ConvertTo-StoredUserName([string] $UserName) {
    $domain, $user = $UserName -split '\\', 2
    "$($domain.ToUpperInvariant())\$($user.ToLowerInvariant())"
}

function Get-ClaudeUserEntry([string] $Name) {
    $path = Join-Path $HOME '.claude.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
    $config = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable
    if ($config -isnot [System.Collections.IDictionary] -or -not $config.Contains('mcpServers')) { return $null }
    if (-not $config.mcpServers.Contains($Name)) { return $null }
    $config.mcpServers[$Name]
}

# claude mcp get exits 0 only when Claude Code itself sees the entry.
function Test-ClaudeRegistration([string] $Name) {
    $null = & claude mcp get $Name 2>&1
    $LASTEXITCODE -eq 0
}

# An env block in Claude Code's settings would reach the server (story 025's review).
function Assert-NoSettingsCredential {
    $files = @(
        (Join-Path $HOME '.claude/settings.json'),
        (Join-Path $HOME '.claude/settings.local.json'),
        (Join-Path $env:ProgramData 'ClaudeCode/managed-settings.json'))
    foreach ($file in $files) {
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { continue }
        $settings = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable
        if ($settings -is [System.Collections.IDictionary] -and $settings.Contains('env') -and $settings.env -is [System.Collections.IDictionary]) {
            foreach ($name in 'SCOM_USERNAME', 'SCOM_PASSWORD') {
                if ($settings.env.Contains($name)) { throw "BLOCKED: $file sets $name in env, which would reach the server." }
            }
        }
    }
}

# Searches files for the password as UTF-8 and UTF-16LE bytes. Returns the files that hold it.
function Find-Password([string[]] $Files, [string] $Password) {
    $latin1 = [Text.Encoding]::Latin1
    $needles = @(
        $latin1.GetString([Text.Encoding]::UTF8.GetBytes($Password)),
        $latin1.GetString([Text.Encoding]::Unicode.GetBytes($Password)))
    foreach ($file in $Files) {
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { continue }
        $text = $latin1.GetString([IO.File]::ReadAllBytes($file))
        foreach ($needle in $needles) {
            if ($text.Contains($needle, [StringComparison]::Ordinal)) { $file; break }
        }
    }
}

# Runs the setup script in this process, as an operator's unattended run. Returns its exit code and output text.
function Invoke-SetupScript([hashtable] $Parameters) {
    $global:LASTEXITCODE = 0
    $output = & $script:SetupScript @Parameters *>&1 | ForEach-Object { "$_" }
    [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = @($output) }
}

# Checks the preconditions, clears the environment credentials and returns the run's context.
function Start-Story026Run([string] $Profile) {
    $assigned = Get-Story026Server $Profile
    $accountB = [string] $assigned.Server.env.SCOM_USERNAME
    $accountA = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    if ($accountB -notmatch '^[^\\]+\\[^\\]+$') { throw "BLOCKED: profile '$Profile' must name SCOM_USERNAME as DOMAIN\user." }
    if ($accountA -ieq $accountB) { throw 'BLOCKED: the Windows account running the check is the SCOM account under test.' }
    if (-not (Test-Path -LiteralPath $script:Exe -PathType Leaf)) { throw "BLOCKED: build the host in Release first ($script:Exe)." }
    if ([Story026.Vault]::Exists($script:StoryName)) { throw "A leftover '$script:StoryName' entry exists. Delete it (cmdkey /delete:$script:StoryName) before running." }
    if ($null -ne (Get-ClaudeUserEntry $script:StoryName) -or (Test-ClaudeRegistration $script:StoryName)) {
        throw "A leftover Claude Code entry '$script:StoryName' exists. Remove it (claude mcp remove --scope user $script:StoryName) before running."
    }
    Assert-NoSettingsCredential

    $saved = @{}
    foreach ($name in $script:CredentialVariables) { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
    # Neither the script, Claude Code nor the server may inherit environment credentials.
    foreach ($name in $script:CredentialVariables) { [Environment]::SetEnvironmentVariable($name, $null) }

    $stored = ConvertTo-StoredUserName $accountB
    $password = [string] $assigned.Server.env.SCOM_PASSWORD
    [pscustomobject]@{
        Profile        = $assigned
        AccountA       = $accountA
        AccountB       = $accountB
        StoredUserName = $stored
        Password       = $password
        Credential     = [pscredential]::new($stored, (ConvertTo-SecureString $password -AsPlainText -Force))
        Server         = [string] $assigned.Server.env.SCOM_Scom__ManagementServer
        Name           = $script:StoryName
        SavedEnv       = $saved
    }
}

# Restores the environment and removes anything the run left. Returns what had to be cleaned up.
function Complete-Story026Run($Run) {
    foreach ($name in $Run.SavedEnv.Keys) { [Environment]::SetEnvironmentVariable($name, $Run.SavedEnv[$name]) }
    $cleaned = @()
    if ([Story026.Vault]::Delete($Run.Name)) { $cleaned += "Credential Manager entry '$($Run.Name)'" }
    if ($null -ne (Get-ClaudeUserEntry $Run.Name)) {
        $null = & claude mcp remove --scope user $Run.Name 2>&1
        $cleaned += "Claude Code entry '$($Run.Name)'"
    }
    , $cleaned
}

# Runs Claude Code on the registered entry, copied key for key into a scratch MCP config.
function Invoke-RegisteredEntryCall($Run, $Entry, [string] $Prompt) {
    $temp = Join-Path ([IO.Path]::GetTempPath()) "story026-$([guid]::NewGuid().ToString('N'))"
    try {
        New-Item -ItemType Directory -Path (Join-Path $temp '.claude'), (Join-Path $temp 'tests') -Force | Out-Null
        @{ mcpServers = @{ $Run.Name = $Entry } } | ConvertTo-Json -Depth 20 |
            Set-Content -LiteralPath (Join-Path $temp '.claude/scom-story026-registered.json') -Encoding utf8
        Copy-Item -LiteralPath (Join-Path $script:StoryRoot 'tests/Invoke-McpTest.ps1') -Destination (Join-Path $temp 'tests')
        $json = & (Join-Path $temp 'tests/Invoke-McpTest.ps1') -Profile story026-registered -Tool scom_test_connection -Prompt $Prompt
        $harnessExitCode = $LASTEXITCODE
        $summary = ($json -join "`n") | ConvertFrom-Json -Depth 50
        if ($summary.rawOutput) {
            $raw = Join-Path $temp $summary.rawOutput
            $outDir = Join-Path $script:StoryRoot 'tests/.out'
            New-Item -ItemType Directory -Path $outDir -Force | Out-Null
            Get-ChildItem -LiteralPath (Split-Path $raw -Parent) -Filter ((Split-Path $raw -LeafBase) + '*') |
                Copy-Item -Destination $outDir
        }
        [pscustomobject]@{ Summary = $summary; HarnessExitCode = $harnessExitCode }
    } finally {
        Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
    }
}
