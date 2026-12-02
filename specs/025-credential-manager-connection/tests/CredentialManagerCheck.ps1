#Requires -Version 7
# Story 025 shared helper: runs one Claude Code check against a server that can only use a
# Windows Credential Manager entry. Dot-source it, then call Invoke-CredentialManagerCheck.
# The entry is written from a git-ignored profile, and removed again in finally.

Set-StrictMode -Version Latest

if (-not ('Story025.CredentialVault' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

namespace Story025
{
    public static class CredentialVault
    {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct CREDENTIAL
        {
            public int Flags;
            public int Type;
            public string TargetName;
            public string Comment;
            public long LastWritten;
            public int CredentialBlobSize;
            public IntPtr CredentialBlob;
            public int Persist;
            public int AttributeCount;
            public IntPtr Attributes;
            public string TargetAlias;
            public string UserName;
        }

        [DllImport("advapi32.dll", EntryPoint = "CredWriteW", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool CredWrite(ref CREDENTIAL credential, int flags);

        [DllImport("advapi32.dll", EntryPoint = "CredReadW", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool CredRead(string target, int type, int flags, out IntPtr credential);

        [DllImport("advapi32.dll", EntryPoint = "CredDeleteW", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool CredDelete(string target, int type, int flags);

        [DllImport("advapi32.dll")]
        private static extern void CredFree(IntPtr buffer);

        private const int Generic = 1;
        private const int PersistLocalMachine = 2;
        private const int NotFound = 1168;

        /// <summary>Test only: the password arrives as a string from the ignored profile.</summary>
        public static void Write(string target, string userName, string password)
        {
            var blob = Marshal.StringToCoTaskMemUni(password ?? "");
            try
            {
                var credential = new CREDENTIAL
                {
                    Type = Generic,
                    TargetName = target,
                    UserName = userName,
                    CredentialBlob = blob,
                    CredentialBlobSize = (password ?? "").Length * 2,
                    Persist = PersistLocalMachine,
                };
                if (!CredWrite(ref credential, 0)) throw new Win32Exception(Marshal.GetLastWin32Error());
            }
            finally
            {
                Marshal.ZeroFreeCoTaskMemUnicode(blob);
            }
        }

        /// <summary>The stored username, or null when absent. Never returns the password.</summary>
        public static string ReadUserName(string target, out int blobBytes)
        {
            blobBytes = 0;
            IntPtr pointer;
            if (!CredRead(target, Generic, 0, out pointer))
            {
                var error = Marshal.GetLastWin32Error();
                if (error == NotFound) return null;
                throw new Win32Exception(error);
            }
            try
            {
                var credential = (CREDENTIAL)Marshal.PtrToStructure(pointer, typeof(CREDENTIAL));
                blobBytes = credential.CredentialBlobSize;
                return credential.UserName;
            }
            finally
            {
                CredFree(pointer);
            }
        }

        public static bool Delete(string target)
        {
            if (CredDelete(target, Generic, 0)) return true;
            var error = Marshal.GetLastWin32Error();
            if (error == NotFound) return false;
            throw new Win32Exception(error);
        }
    }
}
'@
}

$script:StoryRoot = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
$script:StoryTargets = 'cookdown-scom-mcp-story025', 'cookdown-scom-mcp-story025-wrong'

function Get-Story025Server([string] $Profile) {
    $path = Join-Path $script:StoryRoot ".claude/scom-$Profile.json"
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Profile '$Profile' was not found in .claude." }
    $config = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable
    if ($config.mcpServers -isnot [System.Collections.IDictionary] -or $config.mcpServers.Count -ne 1) {
        throw "Profile '$Profile' must name exactly one server in mcpServers."
    }
    [pscustomobject]@{ Path = $path; Key = @($config.mcpServers.Keys)[0]; Server = @($config.mcpServers.Values)[0] }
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

function Invoke-CredentialManagerCheck {
    param(
        [Parameter(Mandatory)][string] $Profile,
        [Parameter(Mandatory)][string] $SecretProfile,
        [Parameter(Mandatory)][ValidateSet('cookdown-scom-mcp-story025', 'cookdown-scom-mcp-story025-wrong')][string] $Target,
        [Parameter(Mandatory)][string] $Prompt
    )

    $assigned = Get-Story025Server $Profile
    $secret = Get-Story025Server $SecretProfile
    $accountB = [string] $assigned.Server.env.SCOM_USERNAME
    $accountA = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    if ($accountB -notmatch '^[^\\]+\\[^\\]+$') { throw "BLOCKED: profile '$Profile' must name SCOM_USERNAME as DOMAIN\user." }
    if ($accountA -ieq $accountB) { throw "BLOCKED: the Windows account running the check is the SCOM account under test." }
    foreach ($name in $script:StoryTargets) {
        $bytes = 0
        if ($null -ne [Story025.CredentialVault]::ReadUserName($name, [ref] $bytes)) {
            throw "A leftover '$name' entry exists. Delete it (cmdkey /delete:$name) before running."
        }
    }

    $stored = ConvertTo-StoredUserName $accountB
    $temp = Join-Path ([IO.Path]::GetTempPath()) "story025-$([guid]::NewGuid().ToString('N'))"
    $saved = @{}
    foreach ($name in 'SCOM_USERNAME', 'SCOM_PASSWORD', 'SCOM_CREDENTIAL_TARGET') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
    try {
        [Story025.CredentialVault]::Write($Target, $stored, [string] $secret.Server.env.SCOM_PASSWORD)

        $env = [ordered]@{}
        foreach ($name in $assigned.Server.env.Keys) {
            if ($name -in 'SCOM_USERNAME', 'SCOM_PASSWORD') { continue }
            $env[$name] = [string] $assigned.Server.env[$name]
        }
        $env['SCOM_CREDENTIAL_TARGET'] = $Target
        # Explicitly empty, so an env block in Claude Code's own settings cannot supply them:
        # the server's env overrides what it inherits, and the server treats empty as unset.
        $env['SCOM_USERNAME'] = ''
        $env['SCOM_PASSWORD'] = ''
        $server = [ordered]@{
            type    = 'stdio'
            command = Join-Path $script:StoryRoot 'src/CookdownCommunity.Scom.Mcp.Host/bin/Release/net48/cookdown-scom-mcp.exe'
            args    = @()
            env     = $env
        }
        New-Item -ItemType Directory -Path (Join-Path $temp '.claude'), (Join-Path $temp 'tests') -Force | Out-Null
        @{ mcpServers = @{ $assigned.Key = $server } } | ConvertTo-Json -Depth 10 |
            Set-Content -LiteralPath (Join-Path $temp ".claude/scom-$Profile.json") -Encoding utf8
        Copy-Item -LiteralPath (Join-Path $script:StoryRoot 'tests/Invoke-McpTest.ps1') -Destination (Join-Path $temp 'tests')

        # Neither Claude Code nor the server it starts may inherit environment credentials.
        foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $null) }

        $json = & (Join-Path $temp 'tests/Invoke-McpTest.ps1') -Profile $Profile -Tool scom_test_connection -Prompt $Prompt
        $harnessExitCode = $LASTEXITCODE
        $summary = ($json -join "`n") | ConvertFrom-Json -Depth 50
        # The scratch copy wrote its raw stream under the scratch root; keep it with the others.
        if ($summary.rawOutput) {
            $raw = Join-Path $temp $summary.rawOutput
            $outDir = Join-Path $script:StoryRoot 'tests/.out'
            New-Item -ItemType Directory -Path $outDir -Force | Out-Null
            Get-ChildItem -LiteralPath (Split-Path $raw -Parent) -Filter ((Split-Path $raw -LeafBase) + '*') |
                Copy-Item -Destination $outDir
        }
        [pscustomobject]@{
            Summary         = $summary
            HarnessExitCode = $harnessExitCode
            AccountA        = $accountA
            AccountB        = $accountB
            StoredUserName  = $stored
            Target          = $Target
            SecretPath      = $secret.Path
        }
    } finally {
        foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
        [void] [Story025.CredentialVault]::Delete($Target)
        Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
    }
}
