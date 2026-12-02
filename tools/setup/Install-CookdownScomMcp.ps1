#Requires -Version 5.1
<#
.SYNOPSIS
Sets up this Windows user to run Cookdown MCP for SCOM.

.DESCRIPTION
Configures integrated sign-in or a saved SCOM account, locates the SCOM SDK, registers
the detected Claude clients and checks the connection with scom_test_connection.

Run it as the Windows user who runs your MCP client. Saved-account sign-in uses that
user's Credential Manager vault. Setup needs no elevation.

It prompts for anything not given, starting with how the server signs in: Integrated (this
Windows account, the default), a SCOM account saved in Credential Manager, or Cancel. It runs unattended, with no prompts, when -ManagementServer,
-Credential or -UseWindowsIdentity, -SdkPath and -Client are all given, or when the session has
no desktop. An unattended run stops when an input check fails, before changing anything. The
connection check runs after the changes, because it uses them; if it fails, the changes stay and
the script says so.

-WhatIf lists the changes without making them.

.PARAMETER ManagementServer
The SCOM management server name or address.

.PARAMETER Credential
The SCOM account, in DOMAIN\user form. Interactive setup prompts for it when you choose Saved account.

.PARAMETER UseWindowsIdentity
Connect as this Windows account instead. Saves nothing, and deletes an existing entry under
-CredentialTarget.

.PARAMETER SdkPath
A folder holding the SCOM SDK assemblies, such as a copy of the management server's
'SDK Binaries' folder. An empty string means none: the SDK is in the GAC.

.PARAMETER ExePath
The server exe. Defaults to cookdown-scom-mcp.exe beside this script, then to the repository's
Release build.

.PARAMETER Client
Desktop, Code, or None. Defaults to every client found on this machine.

.PARAMETER Name
The MCP server entry name in each client. Default cookdown-scom-mcp.

.PARAMETER CredentialTarget
The Credential Manager target. Default cookdown-scom-mcp, the server's default.

.PARAMETER SkipCheck
Skip the connection check.

.PARAMETER DisableDataWarehouse
Register the host with --disable-data-warehouse to disable warehouse discovery and SQL history.

.PARAMETER EnableWrites
Register the host with --enable-writes to expose alert updates and action execution.

.PARAMETER Remove
Delete the Credential Manager entry under -CredentialTarget and the -Name entries in the
clients. Other servers are left alone. It asks first unless -Client is given.

.EXAMPLE
.\Install-CookdownScomMcp.ps1

.EXAMPLE
.\Install-CookdownScomMcp.ps1 -ManagementServer scom01.contoso.com -Credential (Get-Credential) -SdkPath 'C:\SCOM\SDK Binaries' -Client Code
#>
[CmdletBinding(SupportsShouldProcess = $true, DefaultParameterSetName = 'Setup')]
param(
    [Parameter(ParameterSetName = 'Setup')]
    [string] $ManagementServer,

    [Parameter(ParameterSetName = 'Setup')]
    [System.Management.Automation.PSCredential] $Credential,

    [Parameter(ParameterSetName = 'Setup')]
    [switch] $UseWindowsIdentity,

    [Parameter(ParameterSetName = 'Setup')]
    [AllowEmptyString()]
    [string] $SdkPath,

    [Parameter(ParameterSetName = 'Setup')]
    [string] $ExePath,

    [ValidateSet('Desktop', 'Code', 'None')]
    [string[]] $Client,

    [ValidatePattern('^[A-Za-z0-9_-]+$')]
    [string] $Name = 'cookdown-scom-mcp',

    [ValidatePattern('^\S(.*\S)?$')]
    [string] $CredentialTarget = 'cookdown-scom-mcp',

    [Parameter(ParameterSetName = 'Setup')]
    [switch] $SkipCheck,

    [Parameter(ParameterSetName = 'Setup')]
    [switch] $DisableDataWarehouse,

    [Parameter(ParameterSetName = 'Setup')]
    [switch] $EnableWrites,

    [Parameter(Mandatory = $true, ParameterSetName = 'Remove')]
    [switch] $Remove
)

Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$hostArguments = @()
if ($DisableDataWarehouse) { $hostArguments += '--disable-data-warehouse' }
if ($EnableWrites) { $hostArguments += '--enable-writes' }

# The server's default target (story 025, AuthorisedScomConnection.DefaultCredentialTarget).
$DefaultTarget = 'cookdown-scom-mcp'
$SdkAssemblies = @(
    'Microsoft.EnterpriseManagement.Core.dll',
    'Microsoft.EnterpriseManagement.OperationsManager.dll',
    'Microsoft.EnterpriseManagement.Runtime.dll')
$CheckTimeoutSeconds = 60

# ---------------------------------------------------------------------------------------------
# Output

function Write-Step([string] $Text) { Write-Host $Text }

function Stop-Setup([string] $Message) {
    Write-Host "Install-CookdownScomMcp: $Message" -ForegroundColor Red
    exit 1
}

function Test-Yes([string] $Question, [bool] $DefaultYes = $true) {
    $choices = [System.Management.Automation.Host.ChoiceDescription[]]@(
        (New-Object System.Management.Automation.Host.ChoiceDescription '&Yes'),
        (New-Object System.Management.Automation.Host.ChoiceDescription '&No'))
    $default = 1
    if ($DefaultYes) { $default = 0 }
    return $Host.UI.PromptForChoice('', $Question, $choices, $default) -eq 0
}

# ---------------------------------------------------------------------------------------------
# Credential Manager. The password goes from SecureString to unmanaged memory and is zeroed
# straight after CredWrite; it is never a managed string.

