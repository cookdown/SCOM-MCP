#Requires -Version 7.5
param([Parameter(Mandatory)][string] $Profile, [string] $FixturePath, [string] $ResultPath, [string] $HostPath, [string] $FrozenManifest)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/EffectiveMonitoringCheck.ps1"

if ($Profile -cne $fixture.profile -or (Resolve-Path -LiteralPath $config.command).Path -ine $HostPath) { throw 'The list check requires the fixture profile and the frozen host.' }
$trace = Invoke-EffectiveMonitoringCheck @(
    @{ objectId = $fixture.health.object.id }
    @{ objectId = $fixture.computer.object.id; limit = [long]200 }
)
Assert-EffectiveMonitoring $trace.calls[0] $fixture.health $fixture.health.counts @($fixture.health.rows | Select-Object -First 25 -ExpandProperty id)
Assert-EffectiveMonitoring $trace.calls[1] $fixture.computer $fixture.computer.counts @($fixture.computer.rows.id)
Save-EffectiveMonitoringCheck $trace 'test-effective-monitoring-list' @(
    'Default and 200-row calls matched the full independent SDK record, including every returned winner and monitor type.'
    'Counts cover all applicable workflows, with the default health-service page cut after 25 rows and the entire computer control returned.'
)
exit $LASTEXITCODE
