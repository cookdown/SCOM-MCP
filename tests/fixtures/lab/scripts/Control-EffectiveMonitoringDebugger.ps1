#Requires -PSEdition Desktop
[CmdletBinding()]
param(
    [Parameter(Mandatory)][int] $HostProcessId,
    [Parameter(Mandatory)][string] $HostPath,
    [Parameter(Mandatory)][string] $Scratch,
    [Parameter(Mandatory)][int] $BreakpointHits,
    [Parameter(Mandatory)][guid] $ExpectedWorkflowId,
    [Parameter(Mandatory)][int] $BudgetMs
)
$ErrorActionPreference = 'Stop'
function Invoke-DteOperation([scriptblock] $Operation) {
    for ($attempt = 1; $attempt -le 8; $attempt++) {
        try { return (& $Operation) }
        catch {
            $cause = $_.Exception.GetBaseException()
            # Visual Studio can reject automation while changing between running and break mode.
            if ($cause.HResult -notin -2147418111,-2147417846 -or $attempt -eq 8) { throw }
            Start-Sleep -Milliseconds 150
        }
    }
}

$target = Get-Process -Id $HostProcessId
if ($target.Path -ine $HostPath -or [IO.Path]::GetFileName($HostPath) -ine 'cookdown-scom-mcp.exe' -or
    ([DateTime]::UtcNow - $target.StartTime.ToUniversalTime()).TotalSeconds -gt 120) {
    throw 'The supplied PID does not identify the newly launched owned MCP host.'
}
# The caller records its exact child PID before launching this worker. Verify before opening the IDE.
if ((Get-Content -LiteralPath "$Scratch/owned-host.txt" -Raw).Trim() -cne [string]$HostProcessId) {
    throw 'Missing owned host lineage.'
}
$finder = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$installation = & $finder -latest -products Microsoft.VisualStudio.Product.Community Microsoft.VisualStudio.Product.Professional Microsoft.VisualStudio.Product.Enterprise -requires Microsoft.VisualStudio.Component.CoreEditor -property installationPath | Select-Object -First 1
if (!$installation) { throw 'An installed Visual Studio desktop IDE is required.' }
$ideExe = Join-Path $installation 'Common7/IDE/devenv.exe'
$interop = Join-Path $installation 'Common7/IDE/PublicAssemblies/Microsoft.VisualStudio.Interop.dll'
[void][Reflection.Assembly]::LoadFrom($interop)
Add-Type -Path "$PSScriptRoot/EffectiveMonitoringDebugger.cs" -ReferencedAssemblies $interop
$ide = Start-Process -FilePath $ideExe -WindowStyle Hidden -PassThru
Set-Content -LiteralPath "$Scratch/owned-ide.txt" -Value $ide.Id
$dte = $null
try {
    $watch = [Diagnostics.Stopwatch]::StartNew()
    while (!$dte -and !$ide.HasExited -and $watch.Elapsed.TotalSeconds -lt 15) {
        $dte = [EffectiveMonitoringDebugger]::FindDte($ide.Id, (Get-Item -LiteralPath $ideExe).VersionInfo.FileMajorPart)
        if (!$dte) { Start-Sleep -Milliseconds 150 }
    }
    if (!$dte -or $target.HasExited) { throw 'The dedicated debugger could not be opened.' }
    Invoke-DteOperation { $dte.SuppressUI = $true }
    Invoke-DteOperation { $dte.MainWindow.Visible = $false }
    [EffectiveMonitoringDebugger]::Attach($dte, $HostProcessId, $HostPath, $BreakpointHits)
    Set-Content -LiteralPath "$Scratch/armed.txt" -Value $HostProcessId

    $watch.Restart()
    while (!$target.HasExited -and [int](Invoke-DteOperation { $dte.Debugger.CurrentMode }) -ne 2 -and $watch.Elapsed.TotalSeconds -lt 20) { Start-Sleep -Milliseconds 100 }
    if ($target.HasExited -or [int](Invoke-DteOperation { $dte.Debugger.CurrentMode }) -ne 2) { throw 'The frozen host did not reach the qualified breakpoint.' }
    $frame = Invoke-DteOperation { $dte.Debugger.CurrentStackFrame }
    if (!$frame -or $frame.FunctionName -notlike '*ObjectOperations.ProjectResultantEnabled*') { throw 'Unexpected managed breakpoint frame.' }
    # Evaluate only the ID of the current copied candidate. This reads an immutable value.
    $expression = Invoke-DteOperation { $dte.Debugger.GetExpression('workflow.Id.ToString()', $false, 1000) }
    if (!$expression.IsValidValue -or [guid]($expression.Value.Trim('"')) -ne $ExpectedWorkflowId) {
        throw 'The breakpoint did not bind the exact qualified workflow row.'
    }
    $frameName = $frame.FunctionName
    $hold = [Diagnostics.Stopwatch]::StartNew()
    Start-Sleep -Milliseconds ($BudgetMs + 1000)
    $heldMs = $hold.ElapsedMilliseconds
    [ordered]@{
        hostPid = $HostProcessId; idePid = $ide.Id; breakpointHits = $BreakpointHits; heldMs = $heldMs
        workflow = $ExpectedWorkflowId.ToString('D'); frame = $frameName
        ideStartedUtc = $ide.StartTime.ToUniversalTime().ToString('o')
    } | ConvertTo-Json -Compress | Set-Content -LiteralPath "$Scratch/before-resume.json"
    Invoke-DteOperation { $dte.Debugger.Go($false) }
    Invoke-DteOperation { $dte.Debugger.DetachAll() }
}
finally {
    if ($dte) { Invoke-DteOperation { $dte.Quit() } }
    $ide.Dispose()
}