if (-not ('CookdownSetup.CredentialVault' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Security;

namespace CookdownSetup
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
            public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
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

        // The blob is the password's UTF-16LE characters with no terminating null, as cmdkey writes it.
        public static void Write(string target, string userName, SecureString password)
        {
            IntPtr blob = IntPtr.Zero;
            try
            {
                blob = Marshal.SecureStringToGlobalAllocUnicode(password);
                CREDENTIAL credential = new CREDENTIAL();
                credential.Type = Generic;
                credential.TargetName = target;
                credential.UserName = userName;
                credential.CredentialBlob = blob;
                credential.CredentialBlobSize = password.Length * 2;
                credential.Persist = PersistLocalMachine;
                if (!CredWrite(ref credential, 0))
                {
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                }
            }
            finally
            {
                if (blob != IntPtr.Zero)
                {
                    Marshal.ZeroFreeGlobalAllocUnicode(blob);
                }
            }
        }

        // The stored user name, or null when there is no entry. The password is not read.
        public static string ReadUserName(string target)
        {
            IntPtr pointer;
            if (!CredRead(target, Generic, 0, out pointer))
            {
                int error = Marshal.GetLastWin32Error();
                if (error == NotFound)
                {
                    return null;
                }
                throw new Win32Exception(error);
            }
            try
            {
                CREDENTIAL credential = (CREDENTIAL)Marshal.PtrToStructure(pointer, typeof(CREDENTIAL));
                return credential.UserName ?? "";
            }
            finally
            {
                CredFree(pointer);
            }
        }

        public static bool Delete(string target)
        {
            if (CredDelete(target, Generic, 0))
            {
                return true;
            }
            int error = Marshal.GetLastWin32Error();
            if (error == NotFound)
            {
                return false;
            }
            throw new Win32Exception(error);
        }
    }
}
'@
}

# ---------------------------------------------------------------------------------------------
# Native commands. Started directly, so their stderr never becomes a PowerShell error, and quoted
# by the Windows rules, because Windows PowerShell 5.1 mangles embedded quotes.

