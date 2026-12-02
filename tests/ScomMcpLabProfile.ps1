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

function Resolve-ScomMcpLabHostExecutable([string] $HostExecutable, [string] $ExpectedSha256) {
    $root = Split-Path -Parent $PSScriptRoot
    if ([bool]$HostExecutable -ne [bool]$ExpectedSha256) {
        throw 'Supply both -HostExecutable and -ExpectedSha256 for an extracted candidate.'
    }
    if ($HostExecutable) {
        if (-not [IO.Path]::IsPathFullyQualified($HostExecutable) -or
            (Split-Path -Leaf $HostExecutable) -ine 'cookdown-scom-mcp.exe' -or
            $ExpectedSha256 -notmatch '^[a-fA-F0-9]{64}$') {
            throw 'Supply the absolute cookdown-scom-mcp.exe path and its SHA-256.'
        }
        $candidate = (Resolve-Path -LiteralPath $HostExecutable).ProviderPath
        if ((Get-FileHash -LiteralPath $candidate).Hash -ine $ExpectedSha256) {
            throw 'The candidate executable SHA-256 differs from -ExpectedSha256.'
        }
        return $candidate
    }

    # A copied profile can point at a different checkout. Always run this build.
    $exe = Join-Path $root 'src/CookdownCommunity.Scom.Mcp.Host/bin/Release/net48/cookdown-scom-mcp.exe'
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
        throw 'Build the MCP host in Release configuration before running the harness.'
    }
    $exe
}

function Get-ScomMcpLabHostArguments($Server, [switch] $EnableWrites, [switch] $DisableDataWarehouse) {
    foreach ($argument in $Server['args']) { [string] $argument }
    if ($EnableWrites) { '--enable-writes' }
    if ($DisableDataWarehouse) { '--disable-data-warehouse' }
}

function Test-ScomMcpLabWritesEnabled([string[]] $HostArguments) {
    $enabled = $false
    foreach ($argument in $HostArguments) {
        if ($argument -ceq '--enable-writes') { $enabled = $true }
        if ($argument.StartsWith('--enable-writes=', [StringComparison]::Ordinal) -and
            -not [bool]::TryParse($argument.Substring('--enable-writes='.Length), [ref]$enabled)) {
            throw 'An --enable-writes argument value must be true or false.'
        }
    }
    $enabled
}

function Test-ScomMcpLabWarehouseDisabled([string[]] $HostArguments, [string] $PackagedValue) {
    $disabled = $false
    foreach ($argument in $HostArguments) {
        if ($argument -ceq '--disable-data-warehouse') { $disabled = $true }
        if ($argument.StartsWith('--disable-data-warehouse=', [StringComparison]::Ordinal)) {
            $value = $false
            if (-not [bool]::TryParse($argument.Substring('--disable-data-warehouse='.Length), [ref]$value)) {
                throw 'An --disable-data-warehouse argument value must be true or false.'
            }
            $disabled = $disabled -or $value
        }
    }
    if (-not $disabled -and -not [string]::IsNullOrWhiteSpace($PackagedValue) -and
        -not [bool]::TryParse($PackagedValue, [ref]$disabled)) {
        throw 'SCOM_DISABLE_DATA_WAREHOUSE must be true or false.'
    }
    $disabled
}

function New-ScomMcpLabProcessStartInfo([string] $Profile, [string] $HostExecutable, [string] $ExpectedSha256,
    [switch] $EnableWrites, [switch] $DisableDataWarehouse) {
    $server = Get-ScomMcpLabProfile $Profile
    $exe = Resolve-ScomMcpLabHostExecutable $HostExecutable $ExpectedSha256

    $start = [System.Diagnostics.ProcessStartInfo]::new($exe)
    $start.WorkingDirectory = Split-Path -Parent $exe
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    foreach ($argument in (Get-ScomMcpLabHostArguments $server -EnableWrites:$EnableWrites -DisableDataWarehouse:$DisableDataWarehouse)) {
        $start.ArgumentList.Add($argument)
    }
    foreach ($name in 'SCOM_Scom__ManagementServer', 'SCOM_SERVER', 'SCOM_USERNAME', 'SCOM_PASSWORD') {
        [void] $start.Environment.Remove($name)
    }
    foreach ($name in $server.env.Keys) {
        $start.Environment[$name] = [string] $server.env[$name]
    }
    $start
}

function New-ScomMcpLabLauncherStartInfo([string] $Profile, [string] $WinRmDeployment, [int] $RequestTimeoutSeconds = 120,
    [string] $HostExecutable, [string] $ExpectedSha256, [switch] $EnableWrites, [switch] $DisableDataWarehouse) {
    if ($WinRmDeployment -and ($HostExecutable -or $ExpectedSha256)) {
        throw 'For WinRM, put the executable and hash in the deployment manifest.'
    }
    if ([bool]$HostExecutable -ne [bool]$ExpectedSha256) {
        throw 'Supply both -HostExecutable and -ExpectedSha256 for an extracted candidate.'
    }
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
    if ($HostExecutable) { $arguments += @('-HostExecutable', $HostExecutable, '-ExpectedSha256', $ExpectedSha256) }
    if ($EnableWrites) { $arguments += '-EnableWrites' }
    if ($DisableDataWarehouse) { $arguments += '-DisableDataWarehouse' }
    foreach ($argument in $arguments) { $start.ArgumentList.Add($argument) }
    $start
}
