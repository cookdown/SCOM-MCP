# Dot-sourced by the story 028 fault host and checks. Lab settings come from the ignored profile
# and tests/fixtures/local/connection-recovery.json; nothing lab-specific is committed here.
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
. "$root/tests/ScomMcpLabProfile.ps1"

function Get-ConnectionRecoveryLab([string] $Profile) {
    $server = Get-ScomMcpLabProfile $Profile
    $localPath = "$root/tests/fixtures/local/connection-recovery.json"
    if (!(Test-Path -LiteralPath $localPath)) {
        throw 'Write tests/fixtures/local/connection-recovery.json (see tests/fixtures/README.md, Connection recovery).'
    }
    $local = Get-Content -LiteralPath $localPath -Raw | ConvertFrom-Json -AsHashtable
    if ($local.profile -cne $Profile -or !$local.winRmComputer -or !$local.winRmUserPrincipal -or !$local.identity) {
        throw "The connection recovery fixture does not describe profile '$Profile'."
    }
    $password = [string]$server.env.SCOM_PASSWORD
    if (!$password -or !$server.env.SCOM_USERNAME) { throw 'The profile must carry SCOM_USERNAME and SCOM_PASSWORD.' }
    [pscustomobject]@{
        Profile = $Profile
        Computer = $local.winRmComputer
        Identity = $local.identity
        ManagementServer = [string]$server.env.SCOM_Scom__ManagementServer
        UserName = [string]$server.env.SCOM_USERNAME
        Password = $password
        Remote = [pscredential]::new($local.winRmUserPrincipal, (ConvertTo-SecureString $password -AsPlainText -Force))
    }
}

# OMSDK is the System Center Data Access Service. cshost is started again if a restart stops it.
function Invoke-LabService($Lab, [ValidateSet('Restart', 'Stop', 'Start')][string] $Operation) {
    Invoke-Command -ComputerName $Lab.Computer -Credential $Lab.Remote -Authentication Kerberos -ArgumentList $Operation -ScriptBlock {
        param($operation)
        $ErrorActionPreference = 'Stop'
        switch ($operation) {
            'Restart' { Restart-Service -Name OMSDK -Force }
            'Stop' { Stop-Service -Name OMSDK -Force }
            'Start' { Start-Service -Name OMSDK }
        }
        if ($operation -ne 'Stop') { Get-Service -Name cshost | Where-Object Status -ne 'Running' | Start-Service }
    }
}

function Get-LabServices($Lab) {
    $states = Invoke-Command -ComputerName $Lab.Computer -Credential $Lab.Remote -Authentication Kerberos -ScriptBlock {
        Get-Service -Name OMSDK, cshost | ForEach-Object { "$($_.Name)=$($_.Status)" }
    }
    @($states) -join ', '
}

# An independent SDK session in Windows PowerShell, through the repository's probe script.
function Wait-LabCanary($Lab, [int] $TimeoutSeconds = 240) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $probe = "& '$root/tools/scom/Invoke-ScomSdkProbe.ps1' -ManagementServer '$($Lab.ManagementServer)' -Probe { param(`$group) `$group.GetUserName() }"
    do {
        $start = [Diagnostics.ProcessStartInfo]::new("$env:WINDIR/System32/WindowsPowerShell/v1.0/powershell.exe")
        foreach ($argument in '-NoProfile', '-NonInteractive', '-Command', $probe) { $start.ArgumentList.Add($argument) }
        $start.UseShellExecute = $false
        $start.CreateNoWindow = $true
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        [void]$start.Environment.Remove('PSModulePath')
        $start.Environment['SCOM_USERNAME'] = $Lab.UserName
        $start.Environment['SCOM_PASSWORD'] = $Lab.Password
        $canary = [Diagnostics.Process]::Start($start)
        $out = $canary.StandardOutput.ReadToEndAsync()
        [void]$canary.StandardError.ReadToEndAsync()
        if (!$canary.WaitForExit(90000)) { $canary.Kill(); [void]$canary.WaitForExit(4000) }
        if ($canary.HasExited -and $canary.ExitCode -eq 0) {
            return [ordered]@{ ok = $true; seconds = [int]$clock.Elapsed.TotalSeconds; identity = $out.Result.Trim() }
        }
        Start-Sleep -Seconds 5
    } while ($clock.Elapsed.TotalSeconds -lt $TimeoutSeconds)
    [ordered]@{ ok = $false; seconds = [int]$clock.Elapsed.TotalSeconds }
}