function ConvertTo-CommandLine([string[]] $Arguments) {
    $quoted = foreach ($argument in $Arguments) {
        if ($argument.Length -gt 0 -and $argument -notmatch '[\s"]') {
            $argument
        } else {
            '"' + (($argument -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"'
        }
    }
    return ($quoted -join ' ')
}

function Invoke-Native([string] $FilePath, [string[]] $Arguments) {
    $start = New-Object System.Diagnostics.ProcessStartInfo
    $start.FileName = $FilePath
    $start.Arguments = ConvertTo-CommandLine $Arguments
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.CreateNoWindow = $true
    $process = [System.Diagnostics.Process]::Start($start)
    try {
        $out = $process.StandardOutput.ReadToEndAsync()
        $err = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(120000)) {
            try { $process.Kill() } catch { }
            return [pscustomobject]@{ ExitCode = -1; Output = ''; Error = "$([IO.Path]::GetFileName($FilePath)) did not finish within 120 seconds." }
        }
        $process.WaitForExit()
        return [pscustomobject]@{ ExitCode = $process.ExitCode; Output = $out.Result; Error = $err.Result }
    } finally {
        $process.Dispose()
    }
}

# ---------------------------------------------------------------------------------------------
# SDK folder

# AssemblyName.ProcessorArchitecture is always None on .NET 5+, so read the PE and CLI headers.
function Get-AssemblyArchitecture([string] $Path) {
    $stream = [System.IO.File]::OpenRead($Path)
    try {
        $reader = New-Object System.IO.BinaryReader($stream)
        $stream.Position = 0x3C
        $pe = [long] $reader.ReadInt32()
        $stream.Position = $pe
        if ($reader.ReadUInt32() -ne 0x4550) { return 'NotPE' }
        $machine = [int] $reader.ReadUInt16()
        $sectionCount = [int] $reader.ReadUInt16()
        $stream.Position = $pe + 20
        $optionalSize = [long] $reader.ReadUInt16()
        $optional = $pe + 24
        $stream.Position = $optional
        $magic = [int] $reader.ReadUInt16()
        $directories = $optional + 96
        if ($magic -eq 0x20B) { $directories = $optional + 112 }
        $stream.Position = $directories + 14 * 8
        $cliRva = [long] $reader.ReadUInt32()
        if ($cliRva -eq 0) { return 'Native' }
        $cliOffset = -1L
        for ($i = 0; $i -lt $sectionCount; $i++) {
            $stream.Position = $optional + $optionalSize + $i * 40 + 8
            $virtualSize = [long] $reader.ReadUInt32()
            $virtualAddress = [long] $reader.ReadUInt32()
            $rawSize = [long] $reader.ReadUInt32()
            $rawPointer = [long] $reader.ReadUInt32()
            if ($cliRva -ge $virtualAddress -and $cliRva -lt $virtualAddress + [Math]::Max($virtualSize, $rawSize)) {
                $cliOffset = $cliRva - $virtualAddress + $rawPointer
                break
            }
        }
        if ($cliOffset -lt 0) { return 'Unknown' }
        $stream.Position = $cliOffset + 16
        $flags = [long] $reader.ReadUInt32()
        if ($machine -eq 0x8664) { return 'Amd64' }
        if ($machine -eq 0x14C) {
            # x86-only when the image isn't pure IL (ILONLY clear: mixed mode) or demands 32-bit.
            if (-not ($flags -band 0x1) -or ($flags -band 0x2)) { return 'X86' }
            return 'MSIL'
        }
        return ('0x{0:X4}' -f $machine)
    } finally {
        $stream.Dispose()
    }
}

# The host's search order (ScomSdkResolver): SCOM_SDK_PATH, the exe folder, then the server and
# console 'SDK Binaries' folders under Program Files.
function Get-SdkCandidates([string] $ExeFolder) {
    $roots = New-Object System.Collections.Generic.List[string]
    $roots.Add([Environment]::GetEnvironmentVariable('SCOM_SDK_PATH'))
    $roots.Add($ExeFolder)
    foreach ($programFiles in @($env:ProgramFiles, [Environment]::GetEnvironmentVariable('ProgramFiles(x86)'))) {
        if (-not $programFiles) { continue }
        $installs = @()
        $current = Join-Path $programFiles 'Microsoft System Center\Operations Manager'
        if (Test-Path -LiteralPath $current -PathType Container) { $installs += $current }
        $installs += @(Get-ChildItem -LiteralPath $programFiles -Directory -Filter '*System Center 20*' -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending | ForEach-Object { Join-Path $_.FullName 'Operations Manager' })
        foreach ($install in $installs) {
            $roots.Add((Join-Path $install 'Server\SDK Binaries'))
            $roots.Add((Join-Path $install 'Console\SDK Binaries'))
        }
    }
    $seen = @{}
    foreach ($root in $roots) {
        if (-not $root) { continue }
        $full = $root.TrimEnd('\')
        if ($seen.ContainsKey($full.ToLowerInvariant())) { continue }
        $seen[$full.ToLowerInvariant()] = $true
        if (Test-Path -LiteralPath (Join-Path $full $SdkAssemblies[0]) -PathType Leaf) { $full }
    }
}

function Test-SdkInGac {
    return (Test-Path -LiteralPath (Join-Path $env:WINDIR 'Microsoft.NET\assembly\GAC_MSIL\Microsoft.EnterpriseManagement.Core') -PathType Container)
}

# Returns a problem description, or the Core file version when the folder is usable.
function Test-SdkFolder([string] $Folder) {
    if (-not (Test-Path -LiteralPath $Folder -PathType Container)) {
        return @{ Problem = "The SDK folder '$Folder' does not exist." }
    }
    foreach ($assembly in $SdkAssemblies) {
        $file = Join-Path $Folder $assembly
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
            return @{ Problem = "The SDK folder '$Folder' has no $assembly." }
        }
        $architecture = Get-AssemblyArchitecture $file
        if ($architecture -ne 'MSIL' -and $architecture -ne 'Amd64') {
            return @{ Problem = "$assembly in '$Folder' is built for $architecture; the server needs the 64-bit or AnyCPU SDK, such as the management server's 'SDK Binaries'." }
        }
    }
    $blocked = @($SdkAssemblies | Where-Object {
            Get-Item -LiteralPath (Join-Path $Folder $_) -Stream Zone.Identifier -ErrorAction SilentlyContinue })
    if ($blocked.Count -gt 0) {
        return @{ Problem = "$($blocked[0]) in '$Folder' is blocked (it came from another computer)."; Blocked = $blocked }
    }
    $version = (Get-Item -LiteralPath (Join-Path $Folder $SdkAssemblies[0])).VersionInfo.FileVersion
    return @{ Version = $version }
}

function Select-SdkFolder([string] $Start) {
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = "Select the SCOM 'SDK Binaries' folder (copied from your management server or installed with the console)"
    $dialog.ShowNewFolderButton = $false
    if ($Start -and (Test-Path -LiteralPath $Start)) { $dialog.SelectedPath = $Start } else { $dialog.SelectedPath = $env:ProgramFiles }
    # A hidden topmost owner brings the dialog in front of the console.
    $owner = New-Object System.Windows.Forms.Form
    $owner.TopMost = $true
    $owner.ShowInTaskbar = $false
    $owner.StartPosition = 'CenterScreen'
    $owner.Size = New-Object System.Drawing.Size(1, 1)
    $owner.Opacity = 0
    try {
        $owner.Show()
        $owner.Activate()
        if ($dialog.ShowDialog($owner) -eq [System.Windows.Forms.DialogResult]::OK) { return $dialog.SelectedPath }
        return $null
    } finally {
        $owner.Dispose()
        $dialog.Dispose()
    }
}

# ---------------------------------------------------------------------------------------------
# Clients

function Get-DesktopConfigPaths {
    # Current packaged releases keep their data in %LOCALAPPDATA%\Claude-Data\<package>, and leave a
    # .user-data-left marker in the old folder. When that folder exists, the older locations are no
    # longer read, so only it is used.
    $folders = @()
    if ($env:LOCALAPPDATA) {
        $folders += @(Get-ChildItem -LiteralPath (Join-Path $env:LOCALAPPDATA 'Claude-Data') -Directory -Filter 'claude_*' -ErrorAction SilentlyContinue |
            ForEach-Object { $_.FullName })
    }
    if ($folders.Count -eq 0) {
        if ($env:APPDATA) { $folders += (Join-Path $env:APPDATA 'Claude') }
        if ($env:LOCALAPPDATA) {
            $folders += @(Get-ChildItem -LiteralPath (Join-Path $env:LOCALAPPDATA 'Packages') -Directory -Filter 'Claude_*' -ErrorAction SilentlyContinue |
                ForEach-Object { Join-Path $_.FullName 'LocalCache\Roaming\Claude' } |
                Where-Object { -not (Get-ChildItem -LiteralPath $_ -Force -Filter '.user-data-left*' -ErrorAction SilentlyContinue) })
        }
    }
    foreach ($folder in $folders) {
        if (Test-Path -LiteralPath $folder -PathType Container) { Join-Path $folder 'claude_desktop_config.json' }
    }
}

function Get-ClaudeCode {
    $command = Get-Command claude -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }
    return $null
}

function Get-ClaudeCodeUserEntry([string] $Name) {
    # The current user-scope entry, so a failed re-registration can put it back. State is None (no
    # entry), Restorable, NotRestorable (with a Reason) or Unknown (.claude.json could not be read).
    $path = Join-Path $HOME '.claude.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return [pscustomobject]@{ State = 'None' } }
    try { $config = [System.IO.File]::ReadAllText($path) | ConvertFrom-Json } catch { return [pscustomobject]@{ State = 'Unknown' } }
    if (-not ($config.PSObject.Properties['mcpServers'] -and $config.mcpServers.PSObject.Properties[$Name])) { return [pscustomobject]@{ State = 'None' } }
    $entry = $config.mcpServers.$Name
    if (-not $entry.PSObject.Properties['command'] -or -not $entry.command) {
        return [pscustomobject]@{ State = 'NotRestorable'; Reason = 'it is not a local command entry' }
    }
    $arguments = @()
    if ($entry.PSObject.Properties['args'] -and $entry.args) { $arguments = @($entry.args | ForEach-Object { [string] $_ }) }
    $environment = [ordered]@{}
    if ($entry.PSObject.Properties['env'] -and $entry.env) {
        foreach ($property in $entry.env.PSObject.Properties) { $environment[$property.Name] = [string] $property.Value }
    }
    # Restoring would put the old password on claude's command line and back into .claude.json.
    if ($environment.Contains('SCOM_USERNAME') -or $environment.Contains('SCOM_PASSWORD')) {
        return [pscustomobject]@{ State = 'NotRestorable'; Reason = 'it held SCOM_USERNAME or SCOM_PASSWORD' }
    }
    return [pscustomobject]@{ State = 'Restorable'; Command = [string] $entry.command; Arguments = $arguments; Environment = $environment }
}

