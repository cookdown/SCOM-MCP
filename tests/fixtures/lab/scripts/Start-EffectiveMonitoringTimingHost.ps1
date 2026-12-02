#Requires -Version 7.5
[CmdletBinding()]
param([Parameter(Mandatory)][string] $Profile, [Parameter(Mandatory)][string] $FixturePath,
      [Parameter(Mandatory)][string] $FrozenManifest)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
. "$root/tests/ScomMcpLabProfile.ps1"
$receipt = $env:SCOM_EFFECTIVE_MONITORING_TIMING_RECEIPT
if (!$receipt -or (Test-Path -LiteralPath $receipt)) { throw 'Provide a fresh local timing receipt path.' }
$scratch = $receipt + '.work'
if (Test-Path -LiteralPath $scratch) { throw 'The timing scratch directory already exists.' }
[void](New-Item -ItemType Directory -Path $scratch)
$fixture = Get-Content -LiteralPath $FixturePath -Raw | ConvertFrom-Json -AsHashtable -DateKind String
if (!$fixture.qualified -or $fixture.profile -cne $Profile -or !$fixture.boundaryProjection.tail) { throw 'The timing fixture is incomplete.' }
$start = New-ScomMcpLabProcessStartInfo $Profile
$runtime = Split-Path -Parent $start.FileName
$manifest = @(Get-Content -LiteralPath $FrozenManifest -Raw | ConvertFrom-Json)
$files = @(Get-ChildItem -LiteralPath $runtime -File -Recurse)
if ($files.Count -ne $manifest.Count) { throw 'The host files differ from the frozen inventory.' }
foreach ($file in $files) {
    $relative = [IO.Path]::GetRelativePath($runtime, $file.FullName)
    $entry = @($manifest | Where-Object { $_.path -ieq $relative })
    if ($entry.Count -ne 1 -or (Get-FileHash -LiteralPath $file.FullName).Hash -cne $entry[0].sha256) {
        throw 'A frozen host file differs from its manifest.'
    }
}
$hostHash = (Get-FileHash -LiteralPath $start.FileName).Hash
$adapterHash = (Get-FileHash -LiteralPath (Join-Path $runtime 'CookdownCommunity.Scom.Mcp.Adapter.dll')).Hash
$symbolHash = (Get-FileHash -LiteralPath (Join-Path $runtime 'CookdownCommunity.Scom.Mcp.Adapter.pdb')).Hash

