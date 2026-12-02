#Requires -Version 7.5
param([Parameter(Mandatory)][string] $Profile, [string] $FixturePath, [string] $ResultPath, [string] $HostPath, [string] $FrozenManifest, [string] $AlertFixturePath)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/EffectiveMonitoringCheck.ps1"

if ($Profile -cne $fixture.profile -or (Resolve-Path -LiteralPath $config.command).Path -ine $HostPath) { throw 'The named failure requires the fixture profile and the frozen host.' }
if (!$AlertFixturePath) { $AlertFixturePath = "$root/tests/fixtures/local/expected-alert-details.json" }
$alertId = (Get-Content -LiteralPath $AlertFixturePath -Raw | ConvertFrom-Json).monitorAlert.id
if ($alertId -isnot [string] -or [guid]::Parse($alertId).ToString('D') -cne $alertId) { throw 'Story 005 must supply a canonical monitor alert GUID.' }
$trace = Invoke-EffectiveMonitoringCheck @(@{ objectId = $alertId })
Assert-SameValue $trace.calls[0].result @{ error = "No object has ID $alertId." } 'Named failure'
Save-EffectiveMonitoringCheck $trace 'test-effective-monitoring-not-found' @(
    'The recorded live alert ID returned the exact object-not-found error without an MCP error or effectiveMonitoring.'
)
exit $LASTEXITCODE
