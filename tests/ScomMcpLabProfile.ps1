function Get-ScomMcpLabProfile([string] $Profile) {
    $root = Split-Path -Parent $PSScriptRoot
    $profilePath = Join-Path $root ".claude/scom-$Profile.json"
    if (-not (Test-Path -LiteralPath $profilePath -PathType Leaf)) {
        throw "MCP profile '$Profile' was not found in .claude."
    }
    try {
        $config = Get-Content -Raw -LiteralPath $profilePath | ConvertFrom-Json -AsHashtable
    } catch {
        throw "MCP profile '$Profile' could not be read as JSON."
    }
    if ($config.mcpServers -isnot [System.Collections.IDictionary] -or $config.mcpServers.Count -ne 1) {
        throw "MCP profile '$Profile' must contain exactly one server in mcpServers."
    }
    @($config.mcpServers.Values)[0]
}

function New-ScomMcpLabProcessStartInfo([string] $Profile) {
    $root = Split-Path -Parent $PSScriptRoot
    $server = Get-ScomMcpLabProfile $Profile

    # A copied profile can point at a different checkout. Always run this build.
    $exe = Join-Path $root 'src/Cookdown.Scom.Mcp.Host/bin/Release/net48/cookdown-scom-mcp.exe'
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
        throw 'Build the MCP host in Release configuration before running the harness.'
    }

    $start = [System.Diagnostics.ProcessStartInfo]::new($exe)
    $start.WorkingDirectory = $root
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    foreach ($argument in $server.args) {
        $start.ArgumentList.Add([string] $argument)
    }
    foreach ($name in 'SCOM_Scom__ManagementServer', 'SCOM_USERNAME', 'SCOM_PASSWORD') {
        [void] $start.Environment.Remove($name)
    }
    foreach ($name in $server.env.Keys) {
        $start.Environment[$name] = [string] $server.env[$name]
    }
    $start
}

function New-ScomMcpLabLauncherStartInfo([string] $Profile, [string] $WinRmDeployment, [int] $RequestTimeoutSeconds = 120) {
    $start = [System.Diagnostics.ProcessStartInfo]::new((Get-Process -Id $PID).Path)
    $start.WorkingDirectory = Split-Path -Parent $PSScriptRoot
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $script = if ($WinRmDeployment) { 'Start-ScomMcpWinRmHost.ps1' } else { 'Start-ScomMcpLabHost.ps1' }
    $arguments = @('-NoProfile', '-NonInteractive', '-File', (Join-Path $PSScriptRoot $script), '-Profile', $Profile)
    if ($WinRmDeployment) {
        $arguments += @(
            '-DeploymentPath', (Resolve-Path -LiteralPath $WinRmDeployment).Path,
            '-RequestTimeoutSeconds', [string] $RequestTimeoutSeconds
        )
    }
    foreach ($argument in $arguments) { $start.ArgumentList.Add($argument) }
    $start
}
