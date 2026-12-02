#Requires -PSEdition Desktop
[CmdletBinding()]
param(
    [Parameter(Mandatory)][int] $HostProcessId,
    [Parameter(Mandatory)][string] $HostPath,
    [Parameter(Mandatory)][string] $Scratch,
    # Where the held group is disposed: the pack tool's entry (check 3), or, for the development
    # write check, an alert update's entry (before anything is sent) or its read-back (after Update).
    [ValidateSet('PackTool', 'UpdateEntry', 'UpdateReadBack')][string] $Point = 'PackTool'
)
$ErrorActionPreference = 'Stop'
$points = @{
    # In the Release build a breakpoint inside the Adapter's Find binds after its read, so a disposal
    # there fails nothing; the tool's entry is before any SDK read of the call.
    PackTool = @{
        function = 'CookdownCommunity.Scom.Mcp.Host.Tools.ManagementPackTools.FindManagementPacks'
        expression = '((System.IDisposable)((CookdownCommunity.Scom.Mcp.Adapter.Connection.AuthorisedScomConnection)this._connection)._connection.Group).Dispose()'
    }
    UpdateEntry = @{
        function = 'CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts.AlertOperations.UpdateAlert'
        expression = '((System.IDisposable)this.Connection.Group).Dispose()'
    }
    UpdateReadBack = @{
        function = 'CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts.AlertOperations.ReadBack'
        expression = '((System.IDisposable)this.Connection.Group).Dispose()'
    }
}
$chosen = $points[$Point]
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
$target = Get-Process -Id $HostProcessId
if ($target.Path -ine $HostPath -or (Split-Path -Leaf $HostPath) -cne 'cookdown-scom-mcp.exe' -or
    @(Get-Content -LiteralPath "$Scratch/owned-host.txt").Count -ne 1 -or (Get-Content -LiteralPath "$Scratch/owned-host.txt" -Raw).Trim() -cne [string]$HostProcessId -or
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
Add-Type -Path @("$root/tests/fixtures/lab/scripts/EffectiveMonitoringDebugger.cs", "$PSScriptRoot/ConnectionRecoveryDebugger.cs") -ReferencedAssemblies $interop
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
    [ConnectionRecoveryDebugger]::Arm($dte, $HostProcessId, $HostPath, $chosen.function)
    Set-Content -LiteralPath "$Scratch/armed.txt" -Value $HostProcessId

    $clock.Restart()
    while (!$target.HasExited -and [int](Invoke-DebuggerOperation { $dte.Debugger.CurrentMode }) -ne 2 -and
        $clock.Elapsed.TotalSeconds -lt 30) { Start-Sleep -Milliseconds 100 }
    if ($target.HasExited -or [int](Invoke-DebuggerOperation { $dte.Debugger.CurrentMode }) -ne 2) {
        throw "The owned host did not reach $($chosen.function)."
    }
    $frame = Invoke-DebuggerOperation { $dte.Debugger.CurrentStackFrame }
    if (!$frame -or $frame.FunctionName -notlike "*$($chosen.function.Split('.')[-2..-1] -join '.')*") { throw "Unexpected managed frame $($frame.FunctionName)." }
    # The public SDK disposal of the held connection's group (story 020's fault).
    $expression = $chosen.expression
    $disposal = Invoke-DebuggerOperation { $dte.Debugger.GetExpression($expression, $false, 3000) }
    if (!$disposal.IsValidValue) { throw 'The public SDK disposal expression did not evaluate.' }
    [ordered]@{
        hostPid=$HostProcessId; idePid=$ide.Id; ideStartedUtc=$ide.StartTime.ToUniversalTime().ToString('o')
        frame=$frame.FunctionName; expression=$expression; expressionEvaluated=$true; utc=[DateTime]::UtcNow.ToString('o')
    } | ConvertTo-Json -Compress | Set-Content -LiteralPath "$Scratch/disposed.json"
    Invoke-DebuggerOperation { $dte.Debugger.Go($false) }
    Set-Content -LiteralPath "$Scratch/resumed.txt" -Value $HostProcessId
    Invoke-DebuggerOperation { $dte.Debugger.DetachAll() }
} finally {
    if ($dte) { Invoke-DebuggerOperation { $dte.Quit() } }
    $ide.Dispose()
}