function New-ClaudeAddArguments([string] $Name, [string] $Command, [string[]] $CommandArguments, $Environment) {
    $arguments = @('mcp', 'add', '--scope', 'user', '--transport', 'stdio', $Name)
    foreach ($key in $Environment.Keys) { $arguments += @('-e', "$key=$($Environment[$key])") }
    $arguments += @('--', $Command)
    if ($CommandArguments) { $arguments += $CommandArguments }
    return $arguments
}

function Read-DesktopConfig([string] $Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return New-Object psobject }
    $text = [System.IO.File]::ReadAllText($Path)
    if (-not $text.Trim()) { return New-Object psobject }
    # PowerShell 7 turns date-like strings into DateTime, which would be written back in another form.
    $parse = @{}
    if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { $parse.DateKind = 'String' }
    try {
        $config = $text | ConvertFrom-Json @parse
    } catch {
        Stop-Setup "Claude Desktop's configuration '$Path' is not valid JSON. Fix or move it, then run this again."
    }
    if ($config -isnot [psobject] -or $config -is [array]) {
        Stop-Setup "Claude Desktop's configuration '$Path' is not a JSON object."
    }
    return $config
}

function Write-DesktopConfig([string] $Path, $Config) {
    # Windows PowerShell's -Encoding UTF8 writes a BOM, which Claude Desktop may not accept.
    $json = $Config | ConvertTo-Json -Depth 100
    [System.IO.File]::WriteAllText($Path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Backup-File([string] $Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $backup = '{0}.{1}.bak' -f $Path, $stamp
    $n = 1
    while (Test-Path -LiteralPath $backup) { $backup = '{0}.{1}-{2}.bak' -f $Path, $stamp, $n; $n++ }
    Copy-Item -LiteralPath $Path -Destination $backup
    return $backup
}

function Get-ServerEnvironment([string] $Server, [string] $Sdk, [string] $Target) {
    $environment = [ordered]@{ SCOM_Scom__ManagementServer = $Server }
    if ($Sdk) { $environment['SCOM_SDK_PATH'] = $Sdk }
    # A named target with no entry is an error in the server, so a Windows-identity entry names none.
    if (-not $UseWindowsIdentity -and $Target -ne $DefaultTarget) { $environment['SCOM_CREDENTIAL_TARGET'] = $Target }
    return $environment
}

# ---------------------------------------------------------------------------------------------
# Connection check: MCP over stdio, the way a client starts the server.

function Invoke-ConnectionCheck([string] $Exe, $Environment) {
    $start = New-Object System.Diagnostics.ProcessStartInfo
    $start.FileName = $Exe
    $start.Arguments = $hostArguments -join ' '
    $start.UseShellExecute = $false
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.CreateNoWindow = $true
    $start.StandardOutputEncoding = New-Object System.Text.UTF8Encoding($false)
    $start.StandardErrorEncoding = New-Object System.Text.UTF8Encoding($false)
    # Only the saved entry may supply the credential, as in the registered client.
    foreach ($inherited in 'SCOM_USERNAME', 'SCOM_PASSWORD', 'SCOM_CREDENTIAL_TARGET', 'SCOM_SDK_PATH') {
        $start.EnvironmentVariables.Remove($inherited)
    }
    foreach ($key in $Environment.Keys) { $start.EnvironmentVariables[$key] = [string] $Environment[$key] }

    $result = @{ Connected = $false; Error = $null; Group = $null; Identity = $null; Server = $null; Source = $null; SdkLine = $null }
    $process = [System.Diagnostics.Process]::Start($start)
    $stderr = $process.StandardError.ReadToEndAsync()
    $deadline = [DateTime]::UtcNow.AddSeconds($CheckTimeoutSeconds)
    $pending = $null
    try {
        $messages = @(
            '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"Install-CookdownScomMcp","version":"1.0.0"}}}',
            '{"jsonrpc":"2.0","method":"notifications/initialized"}',
            '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"scom_test_connection","arguments":{}}}')
        $process.StandardInput.WriteLine($messages[0])
        $process.StandardInput.Flush()
        $sentCall = $false
        $response = $null
        while ($null -eq $response) {
            $remaining = ($deadline - [DateTime]::UtcNow).TotalMilliseconds
            if ($remaining -le 0) { $result.Error = "The server did not answer within $CheckTimeoutSeconds seconds."; break }
            if ($null -eq $pending) { $pending = $process.StandardOutput.ReadLineAsync() }
            if (-not $pending.Wait([int] $remaining)) { continue }
            $line = $pending.Result
            $pending = $null
            if ($null -eq $line) { $result.Error = 'The server exited before answering.'; break }
            try { $message = $line | ConvertFrom-Json } catch { continue }
            # Only responses: a notification or a server-to-client request carries a method.
            if (-not $message.PSObject.Properties['id'] -or $message.PSObject.Properties['method']) { continue }
            if ($message.id -eq 1 -and -not $sentCall) {
                if ($message.PSObject.Properties['error']) { $result.Error = "The server refused to initialize: $($message.error.message)"; break }
                $process.StandardInput.WriteLine($messages[1])
                $process.StandardInput.WriteLine($messages[2])
                $process.StandardInput.Flush()
                $sentCall = $true
            } elseif ($message.id -eq 2) {
                $response = $message
            }
        }
        if ($null -ne $response) {
            if ($response.PSObject.Properties['error']) {
                $result.Error = "The tool call failed: $($response.error.message)"
            } elseif (-not $response.PSObject.Properties['result']) {
                $result.Error = 'The server returned no result.'
            } else {
                $content = $null
                if ($response.result.PSObject.Properties['structuredContent']) {
                    $content = $response.result.structuredContent
                } elseif ($response.result.PSObject.Properties['content'] -and @($response.result.content).Count -gt 0) {
                    try { $content = @($response.result.content)[0].text | ConvertFrom-Json } catch { $content = $null }
                }
                if ($null -eq $content) {
                    $result.Error = 'The tool returned no connection result.'
                } else {
                    foreach ($field in 'managementServer', 'managementGroup', 'identity', 'error') {
                        if (-not $content.PSObject.Properties[$field]) { $content | Add-Member -NotePropertyName $field -NotePropertyValue $null }
                    }
                    $result.Server = $content.managementServer
                    $result.Group = $content.managementGroup
                    $result.Identity = $content.identity
                    $result.Connected = ($content.PSObject.Properties['isConnected'] -and $content.isConnected -is [bool] -and $content.isConnected)
                    if (-not $result.Connected) {
                        $result.Error = $content.error
                        if (-not $result.Error) { $result.Error = 'The server reported no connection.' }
                    }
                }
            }
        }
    } finally {
        try { $process.StandardInput.Close() } catch { }
        if (-not $process.WaitForExit(2000)) {
            try { $process.Kill() } catch { }
            [void] $process.WaitForExit(5000)
        }
        [void] $stderr.Wait(5000)
        if ($stderr.IsCompleted -and -not $stderr.IsFaulted) {
            foreach ($line in ($stderr.Result -split "`r?`n")) {
                if ($line -match 'SCOM credential from (.+)$') { $result.Source = $Matches[1].Trim() }
                if ($line -match 'loaded the SCOM SDK .+$') { $result.SdkLine = $line.Trim() }
            }
        }
        $process.Dispose()
    }
    return $result
}

function Test-AuthenticationError([string] $Message) {
    return ($Message -match '(?i)sufficient permission|logon failure|user name or password|authenticat|access is denied')
}

function Test-SdkError([string] $Message) {
    return ($Message -match '(?i)SDK assemblies|Microsoft\.EnterpriseManagement')
}

# ---------------------------------------------------------------------------------------------
# Main

$interactiveHost = [Environment]::UserInteractive
$account = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name

try {
    # ------------------------------------------------------------------ Remove
    if ($Remove) {
        $clients = $Client
        if (-not $clients) { $clients = @('Desktop', 'Code') }
        Write-Step "Removing '$Name' and the Credential Manager entry '$CredentialTarget' for $account."
        if (-not $PSBoundParameters.ContainsKey('Client') -and $interactiveHost -and -not $WhatIfPreference) {
            if (-not (Test-Yes 'Remove them?' $false)) { Write-Step 'Nothing was changed.'; exit 1 }
        }
        # Read every Desktop configuration first, so an unreadable one stops the run before any change.
        $desktopRemovals = @{}
        if ($clients -contains 'Desktop') {
            foreach ($path in @(Get-DesktopConfigPaths)) {
                if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
                $config = Read-DesktopConfig $path
                if ($config.PSObject.Properties['mcpServers'] -and $config.mcpServers.PSObject.Properties[$Name]) { $desktopRemovals[$path] = $config }
            }
        }
        $claude = $null
        if ($clients -contains 'Code') {
            $claude = Get-ClaudeCode
            if (-not $claude) {
                if ($PSBoundParameters.ContainsKey('Client')) { Stop-Setup "Claude Code (claude) is not on PATH, so its '$Name' entry can't be removed." }
                Write-Step '  Claude Code is not on PATH; skipping it.'
            }
        }
        if ($PSCmdlet.ShouldProcess("Credential Manager entry '$CredentialTarget'", 'Delete')) {
            if ([CookdownSetup.CredentialVault]::Delete($CredentialTarget)) { Write-Step "  Deleted the Credential Manager entry '$CredentialTarget'." }
            else { Write-Step "  No Credential Manager entry '$CredentialTarget'." }
        }
        if ($claude -and $PSCmdlet.ShouldProcess("Claude Code user entry '$Name'", 'Remove')) {
            $run = Invoke-Native $claude @('mcp', 'remove', '--scope', 'user', $Name)
            if ($run.ExitCode -eq 0) { Write-Step "  Removed '$Name' from Claude Code." }
            else { Write-Step "  Claude Code did not remove '$Name': $(($run.Error + ' ' + $run.Output).Trim())" }
        }
        if ($clients -contains 'Desktop') {
            foreach ($path in @($desktopRemovals.Keys)) {
                $config = $desktopRemovals[$path]
                if ($PSCmdlet.ShouldProcess($path, "Remove '$Name'")) {
                    $backup = Backup-File $path
                    $config.mcpServers.PSObject.Properties.Remove($Name)
                    Write-DesktopConfig $path $config
                    Write-Step "  Removed '$Name' from $path (backup $backup)."
                }
            }
        }
        exit 0
    }

    # ------------------------------------------------------------------ Collect and validate
    if ($Credential -and $UseWindowsIdentity) { Stop-Setup 'Give -Credential or -UseWindowsIdentity, not both.' }
    if ($Client -and $Client -contains 'None' -and $Client.Count -gt 1) { Stop-Setup "-Client None can't be combined with other clients." }

    $unattended = (-not $interactiveHost) -or (
        $PSBoundParameters.ContainsKey('ManagementServer') -and ($Credential -or $UseWindowsIdentity) -and
        $PSBoundParameters.ContainsKey('SdkPath') -and $PSBoundParameters.ContainsKey('Client'))

    # The folder browser needs an STA thread. Relaunch before any prompt, so nothing is asked twice.
    $needDialog = (-not $unattended) -and (-not $PSBoundParameters.ContainsKey('SdkPath'))
    if ($needDialog -and [Threading.Thread]::CurrentThread.ApartmentState -ne 'STA' -and -not $Credential -and
        -not $env:COOKDOWN_SETUP_RELAUNCHED -and $PSCommandPath) {
        # PowerShell also treats the curly single quotes as quotes, so double those too.
        $literal = { param([string] $Text) "'" + ($Text -replace "['\u2018\u2019\u201A\u201B]", '$0$0') + "'" }
        $parts = @("& $(& $literal $PSCommandPath)")
        foreach ($key in $PSBoundParameters.Keys) {
            $value = $PSBoundParameters[$key]
            if ($value -is [System.Management.Automation.SwitchParameter]) { $parts += "-${key}:`$$([bool] $value)" }
            elseif ($value -is [array]) { $parts += "-$key " + (($value | ForEach-Object { & $literal $_ }) -join ',') }
            else { $parts += "-$key $(& $literal $value)" }
        }
        $command = ($parts -join ' ') + '; exit $LASTEXITCODE'
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
        $hostExe = (Get-Process -Id $PID).Path
        $env:COOKDOWN_SETUP_RELAUNCHED = '1'
        try { & $hostExe -NoProfile -STA -EncodedCommand $encoded } finally { Remove-Item Env:COOKDOWN_SETUP_RELAUNCHED -ErrorAction SilentlyContinue -WhatIf:$false }
        exit $LASTEXITCODE
    }

    Write-Step "Cookdown MCP for SCOM setup"
    Write-Step "  Windows account: $account. Run this as the account that runs your MCP client."
    if (-not $unattended) {
        if (-not $Credential -and -not $UseWindowsIdentity) {
            # ${} because PowerShell 7 reads "$account:" and "$account?" as other variable names.
            $modes = [System.Management.Automation.Host.ChoiceDescription[]]@(
                (New-Object System.Management.Automation.Host.ChoiceDescription '&Integrated', "Connect to SCOM as ${account}. No password is saved."),
                (New-Object System.Management.Automation.Host.ChoiceDescription '&Saved account', "Save a SCOM account in ${account}'s Credential Manager, and connect as that account."),
                (New-Object System.Management.Automation.Host.ChoiceDescription '&Cancel', 'Change nothing.'))
            $mode = $Host.UI.PromptForChoice('Sign-in', "The server connects to SCOM as ${account} (integrated authentication), or as a SCOM account saved in Credential Manager.", $modes, 0)
            if ($mode -eq 0) { $UseWindowsIdentity = $true }
            elseif ($mode -ne 1) { Write-Step 'Nothing was changed.'; exit 1 }
        } elseif (-not $WhatIfPreference) {
            $question = "Set up for ${account}?"
            if ($UseWindowsIdentity) { $question = "Set up to connect to SCOM as ${account}?" }
            if (-not (Test-Yes $question)) { Write-Step 'Nothing was changed.'; exit 1 }
        }
    }

    # Server exe
    if (-not $ExePath) {
        foreach ($candidate in @(
                (Join-Path $PSScriptRoot 'cookdown-scom-mcp.exe'),
                (Join-Path $PSScriptRoot '..\..\src\CookdownCommunity.Scom.Mcp.Host\bin\Release\net48\cookdown-scom-mcp.exe'))) {
            if (Test-Path -LiteralPath $candidate -PathType Leaf) { $ExePath = $candidate; break }
        }
        if (-not $ExePath) { Stop-Setup "cookdown-scom-mcp.exe was not found beside this script or in the repository's Release build. Give -ExePath." }
    }
    if (-not (Test-Path -LiteralPath $ExePath -PathType Leaf)) { Stop-Setup "The server exe '$ExePath' does not exist." }
    $ExePath = (Resolve-Path -LiteralPath $ExePath).ProviderPath
    $exeFolder = Split-Path $ExePath -Parent

    # Management server
    if (-not $ManagementServer) {
        if ($unattended) { Stop-Setup 'Give -ManagementServer.' }
        $ManagementServer = Read-Host 'SCOM management server'
    }
    $ManagementServer = $ManagementServer.Trim()
    if ([Uri]::CheckHostName($ManagementServer) -eq 'Unknown') { Stop-Setup "'$ManagementServer' is not a server name or address." }

    # Credential
    $existingUser = [CookdownSetup.CredentialVault]::ReadUserName($CredentialTarget)
    if (-not $UseWindowsIdentity -and -not $Credential) {
        if ($unattended) { Stop-Setup 'Give -Credential or -UseWindowsIdentity.' }
        $prompt = @{ Message = 'SCOM account, as DOMAIN\user' }
        if ($existingUser) { $prompt.UserName = $existingUser }
        $Credential = Get-Credential @prompt
        if (-not $Credential) { Write-Step 'Cancelled. Nothing was changed.'; exit 1 }
    }
    if ($UseWindowsIdentity -and $CredentialTarget -ne $DefaultTarget -and [CookdownSetup.CredentialVault]::ReadUserName($DefaultTarget)) {
        Stop-Setup "A Credential Manager entry '$DefaultTarget' exists, and the server would connect with it instead of this Windows account. Remove it first: .\Install-CookdownScomMcp.ps1 -Remove -CredentialTarget $DefaultTarget"
    }
    if ($Credential) {
        $userName = $Credential.UserName.TrimStart('\')
        if ($userName -notmatch '^[^\\]+\\[^\\]+$') { Stop-Setup "The SCOM account must be in DOMAIN\user form; '$userName' is not." }
        if ($Credential.Password.Length -eq 0) { Stop-Setup 'The SCOM account has no password.' }
    }

    # SDK folder
    $inGac = Test-SdkInGac
    $candidates = @(Get-SdkCandidates $exeFolder)
    if (-not $PSBoundParameters.ContainsKey('SdkPath')) {
        if ($unattended) { Stop-Setup 'Give -SdkPath, or an empty -SdkPath when the SDK is in the GAC.' }
        if ($inGac) { Write-Step '  The SCOM SDK is installed in the GAC (the operations console is installed), so a folder is optional.' }
        # Offer the first candidate that passes the checks, as the host would skip a 32-bit or blocked copy.
        $suggested = @($candidates | Where-Object { try { -not (Test-SdkFolder $_).ContainsKey('Problem') } catch { $false } }) | Select-Object -First 1
        if (-not $suggested -and $candidates.Count -gt 0) { $suggested = $candidates[0] }
        $options = @()
        if ($suggested) { $options += (New-Object System.Management.Automation.Host.ChoiceDescription "&Use $suggested") }
        $options += (New-Object System.Management.Automation.Host.ChoiceDescription '&Browse...')
        if ($inGac) { $options += (New-Object System.Management.Automation.Host.ChoiceDescription '&None (use the GAC)') }
        $pick = $options[$Host.UI.PromptForChoice('SCOM SDK', 'Which SDK folder should the server use?', [System.Management.Automation.Host.ChoiceDescription[]] $options, 0)].Label
        # An untyped local: assigning $null to the [string] parameter would store '' and hide a cancel.
        $chosen = $null
        if ($pick -like '&Use *') { $chosen = $suggested }
        elseif ($pick -like '&None*') { $chosen = '' }
        elseif ([Threading.Thread]::CurrentThread.ApartmentState -eq 'STA') { $chosen = Select-SdkFolder $suggested }
        else {
            $chosen = Read-Host 'SDK folder path'
            if (-not $chosen) { $chosen = $null }
        }
        if ($null -eq $chosen) { Write-Step 'Cancelled. Nothing was changed.'; exit 1 }
        $SdkPath = $chosen
    }
    $sdkVersion = $null
    if ($SdkPath) {
        $SdkPath = $SdkPath.Trim().TrimEnd('\')
        $check = Test-SdkFolder $SdkPath
        if ($check.ContainsKey('Blocked') -and -not $unattended) {
            Write-Step "  $($check.Problem)"
            if (Test-Yes 'Unblock the SDK files (Unblock-File)?') {
                foreach ($blockedFile in $check.Blocked) { Unblock-File -LiteralPath (Join-Path $SdkPath $blockedFile) }
                $check = Test-SdkFolder $SdkPath
            }
        }
        if ($check.ContainsKey('Problem')) { Stop-Setup $check.Problem }
        $SdkPath = (Resolve-Path -LiteralPath $SdkPath).ProviderPath.TrimEnd('\')
        $sdkVersion = $check.Version
    } elseif (-not $inGac) {
        Stop-Setup 'The SCOM SDK is not in the GAC, so give -SdkPath: a copy of the management server''s ''SDK Binaries'' folder.'
    }

    # Clients
    $claude = Get-ClaudeCode
    $desktopPaths = @(Get-DesktopConfigPaths)
    if (-not $Client) {
        $Client = @()
        if ($claude) { $Client += 'Code' }
        if ($desktopPaths.Count -gt 0) { $Client += 'Desktop' }
        if ($Client.Count -eq 0) { $Client = @('None'); Write-Step '  No Claude Code or Claude Desktop was found, so no client is configured.' }
    }
    if ($Client -contains 'Code' -and -not $claude) { Stop-Setup 'Claude Code (claude) is not on PATH.' }
    if ($Client -contains 'Desktop' -and $desktopPaths.Count -eq 0) { Stop-Setup 'Claude Desktop''s configuration folder was not found.' }
    $desktopConfigs = @{}
    if ($Client -contains 'Desktop') {
        foreach ($path in $desktopPaths) { $desktopConfigs[$path] = Read-DesktopConfig $path }
    }

    # Environment credentials win over the saved entry (story 025), and the clients pass the user's
    # environment, and Claude Code its settings' env, to the server. Stop where they would apply.
    $overrides = @()
    foreach ($scope in 'User', 'Machine') {
        foreach ($variable in 'SCOM_USERNAME', 'SCOM_PASSWORD') {
            if ([Environment]::GetEnvironmentVariable($variable, $scope)) { $overrides += "$variable in the $($scope.ToLowerInvariant()) environment" }
        }
    }
    if ($Client -contains 'Code') {
        foreach ($settingsFile in @((Join-Path $HOME '.claude\settings.json'), (Join-Path $HOME '.claude\settings.local.json'),
                (Join-Path $env:ProgramData 'ClaudeCode\managed-settings.json'))) {
            if (-not (Test-Path -LiteralPath $settingsFile -PathType Leaf)) { continue }
            try { $settings = [IO.File]::ReadAllText($settingsFile) | ConvertFrom-Json } catch { continue }
            if ($settings -isnot [psobject] -or -not $settings.PSObject.Properties['env'] -or $null -eq $settings.env) { continue }
            foreach ($variable in 'SCOM_USERNAME', 'SCOM_PASSWORD') {
                if ($settings.env.PSObject.Properties[$variable] -and $settings.env.$variable) { $overrides += "$variable in the env of $settingsFile" }
            }
        }
    }
    if ($overrides.Count -gt 0) {
        $overridden = 'the saved account'
        if ($UseWindowsIdentity) { $overridden = 'this Windows account' }
        Stop-Setup "The server would use environment credentials instead of $overridden, because of: $($overrides -join '; '). Remove them, then run this again."
    }
    foreach ($variable in 'SCOM_USERNAME', 'SCOM_PASSWORD') {
        if ([Environment]::GetEnvironmentVariable($variable, 'Process')) {
            Write-Host "  Warning: $variable is set in this shell. A client started from this shell would pass it to the server, which would then ignore the saved account." -ForegroundColor Yellow
        }
    }

    if ($existingUser -and $Credential -and -not $unattended -and -not $WhatIfPreference) {
        if (-not (Test-Yes "Replace the saved account '$existingUser' under '$CredentialTarget'?")) { Write-Step 'Nothing was changed.'; exit 1 }
    }

    # ------------------------------------------------------------------ Apply
    $backups = @()
    $configured = @()

    function Save-SetupCredential {
        if ($UseWindowsIdentity) {
            if ($PSCmdlet.ShouldProcess("Credential Manager entry '$CredentialTarget'", 'Delete (connect as this Windows account)')) {
                [void] [CookdownSetup.CredentialVault]::Delete($CredentialTarget)
            }
        } elseif ($PSCmdlet.ShouldProcess("Credential Manager entry '$CredentialTarget'", "Save $($script:userName)")) {
            [CookdownSetup.CredentialVault]::Write($CredentialTarget, $script:userName, $Credential.Password)
        }
    }

    function Register-SetupClients {
        $environment = Get-ServerEnvironment $ManagementServer $SdkPath $CredentialTarget
        $script:configured = @()
        if ($Client -contains 'Code' -and $PSCmdlet.ShouldProcess("Claude Code user entry '$Name'", 'Register')) {
            $previous = Get-ClaudeCodeUserEntry $Name
            [void] (Invoke-Native $claude @('mcp', 'remove', '--scope', 'user', $Name))
            $run = Invoke-Native $claude (New-ClaudeAddArguments $Name $ExePath $hostArguments $environment)
            if ($run.ExitCode -ne 0) {
                $restored = ''
                switch ($previous.State) {
                    'Restorable' {
                        $undo = Invoke-Native $claude (New-ClaudeAddArguments $Name $previous.Command $previous.Arguments $previous.Environment)
                        if ($undo.ExitCode -eq 0) { $restored = " The previous '$Name' entry was restored." }
                        else { $restored = " The previous '$Name' entry was removed and could not be restored." }
                    }
                    'NotRestorable' { $restored = " The previous '$Name' entry was removed and not restored, because $($previous.Reason)." }
                    'Unknown' { $restored = " .claude.json could not be read first, so a previous '$Name' entry may have been removed." }
                }
                Stop-Setup "claude mcp add failed: $(($run.Error + ' ' + $run.Output).Trim())$restored Nothing else was changed."
            }
            $script:configured += "Claude Code (user scope)"
        }
        if ($Client -contains 'Desktop') {
            foreach ($path in @($desktopConfigs.Keys)) {
                if (-not $PSCmdlet.ShouldProcess($path, "Register '$Name'")) { continue }
                $config = $desktopConfigs[$path]
                if (-not $config.PSObject.Properties['mcpServers']) { $config | Add-Member -NotePropertyName mcpServers -NotePropertyValue (New-Object psobject) }
                $entry = [pscustomobject]@{ command = $ExePath; args = $hostArguments; env = [pscustomobject] $environment }
                $config.mcpServers | Add-Member -NotePropertyName $Name -NotePropertyValue $entry -Force
                $backup = Backup-File $path
                if ($backup) { $script:backups += $backup }
                Write-DesktopConfig $path $config
                $script:configured += "Claude Desktop ($path)"
            }
        }
    }

    # Clients first: a failed `claude mcp add` then stops before the vault changes.
    try {
        Register-SetupClients
        Save-SetupCredential
    } catch {
        $done = 'nothing'
        if ($configured.Count -gt 0) { $done = $configured -join '; ' }
        Stop-Setup "$($_.Exception.Message) Already changed: $done. Run this again, or undo with -Remove."
    }

    # ------------------------------------------------------------------ Check
    $expectedSource = "Credential Manager entry '$CredentialTarget'"
    if ($UseWindowsIdentity) { $expectedSource = 'this Windows account' }
    $checkText = 'skipped'
    $result = $null
    if ($WhatIfPreference) {
        $checkText = 'skipped (-WhatIf)'
    } elseif (-not $SkipCheck) {
        while ($true) {
            Write-Step "Checking the connection to $ManagementServer..."
            $result = Invoke-ConnectionCheck $ExePath (Get-ServerEnvironment $ManagementServer $SdkPath $CredentialTarget)
            if ($result.Connected -and $result.Source -ne $expectedSource) {
                $result.Connected = $false
                $result.Error = "The server took its credential from $($result.Source), not from $expectedSource."
            }
            if ($result.Connected) { break }
            if ($result.Source) { $result.Error = "$($result.Error) (credential from $($result.Source))" }
            if ($unattended) { Stop-Setup "The connection check failed: $($result.Error) The settings were saved; correct them and run this again, or undo them with -Remove." }
            Write-Host "  The connection check failed: $($result.Error)" -ForegroundColor Yellow
            if (-not $UseWindowsIdentity -and (Test-AuthenticationError $result.Error)) {
                if (-not (Test-Yes 'Enter the SCOM account again?')) { break }
                $Credential = Get-Credential -Message 'SCOM account, as DOMAIN\user' -UserName $userName
                if (-not $Credential) { break }
                $userName = $Credential.UserName.TrimStart('\')
                if ($userName -notmatch '^[^\\]+\\[^\\]+$' -or $Credential.Password.Length -eq 0) { Write-Step '  That account is not in DOMAIN\user form with a password.'; continue }
                Save-SetupCredential
            } elseif (Test-SdkError $result.Error) {
                if (-not (Test-Yes 'Choose another SDK folder?')) { break }
                $picked = $null
                if ([Threading.Thread]::CurrentThread.ApartmentState -eq 'STA') { $picked = Select-SdkFolder $SdkPath } else { $picked = Read-Host 'SDK folder path' }
                if (-not $picked) { break }
                $check = Test-SdkFolder $picked
                if ($check.ContainsKey('Problem')) { Write-Step "  $($check.Problem)"; continue }
                $SdkPath = (Resolve-Path -LiteralPath $picked).ProviderPath.TrimEnd('\')
                $sdkVersion = $check.Version
                Register-SetupClients
            } else {
                break
            }
        }
        if ($result.Connected) { $checkText = "connected to $($result.Group) as $($result.Identity)" } else { $checkText = "failed: $($result.Error)" }
    }

    # ------------------------------------------------------------------ Summary (never the password)
    $source = $expectedSource
    if ($result -and $result.Source) { $source = $result.Source }
    $sdkText = '(GAC)'
    if ($SdkPath) { $sdkText = "$SdkPath, version $sdkVersion" }
    Write-Step ''
    if ($WhatIfPreference) { Write-Step 'Summary (-WhatIf: nothing was changed)' } else { Write-Step 'Summary' }
    if ($Credential) { Write-Step "  Account:           $userName" } else { Write-Step "  Account:           $account (Windows)" }
    Write-Step "  Credential source: $source"
    Write-Step "  Management server: $ManagementServer"
    Write-Step "  SDK:               $sdkText"
    Write-Step "  Server exe:        $ExePath"
    if ($configured.Count -gt 0) { Write-Step "  Clients:           $($configured -join '; ')" } else { Write-Step '  Clients:           none' }
    if ($backups.Count -gt 0) { Write-Step "  Backups:           $($backups -join '; ')" }
    Write-Step "  Check:             $checkText"
    if ($Client -contains 'Desktop' -and -not $WhatIfPreference) { Write-Step 'Restart Claude Desktop to pick up the change.' }

    if ($result -and -not $result.Connected) { exit 1 }
    exit 0
} catch {
    Stop-Setup $_.Exception.Message
}
