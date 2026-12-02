#Requires -Version 7.5
# Check 3 (second success path, SC-003): a client SDK group disposed during a read heals with a full
# reconnect, and the read runs again on the restored connection.
param(
    [Parameter(Mandatory)][string] $Profile,
    [string] $HostExecutable,
    [string] $ExpectedSha256,
    [switch] $EnableWrites,
    [switch] $DisableDataWarehouse
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/ConnectionRecoveryCheck.ps1"
$trace = Invoke-RecoveryCheck $Profile 'Dispose' 2 @(
    'scom_test_connection with {}'
    'scom_find_management_packs with {}'
    'scom_test_connection with {}'
)
Assert-CallShape $trace @('scom_test_connection', 'scom_find_management_packs', 'scom_test_connection')
$c = $trace.Calls
Assert-Connected $c[0] $trace.Lab 0 'Call 1'
Assert-That ($null -ne $trace.Disposal -and $trace.Disposal.expressionEvaluated -eq $true -and $trace.Disposal.frame -like '*ManagementPackTools.FindManagementPacks*') 'the debugger did not dispose the group at the pack tool'
Assert-That (Test-Path "$($trace.Scratch)/resumed.txt") 'the debugger did not resume the host'
Assert-Blank $c[1] 'call 2'
$page = $c[1].result.managementPacks
Assert-That ($null -ne $page -and $page.packs.Count -eq 100 -and $page.nextCursor) 'the query did not return rows read again on the restored connection'
Assert-Connected $c[2] $trace.Lab 1 'Call 3'
Assert-That ($c[2].result.lastReconnect.kind -ceq 'full') "the reconnect kind was $($c[2].result.lastReconnect.kind), not full"
Save-RecoveryCheck $trace 'test-recovery-disposed-group' @(
    'The debugger disposed the held SDK group at the entry of the pack query, before its read, then resumed and detached.'
    'The same query returned 100 rows and a nextCursor, read again on the restored connection.'
    'scom_test_connection then reported identity A, reconnects 1 and lastReconnect.kind full.'
) @{ disposal = $trace.Disposal }
exit $LASTEXITCODE
