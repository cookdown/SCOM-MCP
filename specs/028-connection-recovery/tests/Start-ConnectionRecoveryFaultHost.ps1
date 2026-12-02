#Requires -Version 7.5
<#
.SYNOPSIS
    The MCP command of a story 028 check: launches the frozen Release host, relays MCP lines, and
    makes the named connection fault just before forwarding the chosen tools/call.
.DESCRIPTION
    Restart: restarts OMSDK over WinRM and forwards the call at once, while the service is still
    starting; before the next call it waits for an independent SDK canary.
    Stop: stops OMSDK and forwards the call; before the next call it starts OMSDK and waits for the canary.
    Dispose: arms story 020's debugger approach to dispose the host's SDK group inside
    ManagementPackOperations.Find, then forwards the call.
    It writes fault.json, calls.json (request and response times by JSON-RPC id) and host.stderr.txt
    (the server's stderr lines with their UTC time) to the scratch folder. Its finally block always
    starts OMSDK and stops any IDE it started when it gets to run; the check repeats the handback,
    because Claude Code can end the relay first.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $Profile,
    [Parameter(Mandatory)][string] $FrozenManifest,
    [Parameter(Mandatory)][string] $Scratch,
    # DisposeAtUpdate and DisposeAtReadBack serve the development write check (tests/dev): the group
    # is disposed at an alert update's entry, or at its read-back after Update was sent.
    [Parameter(Mandatory)][ValidateSet('Restart', 'Stop', 'Dispose', 'DisposeAtUpdate', 'DisposeAtReadBack')][string] $Fault,
    [Parameter(Mandatory)][ValidateRange(1, 10)][int] $FaultBefore,
    [string] $HostExecutable,
    [string] $ExpectedSha256,
    [switch] $EnableWrites,
    [switch] $DisableDataWarehouse
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/ConnectionRecoveryLab.ps1"
if (!(Test-Path -LiteralPath $Scratch)) { [void](New-Item -ItemType Directory -Path $Scratch) }
$lab = Get-ConnectionRecoveryLab $Profile
$start = New-ScomMcpLabProcessStartInfo $Profile $HostExecutable $ExpectedSha256 `
    -EnableWrites:$EnableWrites -DisableDataWarehouse:$DisableDataWarehouse
if ($Fault -like 'DisposeAt*' -and -not (Test-ScomMcpLabWritesEnabled @($start.ArgumentList))) {
    throw 'The alert-update recovery fault requires explicit write opt-in.'
}
Assert-FrozenRuntime (Split-Path -Parent $start.FileName) $FrozenManifest

$start.RedirectStandardInput = $true
$start.RedirectStandardOutput = $true
$start.RedirectStandardError = $true
$encoding = [Text.UTF8Encoding]::new($false)
$start.StandardInputEncoding = $encoding
$start.StandardOutputEncoding = $encoding
$start.StandardErrorEncoding = $encoding
$clientInput = [IO.StreamReader]::new([Console]::OpenStandardInput(), $encoding)
$clientOutput = [IO.StreamWriter]::new([Console]::OpenStandardOutput(), $encoding)
$clientOutput.AutoFlush = $true
$clientError = [IO.StreamWriter]::new([Console]::OpenStandardError(), $encoding)
$clientError.AutoFlush = $true
$calls = [ordered]@{}
$faultRecord = [ordered]@{ method = $Fault; beforeCall = $FaultBefore }
$errorLog = [IO.StreamWriter]::new("$Scratch/host.stderr.txt", $false, $encoding)
$errorLog.AutoFlush = $true
# Claude Code ends this relay without running its finally block, so the records are saved as they change.
function Save-Records {
    $faultRecord | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath "$Scratch/fault.json"
    ConvertTo-Json -InputObject @($calls.Values) -Depth 4 | Set-Content -LiteralPath "$Scratch/calls.json"
}
$process = [Diagnostics.Process]::Start($start)
$worker = $null
try {
    # One line per server process started, so a check can tell that only one ran.
    Add-Content -LiteralPath "$Scratch/owned-host.txt" -Value $process.Id
    $deadline = [Threading.Tasks.Task]::Delay(280000)
    $pendingIn = $clientInput.ReadLineAsync()
    $pendingOut = $process.StandardOutput.ReadLineAsync()
    $pendingErr = $process.StandardError.ReadLineAsync()
    $index = 0
    while ($pendingOut -or $pendingErr) {
        $waiting = [Threading.Tasks.Task[]]@(@($pendingIn, $pendingOut, $pendingErr, $deadline) | Where-Object { $_ })
        $ready = [Threading.Tasks.Task]::WhenAny($waiting).GetAwaiter().GetResult()
        if ($ready -eq $deadline) { throw 'The fault host exceeded its time bound.' }

        if ($ready -eq $pendingOut) {
            $out = $pendingOut.GetAwaiter().GetResult()
            if ($null -eq $out) { $pendingOut = $null; continue }
            $clientOutput.WriteLine($out)
            try {
                $message = $out | ConvertFrom-Json -AsHashtable -ErrorAction Stop
                if ($null -ne $message.id -and $calls.Contains([string]$message.id)) {
                    $calls[[string]$message.id].respondedUtc = [DateTime]::UtcNow.ToString('o')
                    Save-Records
                }
            } catch { }
            $pendingOut = $process.StandardOutput.ReadLineAsync()
            continue
        }

        if ($ready -eq $pendingErr) {
            $err = $pendingErr.GetAwaiter().GetResult()
            if ($null -eq $err) { $pendingErr = $null; continue }
            $clientError.WriteLine($err)
            $errorLog.WriteLine([DateTime]::UtcNow.ToString('o') + ' ' + $err)
            $pendingErr = $process.StandardError.ReadLineAsync()
            continue
        }

        $line = $pendingIn.GetAwaiter().GetResult()
        if ($null -eq $line) { $process.StandardInput.Close(); $pendingIn = $null; continue }
        $request = $line | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        if ($request.method -ceq 'tools/call') {
            $index++
            $allowed = if ($Fault -like 'DisposeAt*') { 'scom_test_connection', 'scom_update_alert' } else { 'scom_test_connection', 'scom_find_management_packs' }
            if ($request.params.name -cnotin $allowed) {
                throw "The fault profile accepts only $($allowed -join ' and ')."
            }
            if ($index -eq $FaultBefore + 1 -and $Fault -notlike 'Dispose*') {
                if ($Fault -eq 'Stop') {
                    Invoke-LabService $lab Start
                    $faultRecord.startedUtc = [DateTime]::UtcNow.ToString('o')
                }
                $faultRecord.canary = Wait-LabCanary $lab
                $faultRecord.servicesBeforeNextCall = Get-LabServices $lab
            }
            if ($index -eq $FaultBefore) {
                $faultRecord.atUtc = [DateTime]::UtcNow.ToString('o')
                switch ($Fault) {
                    'Restart' { Invoke-LabService $lab Restart }
                    'Stop' { Invoke-LabService $lab Stop }
                    { $_ -like 'Dispose*' } {
                        $point = @{ Dispose = 'PackTool'; DisposeAtUpdate = 'UpdateEntry'; DisposeAtReadBack = 'UpdateReadBack' }[$Fault]
                        $worker = Start-DisposeWorker $process $start.FileName $Scratch $point
                        $faultRecord.debuggerPid = $worker.Id
                        $faultRecord.point = $point
                    }
                }
                $faultRecord.servicesAtFault = Get-LabServices $lab
                $faultRecord.faultReadyUtc = [DateTime]::UtcNow.ToString('o')
            }
            $calls[[string]$request.id] = [ordered]@{
                index = $index; tool = $request.params.name; requestedUtc = [DateTime]::UtcNow.ToString('o'); respondedUtc = $null
            }
            Save-Records
        }
        $process.StandardInput.WriteLine($line)
        $pendingIn = $clientInput.ReadLineAsync()
    }
    if (!$process.WaitForExit(3000)) { $process.Kill(); [void]$process.WaitForExit(4000) }
} finally {
    if (!$process.HasExited) { $process.Kill(); [void]$process.WaitForExit(4000) }
    if ($worker) { $faultRecord.debugger = Stop-DisposeWorker $worker $Scratch }
    # Handback: the service always ends running, and an independent connect succeeds.
    try {
        Invoke-LabService $lab Start
        $faultRecord.handback = [ordered]@{ services = Get-LabServices $lab; canary = Wait-LabCanary $lab }
    } catch {
        $faultRecord.handback = [ordered]@{ error = $_.Exception.Message }
    }
    Save-Records
    $errorLog.Dispose()
    $process.Dispose()
}
