#Requires -Version 7.5
param([Parameter(Mandatory)][string] $Profile, [string] $FixturePath, [string] $ResultPath, [string] $HostPath, [string] $FrozenManifest,
    [Parameter(Mandatory)][string] $TimingProfileReceipt)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/EffectiveMonitoringCheck.ps1"

if ($Profile -ceq $fixture.profile) { throw 'Use the dedicated timing launcher profile.' }
if (Test-Path -LiteralPath $TimingProfileReceipt) { throw 'Choose a fresh timing receipt path for this run.' }
if ($config.env.SCOM_EFFECTIVE_MONITORING_TIMING_RECEIPT -ine [IO.Path]::GetFullPath($TimingProfileReceipt)) {
    throw 'The local timing profile must name the fresh receipt path in its MCP server environment.'
}
$trace = Invoke-EffectiveMonitoringCheck @(@{ objectId = $fixture.health.object.id; limit = [long]200 })
$scratch = $TimingProfileReceipt + '.work'
$receipt = Get-Content -LiteralPath "$scratch/before-resume.json" -Raw | ConvertFrom-Json -AsHashtable -DateKind String
$launch = Get-Content -LiteralPath "$scratch/launch.json" -Raw | ConvertFrom-Json -AsHashtable -DateKind String
if ($receipt.hostPid -ne $launch.launchedHost -or !$receipt.idePid -or !$launch.workerPid) {
    throw 'The timing receipt does not identify the owned host and debugger.'
}
$owned = @(
    @{ pid=$launch.launchedHost; started=$launch.hostStartedUtc; name='cookdown-scom-mcp' }
    @{ pid=$launch.workerPid; started=$launch.workerStartedUtc; name='powershell' }
    @{ pid=$receipt.idePid; started=$receipt.ideStartedUtc; name='devenv' }
)
foreach ($entry in $owned) {
    $existing = Get-Process -Id $entry.pid -ErrorAction SilentlyContinue
    if ($existing -and $existing.ProcessName -ceq $entry.name -and
        $existing.StartTime.ToUniversalTime().ToString('o') -ceq $entry.started -and !$existing.WaitForExit(10000)) {
        throw "Owned timing process did not exit: $($entry.name)."
    }
}
$receipt += @{hostExited=$true; debuggerExited=$true} + $launch
$receipt | ConvertTo-Json -Compress | Set-Content -LiteralPath $TimingProfileReceipt
$runtime = Split-Path -Parent $HostPath
$adapterHash = (Get-FileHash -LiteralPath (Join-Path $runtime 'CookdownCommunity.Scom.Mcp.Adapter.dll')).Hash
$symbolHash = (Get-FileHash -LiteralPath (Join-Path $runtime 'CookdownCommunity.Scom.Mcp.Adapter.pdb')).Hash
if ($receipt.adapterSha256 -cne $adapterHash -or $receipt.symbolSha256 -cne $symbolHash -or
    $receipt.workflow -cne $fixture.boundaryProjection.immediatelyPreceding.id) {
    throw 'The debugger receipt names unexpected Release symbols or workflow.'
}
if ($receipt.hostSha256 -cne $hostSha256 -or $receipt.profile -cne $fixture.profile -or
    $receipt.breakpointHits -ne $fixture.boundaryProjection.immediatelyPreceding.ordinal -or
    $receipt.heldMs -lt $fixture.normalHealthTrace.budgetMs -or $receipt.hostExited -ne $true -or
    $receipt.debuggerExited -ne $true) {
    throw 'The debugger receipt does not establish a bounded hold and clean exit for the frozen host.'
}
Assert-EffectiveMonitoring $trace.calls[0] $fixture.health $fixture.boundaryProjection.projectionCountsAt200 @(
    $fixture.boundaryProjection.first200Ids
) @($fixture.boundaryProjection.tail.id)
Save-EffectiveMonitoringCheck $trace 'test-effective-monitoring-unestablished' @(
    'Both established monitoring-level rows and every other established row matched the independent SDK record.'
    'Only the two SDK reads unreached within the monotonic budget were unknown with timedOut and no effective value or override.'
    'The frozen host resumed and exited, and the full healthy oracle matched after the run.'
) @{ timingMs = $receipt.heldMs; breakpointHits = $receipt.breakpointHits }
exit $LASTEXITCODE
