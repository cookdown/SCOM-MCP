#Requires -Version 7.5
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $Profile,
    [Parameter(Mandatory)][string] $FrozenManifest,
    [Parameter(Mandatory)][string] $Scratch
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
. "$root/tests/ScomMcpLabProfile.ps1"
if (Test-Path -LiteralPath $Scratch) { throw 'Choose a fresh fixture scratch folder.' }
[void](New-Item -ItemType Directory -Path $Scratch)
$start = New-ScomMcpLabProcessStartInfo $Profile
$runtime = Split-Path -Parent $start.FileName
$manifest = @(Get-Content -LiteralPath $FrozenManifest -Raw | ConvertFrom-Json)
$files = @(Get-ChildItem -LiteralPath $runtime -File -Recurse)
if ($manifest.Count -ne $files.Count) { throw 'The fixture host differs from its frozen inventory.' }
foreach ($file in $files) {
    $relative = [IO.Path]::GetRelativePath($runtime, $file.FullName)
    $row = @($manifest | Where-Object path -IEQ $relative)
    if ($row.Count -ne 1 -or (Get-FileHash -LiteralPath $file.FullName).Hash -cne $row[0].sha256) {
        throw "The frozen file $relative differs from its manifest."
    }
}

$start.RedirectStandardInput = $true
$start.RedirectStandardOutput = $true
$start.RedirectStandardError = $true
$encoding = [Text.UTF8Encoding]::new($false)
$start.StandardInputEncoding = $encoding
$clientInput = [IO.StreamReader]::new([Console]::OpenStandardInput(), $encoding)
$process = [Diagnostics.Process]::Start($start)
$worker = $null
$workerOut = $workerErr = $null
try {
    Set-Content -LiteralPath "$Scratch/owned-host.txt" -Value $process.Id
    $relay = [Threading.Tasks.Task[]]@(
        $process.StandardOutput.BaseStream.CopyToAsync([Console]::OpenStandardOutput()),
        $process.StandardError.BaseStream.CopyToAsync([Console]::OpenStandardError())
    )
    $hostExit = $process.WaitForExitAsync()
    $deadline = [Threading.Tasks.Task]::Delay(120000)
    while (!$hostExit.IsCompleted) {
        $read = $clientInput.ReadLineAsync()
        $ready = [Threading.Tasks.Task]::WhenAny([Threading.Tasks.Task[]]@($read, $hostExit, $deadline)).GetAwaiter().GetResult()
        if ($ready -eq $hostExit) { break }
        if ($ready -eq $deadline) { throw 'The dedicated fixture launcher exceeded its time bound.' }
        if ($worker -and $worker.HasExited -and $worker.ExitCode -ne 0) { throw 'The owned debugger worker failed.' }
        $line = $read.GetAwaiter().GetResult()
        if ($null -eq $line) { $process.StandardInput.Close(); break }
        $request = $line | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        if ($request.method -ceq 'tools/call') {
            if ($worker -or $request.params.name -cne 'scom_get_management_group_status' -or $request.params.arguments.Count) {
                throw 'The dedicated fixture profile accepts one unfiltered management group status call.'
            }
            $workerStart = [Diagnostics.ProcessStartInfo]::new("$env:WINDIR/System32/WindowsPowerShell/v1.0/powershell.exe")
            $workerStart.UseShellExecute = $false
            $workerStart.CreateNoWindow = $true
            $workerStart.RedirectStandardOutput = $true
            $workerStart.RedirectStandardError = $true
            [void]$workerStart.Environment.Remove('PSModulePath')
            foreach ($argument in @('-NoProfile','-NonInteractive','-STA','-File',"$PSScriptRoot/Control-ManagementGroupStatusDebugger.ps1",
                '-HostProcessId',[string]$process.Id,'-HostPath',$start.FileName,'-Scratch',$Scratch)) {
                $workerStart.ArgumentList.Add($argument)
            }
            $worker = [Diagnostics.Process]::Start($workerStart)
            $workerOut = $worker.StandardOutput.ReadToEndAsync()
            $workerErr = $worker.StandardError.ReadToEndAsync()
            [ordered]@{
                hostPid=$process.Id; hostStartedUtc=$process.StartTime.ToUniversalTime().ToString('o')
                workerPid=$worker.Id; workerStartedUtc=$worker.StartTime.ToUniversalTime().ToString('o')
                exeSha256=($manifest | Where-Object path -CEQ 'cookdown-scom-mcp.exe').sha256
                adapterSha256=($manifest | Where-Object path -CEQ 'CookdownCommunity.Scom.Mcp.Adapter.dll').sha256
                symbolSha256=($manifest | Where-Object path -CEQ 'CookdownCommunity.Scom.Mcp.Adapter.pdb').sha256
            } | ConvertTo-Json -Compress | Set-Content -LiteralPath "$Scratch/launch.json"
            $armed = [Diagnostics.Stopwatch]::StartNew()
            while (!(Test-Path -LiteralPath "$Scratch/armed.txt") -and !$worker.HasExited -and $armed.Elapsed.TotalSeconds -lt 25) {
                Start-Sleep -Milliseconds 100
            }
            if ($worker.HasExited -or !(Test-Path -LiteralPath "$Scratch/armed.txt")) { throw 'The debugger did not arm on the owned host.' }
        }
        $process.StandardInput.WriteLine($line)
    }
    if (!$process.WaitForExit(3000)) { $process.Kill(); [void]$process.WaitForExit(4000) }
    [void][Threading.Tasks.Task]::WaitAll($relay, 4000)
} finally {
    if (!$process.HasExited) { $process.Kill(); [void]$process.WaitForExit(4000) }
    if ($worker) {
        if (!$worker.WaitForExit(4000)) { $worker.Kill(); [void]$worker.WaitForExit(4000) }
        if ($workerOut.IsCompletedSuccessfully) { $workerOut.Result | Set-Content -LiteralPath "$Scratch/debugger.stdout.txt" }
        if ($workerErr.IsCompletedSuccessfully) { $workerErr.Result | Set-Content -LiteralPath "$Scratch/debugger.stderr.txt" }
        if (Test-Path -LiteralPath "$Scratch/owned-ide.txt") {
            $ideId = [int](Get-Content -LiteralPath "$Scratch/owned-ide.txt" -Raw)
            $ownedIde = Get-Process -Id $ideId -ErrorAction SilentlyContinue
            if ($ownedIde -and $ownedIde.ProcessName -ceq 'devenv' -and $ownedIde.StartTime -ge $worker.StartTime.AddSeconds(-1)) {
                if (!$ownedIde.WaitForExit(4000)) { $ownedIde.Kill(); [void]$ownedIde.WaitForExit(4000) }
            }
        }
        $worker.Dispose()
    }
    $process.Dispose()
}
