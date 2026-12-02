# Shared fixture for the two offline help checks. Run on Windows with PowerShell 7.5+.
$root = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
. "$root/tests/ScomMcpLabProfile.ps1"

function Get-OfflineHelpFixture([string] $Profile, [string] $Deployment, [string] $ExpectedSha256,
    [switch] $EnableWrites, [switch] $DisableDataWarehouse) {
    $directory = (Resolve-Path -LiteralPath $Deployment).Path
    $exe = Join-Path $directory 'cookdown-scom-mcp.exe'
    if ($directory -eq $root -or $directory.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Publish to a unique directory outside the checkout.'
    }
    $build = if ($ExpectedSha256) {
        New-ScomMcpLabProcessStartInfo $Profile $exe $ExpectedSha256
    } else {
        New-ScomMcpLabProcessStartInfo $Profile
    }
    $hash = (Get-FileHash -LiteralPath $exe).Hash
    if ($hash -ne (Get-FileHash -LiteralPath $build.FileName).Hash) {
        throw 'The published executable differs from this worktree build.'
    }
    $server = $build.Environment['SCOM_Scom__ManagementServer'] ?? $build.Environment['SCOM_SERVER']
    if (-not $server) { throw 'The profile needs a configured SCOM management server.' }
    $codex = (Get-Command codex -CommandType Application | Select-Object -First 1).Source
    $policy = @('sandbox', '-P', ':read-only', '-C', $directory, '--')
    # Exercise raw sockets under precisely the launch policy used by the MCP server.
    $probe = {
        $r = [ordered]@{ processIdentity = [Security.Principal.WindowsIdentity]::GetCurrent().Name }
        foreach ($target in @(@($env:SCOM_Scom__ManagementServer, 5724), @('1.1.1.1', 443))) {
            $client = [Net.Sockets.TcpClient]::new()
            try {
                $client.ConnectAsync([string] $target[0], [int] $target[1]).WaitAsync([timespan]::FromSeconds(5)).GetAwaiter().GetResult()
                throw 'Unexpectedly connected.'
            } catch {
                $cause = $_.Exception.GetBaseException()
                if ($cause -isnot [Net.Sockets.SocketException] -or $cause.SocketErrorCode -ne 'AccessDenied') { throw }
                $r[($target -join ':')] = $cause.SocketErrorCode.ToString()
            } finally { $client.Dispose() }
        }
        $r | ConvertTo-Json -Compress
    }
    $previous = $env:SCOM_Scom__ManagementServer
    try {
        $env:SCOM_Scom__ManagementServer = $server
        $control = & $codex @policy (Get-Process -Id $PID).Path -NoProfile -NonInteractive -Command $probe.ToString()
        if ($LASTEXITCODE -ne 0) { throw 'Failed to verify socket isolation.' }
        $control = $control | ConvertFrom-Json -AsHashtable
    } finally { $env:SCOM_Scom__ManagementServer = $previous }

    $settings = @{ SCOM_Scom__ManagementServer = $server }
    if ($env:SCOM_SDK_PATH) { $settings.SCOM_SDK_PATH = $env:SCOM_SDK_PATH }
    $arguments = $policy + $exe
    if ($EnableWrites) { $arguments += '--enable-writes' }
    if ($DisableDataWarehouse) { $arguments += '--disable-data-warehouse' }
    $launcher = [Diagnostics.ProcessStartInfo]::new($codex)
    $launcher.UseShellExecute = $false
    $launcher.CreateNoWindow = $true
    foreach ($a in $arguments) { $launcher.ArgumentList.Add($a) }
    foreach ($key in $settings.Keys) { $launcher.Environment[$key] = $settings[$key] }
    $config = @{ mcpServers = @{ 'cookdown-scom-mcp' = @{ command = $codex; args = $arguments; env = $settings } } }
    $catalogue = & "$root/tests/Invoke-McpStdio.ps1" -Profile $Profile -LocalLauncher $launcher -ListTools |
        Out-String | ConvertFrom-Json -AsHashtable
    if (-not $catalogue.tools -or -not $catalogue._meta.'io.modelcontextprotocol/serverInfo'.version) {
        throw 'The published server did not identify itself and return its installed tools.'
    }
    @{
        config = $config
        discovery = $catalogue
        notes = @{
            labProfile = $Profile
            configuredServer = $server
            deployment = $directory
            hostSha256 = $hash
            buildVersion = (Get-Item -LiteralPath $exe).VersionInfo.ProductVersion
            isolation = $control
        }
    }
}

function Invoke-HelpClient($Fixture, [string] $Prompt) {
    $temporaryProfile = 'offline-014-' + [guid]::NewGuid().ToString('N')
    $path = Join-Path $root ".claude/scom-$temporaryProfile.json"
    try {
        $Fixture.config | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $path -Encoding utf8NoBOM
        $run = & "$root/tests/Invoke-McpTest.ps1" -Profile $temporaryProfile -Tool scom_get_help -Prompt $Prompt |
            Out-String | ConvertFrom-Json
        if ($run.harnessExitCode -ne 0) { throw "Claude Code harness failed ($($run.failure))." }
        $run
    } finally {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
    }
}

function Get-HelpTrace($Run) {
    $events = Get-Content -LiteralPath (Join-Path $root $Run.rawOutput) | ForEach-Object {
        ConvertFrom-Json -InputObject $_ -Depth 70 -AsHashtable
    }
    $calls = @($events | Where-Object type -eq 'assistant' | ForEach-Object { $_.message.content } | Where-Object type -eq 'tool_use')
    foreach ($call in $calls) {
        if ($call.name -cne 'mcp__cookdown-scom-mcp__scom_get_help') { throw 'Unexpected tool invoked in help check.' }
    }
    @{ calls = $calls; replies = @($events | Where-Object type -eq 'user') }
}
