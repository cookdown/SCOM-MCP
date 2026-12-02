#Requires -Version 7.5
# Check 2 (named failure, SC-002): recovery fails while the service is stopped; the next call, in the same
# server process, succeeds after the service starts.
param(
    [Parameter(Mandatory)][string] $Profile,
    [string] $HostExecutable,
    [string] $ExpectedSha256,
    [switch] $EnableWrites,
    [switch] $DisableDataWarehouse
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/ConnectionRecoveryCheck.ps1"
$trace = Invoke-RecoveryCheck $Profile 'Stop' 2 @(
    'scom_test_connection with {}'
    'scom_find_management_packs with {}'
    'scom_test_connection with {}'
)
Assert-CallShape $trace @('scom_test_connection', 'scom_find_management_packs', 'scom_test_connection')
$c = $trace.Calls
Assert-Connected $c[0] $trace.Lab 0 'Call 1'
Assert-Blank $c[1] 'call 2'
$failed = $c[1].result
Assert-That ($null -eq $failed.managementPacks) 'the query returned rows while the service was stopped'
Assert-That ($failed.error -match 'connection was lost and could not be restored' -and $failed.error -match 'next call will try again') 'the error does not name the lost connection and the next call'
Assert-That ($failed.error -notmatch 'ManagementGroup\.Reconnect') 'the error repeats SCOM''s "call ManagementGroup.Reconnect()" advice'
# FR-012: one recovery takes at most 60 s. The relay clock adds only its own forwarding.
Assert-That ($null -ne $c[1].ms -and $c[1].ms -le 60000) "the failing call took $($c[1].ms) ms, over 60 s"
Assert-OnlyIdentity $failed $trace.Lab 'the error'
Assert-Connected $c[2] $trace.Lab 1 'Call 3'
Assert-That ($c[2].result.lastReconnect.kind -ceq 'full') "call 3 lastReconnect.kind is $($c[2].result.lastReconnect.kind), not full"
Save-RecoveryCheck $trace 'test-recovery-service-stopped' @(
    'With the Data Access service stopped, the blank query returned no rows and the recovery error, which names the lost connection and says the next call will try again, within 60 s by the relay clock, and named no DOMAIN\user other than identity A.'
    'Call 1 reported reconnects 0. After the service started, scom_test_connection in the same server process (one host process recorded) reported isConnected true, identity A, reconnects 1 and lastReconnect.kind full.'
    'The saved result passed the profile leak check.'
) @{ failingCallMs = $c[1].ms; afterKind = $c[2].result.lastReconnect.kind }
exit $LASTEXITCODE
