#Requires -Version 5.1
#Requires -PSEdition Desktop
# Story 028 development checks over the built Adapter, in one Windows PowerShell process against the
# assigned lab: a suspect mark recovered in place with the timeline cache dropped, shared recovery
# (success and failure), a failure from before a caller looked not shared, the identity refusal and
# the next call trying again, and Dispose dropping the timeline cache. Stops and starts OMSDK once.
# Not a retained check: it reaches internals by reflection. Writes a JSON record with no password.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]+$')][string] $Profile,
    [Parameter(Mandatory)][string] $ResultPath,
    [string] $SdkPath = (Join-Path $env:ProgramFiles 'Microsoft System Center/Operations Manager/Console/SDK Binaries')
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../../..')).Path
$server = (Get-Content -Raw -LiteralPath "$root/.claude/scom-$Profile.json" | ConvertFrom-Json).mcpServers.'cookdown-scom-mcp'.env
$local = Get-Content -Raw -LiteralPath "$root/tests/fixtures/local/connection-recovery.json" | ConvertFrom-Json
if ($local.profile -cne $Profile) { throw "The connection recovery fixture does not describe profile '$Profile'." }
$password = [string]$server.SCOM_PASSWORD
$remote = New-Object pscredential ($local.winRmUserPrincipal, (ConvertTo-SecureString $password -AsPlainText -Force))
[Environment]::SetEnvironmentVariable('SCOM_USERNAME', [string]$server.SCOM_USERNAME)
[Environment]::SetEnvironmentVariable('SCOM_PASSWORD', $password)

$bin = "$root/src/CookdownCommunity.Scom.Mcp.Host/bin/Release/net48"
$refs = @("$bin/CookdownCommunity.Scom.Mcp.Adapter.dll", "$bin/CookdownCommunity.Scom.Mcp.Core.dll",
    (Join-Path $SdkPath 'Microsoft.EnterpriseManagement.Core.dll'), (Join-Path $SdkPath 'Microsoft.EnterpriseManagement.OperationsManager.dll'),
    'System.Core', (Join-Path ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory()) 'netstandard.dll'))
foreach ($r in $refs[0..3]) { [void][Reflection.Assembly]::LoadFrom($r) }
Add-Type -ReferencedAssemblies $refs -TypeDefinition @'
using System; using System.Collections.Concurrent; using System.Diagnostics; using System.IO; using System.Linq;
using System.Reflection; using System.Threading; using System.Threading.Tasks;
using CookdownCommunity.Scom.Mcp.Adapter.Connection; using CookdownCommunity.Scom.Mcp.Core.Configuration;
public static class Dev {
    const BindingFlags Any = BindingFlags.Instance | BindingFlags.NonPublic | BindingFlags.Public;
    static readonly StringWriter Err = new StringWriter();
    static int _read;
    public static void CaptureStderr() { Console.SetError(TextWriter.Synchronized(Err)); }
    public static string[] NewStderr() {
        var all = Err.ToString().Split(new[] { "\r\n", "\n" }, StringSplitOptions.RemoveEmptyEntries);
        var fresh = all.Skip(_read).ToArray(); _read = all.Length; return fresh;
    }
    public static IAuthorisedScomConnection Create(string server) {
        return new AuthorisedScomConnectionFactory().Create(new ScomConnectionOptions { ManagementServer = server });
    }
    public static ManagementGroupConnection Held(IAuthorisedScomConnection c) {
        return (ManagementGroupConnection)c.GetType().GetField("_connection", Any).GetValue(c);
    }
    public static string Pinned(IAuthorisedScomConnection c) { return (string)c.GetType().GetField("_pinnedIdentity", Any).GetValue(c); }
    public static void Pin(IAuthorisedScomConnection c, string identity) { c.GetType().GetField("_pinnedIdentity", Any).SetValue(c, identity); }
    public static void MarkSuspect(ManagementGroupConnection m) {
        typeof(ManagementGroupConnection).GetMethod("MarkSuspect", Any).Invoke(m, new object[] { new InvalidOperationException("dev check: marked suspect") });
    }
    static object CacheOf(object area) {
        for (var t = area.GetType(); t != null; t = t.BaseType) {
            var p = t.GetProperty("Cache", Any | BindingFlags.DeclaredOnly);
            if (p != null) return p.GetValue(area);
        }
        throw new InvalidOperationException("no Cache");
    }
    public static void SeedTimeline(ManagementGroupConnection m) {
        ((ConcurrentDictionary<string, object>)CacheOf(m.Timeline))["dev-check"] = new object();
    }
    public static int TimelineEntries(ManagementGroupConnection m) { return ((ConcurrentDictionary<string, object>)CacheOf(m.Timeline)).Count; }
    public static string Call(IAuthorisedScomConnection c) {
        var clock = Stopwatch.StartNew();
        try { return "ok " + c.UseManagementGroup(g => g.Identity) + " (" + clock.ElapsedMilliseconds + " ms)"; }
        catch (Exception e) { return "error " + e.GetType().Name + " (" + clock.ElapsedMilliseconds + " ms): " + e.Message; }
    }
    public static string[] Concurrent(IAuthorisedScomConnection c, int n) {
        var barrier = new Barrier(n);
        var tasks = Enumerable.Range(0, n).Select(_ => Task.Run(() => { barrier.SignalAndWait(); return Call(c); })).ToArray();
        Task.WaitAll(tasks);
        return tasks.Select(t => t.Result).ToArray();
    }
    public static void DisposeAll(IAuthorisedScomConnection c) { c.Dispose(); }
}
'@

