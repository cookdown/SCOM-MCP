#Requires -PSEdition Desktop
[CmdletBinding()]
param(
    [Parameter(Mandatory)][int] $HostProcessId,
    [Parameter(Mandatory)][string] $HostPath,
    [Parameter(Mandatory)][string] $Scratch
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
$target = Get-Process -Id $HostProcessId
if ($target.Path -ine $HostPath -or (Split-Path -Leaf $HostPath) -cne 'cookdown-scom-mcp.exe' -or
    (Get-Content -LiteralPath "$Scratch/owned-host.txt" -Raw).Trim() -cne [string]$HostProcessId -or
    ([DateTime]::UtcNow - $target.StartTime.ToUniversalTime()).TotalSeconds -gt 120) {
    throw 'The PID does not identify the newly launched owned MCP process.'
}

function Invoke-DebuggerOperation([scriptblock] $Operation) {
    for ($attempt = 1; $attempt -le 8; $attempt++) {
        try { return (& $Operation) }
        catch {
            if ($_.Exception.GetBaseException().HResult -notin -2147418111,-2147417846 -or $attempt -eq 8) { throw }
            Start-Sleep -Milliseconds 150
        }
    }
}

$finder = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$installation = & $finder -latest -products Microsoft.VisualStudio.Product.Community Microsoft.VisualStudio.Product.Professional Microsoft.VisualStudio.Product.Enterprise -requires Microsoft.VisualStudio.Component.CoreEditor -property installationPath | Select-Object -First 1
if (!$installation) { throw 'An installed Visual Studio IDE is required.' }
$idePath = Join-Path $installation 'Common7/IDE/devenv.exe'
$interop = Join-Path $installation 'Common7/IDE/PublicAssemblies/Microsoft.VisualStudio.Interop.dll'
[void][Reflection.Assembly]::LoadFrom($interop)
Add-Type -Path @("$root/tests/fixtures/lab/scripts/EffectiveMonitoringDebugger.cs", "$PSScriptRoot/ManagementGroupStatusDebugger.cs") -ReferencedAssemblies $interop
$ide = Start-Process -FilePath $idePath -WindowStyle Hidden -PassThru
Set-Content -LiteralPath "$Scratch/owned-ide.txt" -Value $ide.Id
$dte = $null
try {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while (!$dte -and !$ide.HasExited -and $clock.Elapsed.TotalSeconds -lt 15) {
        $dte = [EffectiveMonitoringDebugger]::FindDte($ide.Id, (Get-Item -LiteralPath $idePath).VersionInfo.FileMajorPart)
        if (!$dte) { Start-Sleep -Milliseconds 150 }
    }
    if (!$dte -or $target.HasExited) { throw 'Could not open the dedicated fixture debugger.' }
    Invoke-DebuggerOperation { $dte.SuppressUI = $true }
    Invoke-DebuggerOperation { $dte.MainWindow.Visible = $false }
    [ManagementGroupStatusDebugger]::Arm($dte, $HostProcessId, $HostPath)
    Set-Content -LiteralPath "$Scratch/armed.txt" -Value $HostProcessId

    $clock.Restart()
    while (!$target.HasExited -and [int](Invoke-DebuggerOperation { $dte.Debugger.CurrentMode }) -ne 2 -and
        $clock.Elapsed.TotalSeconds -lt 20) { Start-Sleep -Milliseconds 100 }
    if ($target.HasExited -or [int](Invoke-DebuggerOperation { $dte.Debugger.CurrentMode }) -ne 2) {
        throw 'The owned host did not reach the Agent reader boundary.'
    }
    $frame = Invoke-DebuggerOperation { $dte.Debugger.CurrentStackFrame }
    if (!$frame -or $frame.FunctionName -notlike '*ManagementGroupStatusOperations.FindClass*') { throw 'Unexpected managed frame.' }
    $class = Invoke-DebuggerOperation { $dte.Debugger.GetExpression('name', $false, 1000) }
    if (!$class.IsValidValue -or $class.Value.Trim('"') -cne 'Microsoft.SystemCenter.Agent') {
        throw 'The breakpoint did not reach Agent class resolution.'
    }
    # Story 028: a disposed group is now a lost connection that the next read heals, so the fault is a
    # failed Agent read on a healthy connection instead: the Agent class lookup is given a name that no
    # class has, so FindClass's Single() throws. The Release build can assign neither ReadAgents' agentClass
    # nor FindClass's name (2026-11-24), so this throws below and the check is blocked pending a fault.
    $expression = 'name = "Microsoft.SystemCenter.Agent.Story028Missing"'
    $disposal = Invoke-DebuggerOperation { $dte.Debugger.GetExpression($expression, $false, 3000) }
    $renamed = Invoke-DebuggerOperation { $dte.Debugger.GetExpression('name', $false, 1000) }
    if (!$disposal.IsValidValue -or !$renamed.IsValidValue -or $renamed.Value.Trim('"') -cne 'Microsoft.SystemCenter.Agent.Story028Missing') {
        throw 'The debugger could not change the Agent class name in the Release build.'
    }
    [ordered]@{
        hostPid=$HostProcessId; idePid=$ide.Id; ideStartedUtc=$ide.StartTime.ToUniversalTime().ToString('o')
        frame=$frame.FunctionName; agentClass=$class.Value.Trim('"'); boundary='at Agent class resolution'
        expression=$expression; expressionEvaluated=$true; utc=[DateTime]::UtcNow.ToString('o')
    } | ConvertTo-Json -Compress | Set-Content -LiteralPath "$Scratch/disposed.json"
    Invoke-DebuggerOperation { $dte.Debugger.Go($false) }
    Set-Content -LiteralPath "$Scratch/resumed.txt" -Value $HostProcessId
    Invoke-DebuggerOperation { $dte.Debugger.DetachAll() }
} finally {
    if ($dte) { Invoke-DebuggerOperation { $dte.Quit() } }
    $ide.Dispose()
}