$start.RedirectStandardInput = $true
$start.RedirectStandardOutput = $true
$start.RedirectStandardError = $true
$encoding = [Text.UTF8Encoding]::new($false)
$start.StandardInputEncoding = $encoding
$clientInput = [IO.StreamReader]::new([Console]::OpenStandardInput(), $encoding)
$process = [Diagnostics.Process]::Start($start)
$worker = $null
try {
    Set-Content -LiteralPath "$scratch/owned-host.txt" -Value $process.Id
    $relay = [Threading.Tasks.Task[]]@(
        $process.StandardOutput.BaseStream.CopyToAsync([Console]::OpenStandardOutput()),
        $process.StandardError.BaseStream.CopyToAsync([Console]::OpenStandardError())
    )
    $hostExit = $process.WaitForExitAsync()
    $deadline = [Threading.Tasks.Task]::Delay(120000)
    while (!$hostExit.IsCompleted) {
        $read = $clientInput.ReadLineAsync()
        $pending = [Threading.Tasks.Task[]]@($read, $hostExit, $deadline)
        if ($worker) { $pending += $worker.WaitForExitAsync() }
        $ready = [Threading.Tasks.Task]::WhenAny($pending).GetAwaiter().GetResult()
        if ($ready -eq $hostExit) { break }
        if ($ready -eq $deadline) { throw 'The dedicated timing launcher exceeded its runtime bound.' }
        if ($ready -ne $read) {
            if ($worker.ExitCode -ne 0) { throw 'The owned debugger worker failed. See ignored timing scratch logs.' }
            $ready = [Threading.Tasks.Task]::WhenAny([Threading.Tasks.Task[]]@($read, $hostExit, $deadline)).GetAwaiter().GetResult()
            if ($ready -eq $hostExit) { break }
            if ($ready -eq $deadline) { throw 'The dedicated timing launcher exceeded its runtime bound.' }
        }

        $line = $read.GetAwaiter().GetResult()
        if ($null -eq $line) { $process.StandardInput.Close(); break }
        $request = $line | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        if ($request.method -ceq 'tools/call') {
            if ($worker -or $request.params.name -cne 'scom_get_object_effective_monitoring' -or
                $request.params.arguments.objectId -cne $fixture.health.object.id -or $request.params.arguments.limit -ne 200) {
                throw 'Unexpected call on the dedicated timing profile.'
            }
            $workerStart = [Diagnostics.ProcessStartInfo]::new("$env:WINDIR/System32/WindowsPowerShell/v1.0/powershell.exe")
            $workerStart.UseShellExecute = $false
            $workerStart.CreateNoWindow = $true
            $workerStart.RedirectStandardOutput = $true
            $workerStart.RedirectStandardError = $true
            foreach($argument in @('-NoProfile','-NonInteractive','-STA','-File',"$PSScriptRoot/Control-EffectiveMonitoringDebugger.ps1",
                '-HostProcessId',[string]$process.Id,'-HostPath',$start.FileName,'-Scratch',$scratch,
                '-BreakpointHits',[string]$fixture.boundaryProjection.immediatelyPreceding.ordinal,
                '-ExpectedWorkflowId',[string]$fixture.boundaryProjection.immediatelyPreceding.id,
                '-BudgetMs',[string]$fixture.normalHealthTrace.budgetMs)) { $workerStart.ArgumentList.Add($argument) }
            $worker = [Diagnostics.Process]::Start($workerStart)
            [ordered]@{
                profile=$Profile; hostSha256=$hostHash; adapterSha256=$adapterHash; symbolSha256=$symbolHash
                launchedHost=$process.Id; hostStartedUtc=$process.StartTime.ToUniversalTime().ToString('o')
                workerPid=$worker.Id; workerStartedUtc=$worker.StartTime.ToUniversalTime().ToString('o')
            } | ConvertTo-Json -Compress | Set-Content -LiteralPath "$scratch/launch.json"
            $workerOut = $worker.StandardOutput.ReadToEndAsync()
            $workerErr = $worker.StandardError.ReadToEndAsync()
            $armed = [Diagnostics.Stopwatch]::StartNew()
            while (!(Test-Path -LiteralPath "$scratch/armed.txt") -and !$worker.HasExited -and $armed.Elapsed.TotalSeconds -lt 25) {
                Start-Sleep -Milliseconds 100
            }
            if ($worker.HasExited -or !(Test-Path -LiteralPath "$scratch/armed.txt")) { throw 'The debugger did not arm on the owned MCP host.' }
        }
        # Forward initialization normally. The first data-bearing call waits until its owned debugger is armed.
        $process.StandardInput.WriteLine($line)
    }

    if (!$process.WaitForExit(3000)) { $process.Kill(); [void]$process.WaitForExit(4000) }
} finally {
    if (!$process.HasExited) { $process.Kill() }
    if ($worker) {
        if (!$worker.HasExited) { $worker.Kill() }
        [void]$worker.WaitForExit(4000)
        if ($workerOut.IsCompletedSuccessfully) { $workerOut.Result | Set-Content -LiteralPath "$scratch/debugger.stdout.txt" }
        if ($workerErr.IsCompletedSuccessfully) { $workerErr.Result | Set-Content -LiteralPath "$scratch/debugger.stderr.txt" }
        if (Test-Path -LiteralPath "$scratch/owned-ide.txt") {
            $idePid = [int](Get-Content -LiteralPath "$scratch/owned-ide.txt" -Raw)
            $ownedIde = Get-Process -Id $idePid -ErrorAction SilentlyContinue
            if ($ownedIde -and $ownedIde.ProcessName -eq 'devenv' -and $ownedIde.StartTime -ge $worker.StartTime.AddSeconds(-1)) {
                if (!$ownedIde.WaitForExit(4000)) { $ownedIde.Kill(); [void]$ownedIde.WaitForExit(4000) }
            }
        }
        $worker.Dispose()
    }
    $process.Dispose()
}