function New-FrozenRuntimeManifest([string] $Runtime, [string] $Path) {
    $rows = foreach ($file in Get-ChildItem -LiteralPath $Runtime -File -Recurse) {
        [ordered]@{ path = [IO.Path]::GetRelativePath($Runtime, $file.FullName); sha256 = (Get-FileHash -LiteralPath $file.FullName).Hash }
    }
    ConvertTo-Json -InputObject @($rows) | Set-Content -LiteralPath $Path
}

function Assert-FrozenRuntime([string] $Runtime, [string] $Manifest) {
    $rows = @(Get-Content -LiteralPath $Manifest -Raw | ConvertFrom-Json)
    $files = @(Get-ChildItem -LiteralPath $Runtime -File -Recurse)
    if ($rows.Count -ne $files.Count) { throw 'The host differs from its frozen inventory.' }
    foreach ($file in $files) {
        $relative = [IO.Path]::GetRelativePath($Runtime, $file.FullName)
        $row = @($rows | Where-Object path -IEQ $relative)
        if ($row.Count -ne 1 -or (Get-FileHash -LiteralPath $file.FullName).Hash -cne $row[0].sha256) {
            throw "The frozen file $relative differs from its manifest."
        }
    }
}

$script:DisposeWorkerOutput = $null
function Start-DisposeWorker([Diagnostics.Process] $HostProcess, [string] $HostPath, [string] $Scratch, [string] $Point = 'PackTool') {
    $start = [Diagnostics.ProcessStartInfo]::new("$env:WINDIR/System32/WindowsPowerShell/v1.0/powershell.exe")
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    [void]$start.Environment.Remove('PSModulePath')
    foreach ($argument in @('-NoProfile', '-NonInteractive', '-STA', '-File', "$PSScriptRoot/Control-ConnectionRecoveryDebugger.ps1",
        '-HostProcessId', [string]$HostProcess.Id, '-HostPath', $HostPath, '-Scratch', $Scratch, '-Point', $Point)) {
        $start.ArgumentList.Add($argument)
    }
    $worker = [Diagnostics.Process]::Start($start)
    $script:DisposeWorkerOutput = @($worker.StandardOutput.ReadToEndAsync(), $worker.StandardError.ReadToEndAsync())
    $armed = [Diagnostics.Stopwatch]::StartNew()
    while (!(Test-Path -LiteralPath "$Scratch/armed.txt") -and !$worker.HasExited -and $armed.Elapsed.TotalSeconds -lt 40) {
        Start-Sleep -Milliseconds 100
    }
    if ($worker.HasExited -or !(Test-Path -LiteralPath "$Scratch/armed.txt")) { throw 'The debugger did not arm on the owned host.' }
    $worker
}

function Stop-DisposeWorker([Diagnostics.Process] $Worker, [string] $Scratch) {
    if (!$Worker.WaitForExit(15000)) { $Worker.Kill(); [void]$Worker.WaitForExit(4000) }
    if ($script:DisposeWorkerOutput) {
        if ($script:DisposeWorkerOutput[0].IsCompletedSuccessfully) { $script:DisposeWorkerOutput[0].Result | Set-Content -LiteralPath "$Scratch/debugger.stdout.txt" }
        if ($script:DisposeWorkerOutput[1].IsCompletedSuccessfully) { $script:DisposeWorkerOutput[1].Result | Set-Content -LiteralPath "$Scratch/debugger.stderr.txt" }
    }
    $ideLeft = $false
    if (Test-Path -LiteralPath "$Scratch/owned-ide.txt") {
        $ide = Get-Process -Id ([int](Get-Content -LiteralPath "$Scratch/owned-ide.txt" -Raw)) -ErrorAction SilentlyContinue
        if ($ide -and $ide.ProcessName -ceq 'devenv' -and $ide.StartTime -ge $Worker.StartTime.AddSeconds(-1)) {
            if (!$ide.WaitForExit(4000)) { $ide.Kill(); [void]$ide.WaitForExit(4000) }
            $ideLeft = !$ide.HasExited
        }
    }
    [ordered]@{ exitCode = $Worker.ExitCode; ideStillRunning = $ideLeft }
}
