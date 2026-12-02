#Requires -Version 7.5
param(
    [Parameter(Mandatory)][string] $Profile,
    [Parameter(Mandatory)][string] $FrozenManifest,
    [Parameter(Mandatory)][string] $ExpectedFailureReason,
    [string] $FixturePath,
    [string] $ResultPath
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/ManagementGroupStatusCheck.ps1"
$FrozenManifest = (Resolve-Path -LiteralPath $FrozenManifest).Path
$faultProfile = 'management-group-status-fault-' + [guid]::NewGuid().ToString('N')
$faultConfig = "$root/.claude/scom-$faultProfile.json"
$scratch = "$root/tests/.out/$faultProfile"
$config = @{
    mcpServers = @{ scom = @{
        command = (Get-Process -Id $PID).Path
        args = @('-NoProfile','-NonInteractive','-File',"$PSScriptRoot/Start-ManagementGroupStatusFaultHost.ps1",
            '-Profile',$Profile,'-FrozenManifest',$FrozenManifest,'-Scratch',$scratch)
    } }
}
try {
    [IO.File]::WriteAllText($faultConfig, ($config | ConvertTo-Json -Depth 6))
    $trace = Invoke-ManagementGroupStatusCheck $faultProfile 'Unavailable'
} finally {
    Remove-Item -LiteralPath $faultConfig -ErrorAction SilentlyContinue
}
$launch = Get-Content -LiteralPath "$scratch/launch.json" -Raw | ConvertFrom-Json -AsHashtable -DateKind String
$disposal = Get-Content -LiteralPath "$scratch/disposed.json" -Raw | ConvertFrom-Json -AsHashtable -DateKind String
if ($launch.hostPid -ne $disposal.hostPid -or $launch.exeSha256 -cne $hostSha256 -or
    $launch.adapterSha256 -cne (Get-FileHash -LiteralPath "$runtime/CookdownCommunity.Scom.Mcp.Adapter.dll").Hash -or
    $launch.symbolSha256 -cne (Get-FileHash -LiteralPath "$runtime/CookdownCommunity.Scom.Mcp.Adapter.pdb").Hash -or
    $disposal.expressionEvaluated -ne $true -or $disposal.agentClass -cne 'Microsoft.SystemCenter.Agent' -or
    $disposal.boundary -cne 'at Agent class resolution' -or
    (Get-Content -LiteralPath "$scratch/resumed.txt" -Raw).Trim() -cne [string]$launch.hostPid) {
    throw 'The receipt does not establish the fault on the frozen owned host at the Agent reader boundary.'
}
foreach ($entry in @(
    @{ pid=$launch.hostPid; started=$launch.hostStartedUtc; name='cookdown-scom-mcp' }
    @{ pid=$launch.workerPid; started=$launch.workerStartedUtc; name='powershell' }
    @{ pid=$disposal.idePid; started=$disposal.ideStartedUtc; name='devenv' }
)) {
    $owned = Get-Process -Id $entry.pid -ErrorAction SilentlyContinue
    if ($owned -and $owned.ProcessName -ceq $entry.name -and
        $owned.StartTime.ToUniversalTime().ToString('o') -ceq $entry.started -and !$owned.WaitForExit(10000)) {
        throw "Owned fixture process did not exit: $($entry.name)."
    }
}
Assert-StatusValue $trace.result @{
    managementGroupStatus = @{
        managementServers=$trace.before.managementServers
        unavailable=@(@{ part='agents'; reason=$ExpectedFailureReason })
    }
} 'Partial management group status'
Save-ManagementGroupStatusCheck $trace 'test-management-group-status-agents-unavailable' @(
    'The reference client sent an empty argument object and received all independently recorded server fields, including numeric zeros.'
    'The Agent read failed on a healthy connection after the debugger renamed the Agent class lookup (story 028''s replacement fault, which is not a lost connection). Only agents were omitted.'
    'A fresh independent SDK session recovered complete data after the owned host, debugger worker and IDE exited.'
) @{ fixtureOperation=$disposal.expression; frame=$disposal.frame; boundary=$disposal.boundary }
exit $LASTEXITCODE
