#Requires -Version 7.5
# Check 1 (happy path, SC-001): a Data Access service restart that a call meets heals in place on that call.
param(
    [Parameter(Mandatory)][string] $Profile,
    [string] $HostExecutable,
    [string] $ExpectedSha256,
    [switch] $EnableWrites,
    [switch] $DisableDataWarehouse
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/ConnectionRecoveryCheck.ps1"
$trace = Invoke-RecoveryCheck $Profile 'Restart' 3 @(
    'scom_test_connection with {}'
    'scom_find_management_packs with {}'
    'scom_find_management_packs with {}'
    'scom_find_management_packs with {"cursor": "<the nextCursor value returned by call 2, unchanged>"}'
    'scom_test_connection with {}'
)
Assert-CallShape $trace @('scom_test_connection', 'scom_find_management_packs', 'scom_find_management_packs', 'scom_find_management_packs', 'scom_test_connection')
$c = $trace.Calls
Assert-Connected $c[0] $trace.Lab 0 'Call 1'
Assert-That ($null -eq $c[0].result.lastReconnect) 'call 1 reports a lastReconnect before any reconnect'
$first = $c[1].result.managementPacks
Assert-That ($first.packs.Count -eq 100 -and $first.nextCursor) 'call 2 did not return 100 rows and a nextCursor'
Assert-That (($c[1].input.Keys | Measure-Object).Count -eq 0) 'call 2 was not a blank query'
Assert-Blank $c[2] 'call 3'
$fresh = $c[2].result.managementPacks
Assert-That ($null -ne $fresh -and $fresh.packs.Count -gt 0 -and $fresh.nextCursor -and $fresh.nextCursor -cne $first.nextCursor) 'call 3 did not return rows and a different nextCursor after the restart'
Assert-That ($c[3].input.cursor -ceq $first.nextCursor) 'call 4 did not pass call 2''s cursor unchanged'
Assert-That ($null -eq $c[3].result.managementPacks -and $c[3].result.error -match 'have expired or are unavailable') 'the saved cursor was not reported unavailable'
Assert-Connected $c[4] $trace.Lab 1 'Call 5'
$last = $c[4].result.lastReconnect
Assert-That ($last.kind -cin 'inPlace', 'full') 'call 5 lastReconnect.kind is not inPlace or full'
Assert-That ([DateTime]::Parse($last.atUtc).ToUniversalTime() -gt [DateTime]::Parse($trace.Fault.atUtc).ToUniversalTime()) 'lastReconnect is not after the restart'
$inPlace = $last.kind -ceq 'inPlace'
$assertions = @(
    'One server process: identity A and reconnects 0 before the restart; identity A, reconnects 1 and a lastReconnect after the restart at the end.'
    'The blank query made while the service was starting returned rows and a new nextCursor; the cursor saved before the restart returned the unavailable-cursor error and no rows.'
    $(if ($inPlace) { 'The reconnect kind was inPlace.' } else { 'The reconnect kind was full, so the in-place path is unverified by this run.' })
)
Save-RecoveryCheck $trace 'test-recovery-service-restart' $assertions @{ kind = $last.kind; inPlaceVerified = $inPlace }
exit $LASTEXITCODE
