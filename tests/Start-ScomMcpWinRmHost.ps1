#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[a-zA-Z0-9_-]+$')]
    [string] $Profile,

    [Parameter(Mandatory)]
    [string] $DeploymentPath,

    # How long one relayed request may wait for its response before the relay fails.
    [ValidateRange(1, 900)]
    [int] $RequestTimeoutSeconds = 120,
    [switch] $EnableWrites,
    [switch] $DisableDataWarehouse
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/ScomMcpLabProfile.ps1"
$deployment = Get-Content -Raw -LiteralPath $DeploymentPath | ConvertFrom-Json
$computerName = $deployment.WinRmComputerName
if ($computerName -notmatch '^[a-zA-Z0-9-]+\.[a-zA-Z0-9.-]+$' -or
    $deployment.Sha256 -notmatch '^[a-fA-F0-9]{64}$' -or
    -not [IO.Path]::IsPathFullyQualified([string] $deployment.Executable) -or
    (Split-Path -Leaf $deployment.Executable) -ine 'cookdown-scom-mcp.exe') {
    throw 'The WinRM deployment must specify a host FQDN, an absolute MCP executable path, and its SHA-256 hash.'
}
$shortName, $realm = $computerName -split '\.', 2
$profileServer = Get-ScomMcpLabProfile $Profile
$hostArguments = @(Get-ScomMcpLabHostArguments $profileServer -EnableWrites:$EnableWrites -DisableDataWarehouse:$DisableDataWarehouse)
$allowWrites = Test-ScomMcpLabWritesEnabled $hostArguments
$settings = $profileServer.env
$warehouseOff = Test-ScomMcpLabWarehouseDisabled $hostArguments $settings.SCOM_DISABLE_DATA_WAREHOUSE
$hasWarehouseSetting = $null -ne $settings -and $settings.Contains('SCOM_DISABLE_DATA_WAREHOUSE')
if ($settings.SCOM_USERNAME -notmatch '^[^\\]+\\([^\\@]+)$' -or -not $settings.SCOM_PASSWORD) {
    throw 'The WinRM launcher requires SCOM_USERNAME (DOMAIN\user) and SCOM_PASSWORD in the lab profile.'
}
$account = $Matches[1]
$secret = ConvertTo-SecureString $settings.SCOM_PASSWORD -AsPlainText -Force
$session = $null
try {
    [Console]::InputEncoding = [Text.UTF8Encoding]::new($false)
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
    $scomCredential = [pscredential]::new($settings.SCOM_USERNAME, $secret)
    $session = New-PSSession -ComputerName $computerName -Authentication Kerberos `
        -Credential ([pscredential]::new("$account@$realm", $secret))

    $launchArguments = @($computerName, $shortName, $deployment.Executable, $deployment.Sha256, $deployment.SdkPath,
        $scomCredential, $allowWrites, $warehouseOff, $hasWarehouseSetting)
    $launched = Invoke-Command -Session $session -ArgumentList $launchArguments -ScriptBlock {
        param($server, $expectedComputer, $exe, $expectedHash, $sdk, $credential, [bool] $allowWrites, [bool] $warehouseOff, [bool] $hasWarehouseSetting)
        # Compare DNS host names: COMPUTERNAME is the NetBIOS name, which is cut to 15 characters.
        $remoteHost = ([Net.Dns]::GetHostName() -split '\.', 2)[0]
        if ($remoteHost -ine $expectedComputer) {
            throw "The remote computer '$remoteHost' differs from '$expectedComputer' in the deployment manifest."
        }
        if ((Get-FileHash -LiteralPath $exe).Hash -ine $expectedHash) {
            throw 'The remote MCP executable hash differs from the deployment manifest. Restage the build or update Sha256.'
        }
        $start = [Diagnostics.ProcessStartInfo]::new($exe)
        $start.WorkingDirectory = Split-Path -Parent $exe
        $start.UseShellExecute = $false
        $start.CreateNoWindow = $true
        $start.RedirectStandardInput = $true
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        $start.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
        # The remote Windows PowerShell endpoint uses .NET Framework and has no ArgumentList.
        $flags = @()
        if ($allowWrites) { $flags += '--enable-writes' }
        if ($warehouseOff) { $flags += '--disable-data-warehouse' }
        elseif ($hasWarehouseSetting) { $start.EnvironmentVariables['SCOM_DISABLE_DATA_WAREHOUSE'] = 'false' }
        $start.Arguments = $flags -join ' '
        if ($sdk) { $start.EnvironmentVariables['SCOM_SDK_PATH'] = $sdk }
        $start.EnvironmentVariables['SCOM_Scom__ManagementServer'] = $server
        $start.EnvironmentVariables['SCOM_USERNAME'] = $credential.UserName
        $start.EnvironmentVariables['SCOM_PASSWORD'] = $credential.GetNetworkCredential().Password
        $global:scomMcpProcess = [Diagnostics.Process]::Start($start)
        $global:scomMcpStderr = $global:scomMcpProcess.StandardError.ReadToEndAsync()

        # If this launcher dies without cleaning up, WinRM keeps the remote shell "Connected" for
        # hours, so its idle timeout never starts. The lease file's UTC write time is the moment
        # the launcher's lease expires. After that, a watchdog ends the MCP host and this shell.
        $global:scomMcpLease = Join-Path $env:TEMP "cookdown-scom-mcp-$PID.lease"
        Set-Content -LiteralPath $global:scomMcpLease -Value '' -Encoding ascii
        (Get-Item -LiteralPath $global:scomMcpLease).LastWriteTimeUtc = [DateTime]::UtcNow.AddSeconds(60)
        $watchdog = @'
param($lease, $mcpId, $sessionHostId)
while ($true) {
    Start-Sleep -Seconds 5
    if (-not (Get-Process -Id $mcpId -ErrorAction SilentlyContinue)) { break }
    $item = Get-Item -LiteralPath $lease -ErrorAction SilentlyContinue
    if (-not $item -or [DateTime]::UtcNow -gt $item.LastWriteTimeUtc) {
        Stop-Process -Id $mcpId -Force -ErrorAction SilentlyContinue
        Stop-Process -Id $sessionHostId -Force -ErrorAction SilentlyContinue
        break
    }
}
Remove-Item -LiteralPath $lease -Force -ErrorAction SilentlyContinue
'@
        $leaseLiteral = $global:scomMcpLease -replace "'", "''"
        $command = "& { $watchdog } '$leaseLiteral' $($global:scomMcpProcess.Id) $PID"
        $watch = [Diagnostics.ProcessStartInfo]::new("$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe")
        $watch.UseShellExecute = $false
        $watch.CreateNoWindow = $true
        # The remote endpoint runs Windows PowerShell 5.1, so ProcessStartInfo has no ArgumentList.
        $watch.Arguments = '-NoProfile -NonInteractive -EncodedCommand ' +
            [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
        $watcher = [Diagnostics.Process]::Start($watch)
        if ($watcher.WaitForExit(1000)) {
            $global:scomMcpProcess.Kill()
            throw "The remote cleanup watchdog exited at once with code $($watcher.ExitCode)."
        }
        @{ computer = [Net.Dns]::GetHostName(); processId = $global:scomMcpProcess.Id; sha256 = $expectedHash }
    }
    [Console]::Error.WriteLine("WinRM started MCP on $($launched.computer), PID $($launched.processId).")
    if ($env:COOKDOWN_SCOM_MCP_LAUNCH_LOG) {
        $launched | ConvertTo-Json -Compress | Add-Content -LiteralPath $env:COOKDOWN_SCOM_MCP_LAUNCH_LOG -Encoding utf8
    }

    # This smoke-test relay sends one request at a time and leaves stdout for MCP messages.
    # While the client is quiet, extend the remote lease so the watchdog keeps the host running.
    $clientInput = [IO.StreamReader]::new([Console]::OpenStandardInput(), [Text.UTF8Encoding]::new($false))
    while ($true) {
        $read = $clientInput.ReadLineAsync()
        while (-not $read.Wait(15000)) {
            Invoke-Command -Session $session -ScriptBlock {
                (Get-Item -LiteralPath $global:scomMcpLease).LastWriteTimeUtc = [DateTime]::UtcNow.AddSeconds(60)
            }
        }
        $line = $read.GetAwaiter().GetResult()
        if ($null -eq $line) { break }
        $responses = Invoke-Command -Session $session -ArgumentList $line, $RequestTimeoutSeconds -ScriptBlock {
            param([string] $json, [int] $timeoutSeconds)
            # One lease covers the whole request, so a request still running after the launcher
            # dies cannot keep the host alive past its own timeout.
            $deadline = [DateTime]::UtcNow.AddSeconds($timeoutSeconds)
            (Get-Item -LiteralPath $global:scomMcpLease).LastWriteTimeUtc = $deadline.AddSeconds(60)
            $request = ConvertFrom-Json -InputObject $json
            $process = $global:scomMcpProcess
            $bytes = [Text.Encoding]::UTF8.GetBytes($json + [Environment]::NewLine)
            $process.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
            $process.StandardInput.BaseStream.Flush()
            if (-not $request.PSObject.Properties['id']) { return }
            do {
                $read = $process.StandardOutput.ReadLineAsync()
                $remainingMs = [Math]::Max(0, [int] ($deadline - [DateTime]::UtcNow).TotalMilliseconds)
                if (-not $read.Wait($remainingMs)) {
                    throw "The remote MCP request timed out after $timeoutSeconds seconds."
                }
                $response = $read.GetAwaiter().GetResult()
                if ($null -eq $response) { throw 'The remote MCP host closed stdout.' }
                $reply = ConvertFrom-Json -InputObject $response
                $response
            } while ($reply.id -ne $request.id)
        }
        foreach ($response in $responses) { [Console]::WriteLine([string] $response) }
    }
} finally {
    try {
        if ($session) {
            try {
                $diagnostics = Invoke-Command -Session $session -ScriptBlock {
                    $process = $global:scomMcpProcess
                    if ($process) {
                        try {
                            $process.StandardInput.Close()
                            if (-not $process.WaitForExit(3000)) {
                                $process.Kill()
                                [void] $process.WaitForExit(3000)
                            }
                            if ($global:scomMcpStderr.IsCompleted) { $global:scomMcpStderr.GetAwaiter().GetResult() }
                        } finally {
                            $process.Dispose()
                            Remove-Item -LiteralPath $global:scomMcpLease -Force -ErrorAction SilentlyContinue
                        }
                    }
                }
                if ($diagnostics) { [Console]::Error.WriteLine($diagnostics) }
            } finally { Remove-PSSession $session }
        }
    } finally { $secret.Dispose() }
}