function Invoke-Service([string] $Operation) {
    Invoke-Command -ComputerName $local.winRmComputer -Credential $remote -Authentication Kerberos -ArgumentList $Operation -ScriptBlock {
        param($operation)
        $ErrorActionPreference = 'Stop'
        if ($operation -eq 'Stop') { Stop-Service -Name OMSDK -Force } else { Start-Service -Name OMSDK; Get-Service cshost | Where-Object Status -ne 'Running' | Start-Service }
        (Get-Service OMSDK).Status.ToString()
    }
}

$steps = New-Object System.Collections.ArrayList
function Step([string] $Name, $Result, $Extra) {
    $record = [ordered]@{ step = $Name; atUtc = [DateTime]::UtcNow.ToString('o'); result = $Result
        reconnects = $connection.Reconnects; lastReconnectKind = if ($connection.LastReconnect) { $connection.LastReconnect.Kind } else { $null }
        stderr = @([Dev]::NewStderr() | Where-Object { $_ -like 'cookdown-scom-mcp: *' }) }
    if ($Extra) { foreach ($k in $Extra.Keys) { $record[$k] = $Extra[$k] } }
    [void]$steps.Add($record)
    "{0}: {1}" -f $Name, (@($Result) -join ' | ')
}

[Dev]::CaptureStderr()
$connection = [Dev]::Create([string]$server.SCOM_Scom__ManagementServer)
$stopped = $false
try {
    Step 'first call' ([Dev]::Call($connection))
    $identity = [Dev]::Pinned($connection)

    # A suspect mark from an earlier call: in place, and the retired wrapper's timeline cache is dropped.
    $first = [Dev]::Held($connection)
    [Dev]::SeedTimeline($first)
    $seeded = [Dev]::TimelineEntries($first)
    [Dev]::MarkSuspect($first)
    $r = [Dev]::Call($connection)
    Step 'suspect mark, then a call' $r @{ timelineEntriesBefore = $seeded; timelineEntriesAfterRetire = [Dev]::TimelineEntries($first)
        replaced = -not [object]::ReferenceEquals($first, [Dev]::Held($connection)) }

    # FR-010 success: four calls meet one suspect connection and share one recovery.
    [Dev]::MarkSuspect([Dev]::Held($connection))
    Step 'four concurrent calls, one recovery' ([Dev]::Concurrent($connection, 4))

    # FR-011: the identity refusal on its own, then each call tries again, then succeeds once it matches.
    [Dev]::Pin($connection, 'DEVCHECK\NotThisAccount')
    [Dev]::MarkSuspect([Dev]::Held($connection))
    Step 'identity refused' ([Dev]::Call($connection))
    Step 'next call, identity still refused' ([Dev]::Call($connection))
    [Dev]::Pin($connection, $identity)
    Step 'next call, identity matches again' ([Dev]::Call($connection))

    # FR-010 failure: with OMSDK stopped, four calls share one failed recovery.
    $status = Invoke-Service 'Stop'; $stopped = $true
    [Dev]::MarkSuspect([Dev]::Held($connection))
    Step 'four concurrent calls, OMSDK stopped' ([Dev]::Concurrent($connection, 4)) @{ omsdk = $status }
    # FR-004: a failure from before this caller looked is not shared; this call tries again.
    Step 'a later call, OMSDK still stopped' ([Dev]::Call($connection))
}
finally {
    if ($stopped) {
        $status = Invoke-Service 'Start'
        $clock = [Diagnostics.Stopwatch]::StartNew()
        do { Start-Sleep -Seconds 5; $r = [Dev]::Call($connection) } while ($r -notlike 'ok *' -and $clock.Elapsed.TotalSeconds -lt 240)
        Step 'OMSDK started, then calls until one succeeds' $r @{ omsdk = $status; waitedSeconds = [int]$clock.Elapsed.TotalSeconds }
    }
    $last = [Dev]::Held($connection)
    if ($last) {
        [Dev]::SeedTimeline($last)
        [Dev]::DisposeAll($connection)
        Step 'dispose' 'disposed' @{ timelineEntriesAfterDispose = [Dev]::TimelineEntries($last) }
    }
}

$record = [ordered]@{ check = 'story 028 development checks over the Adapter'; profile = $Profile; identity = $identity
    adapterSha256 = (Get-FileHash -Algorithm SHA256 "$bin/CookdownCommunity.Scom.Mcp.Adapter.dll").Hash
    revision = (git -C $root rev-parse HEAD); dirty = [bool](git -C $root status --porcelain -- src); steps = $steps }
$json = $record | ConvertTo-Json -Depth 6
if ($json.Contains($password)) { throw 'The record contains the profile password; not saved.' }
[IO.File]::WriteAllText($ResultPath, $json)
"saved $ResultPath"
