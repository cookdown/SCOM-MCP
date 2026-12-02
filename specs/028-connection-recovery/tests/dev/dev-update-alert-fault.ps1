#Requires -Version 7.5
# Development check (not a retained check): scom_update_alert losing its connection on Fast Lab,
# through the same fault relay and debugger as check 3. Two runs on story 010's fixture rule alert:
#   NotSent: the group is disposed at AlertOperations.UpdateAlert's entry, before anything is sent.
#     The call must return the "nothing was stored" error as it is, with no fresh read.
#   Unknown: the group is disposed at the read-back, after Update was sent. The call must return the
#     outcome-unknown error with currentAlert and recentHistory read on the restored connection, and
#     the comment must appear exactly once in that history (FR-008: never sent again).
# Each run ends with scom_test_connection reporting one full reconnect. The only lab write is the
# Unknown run's one comment; the NotSent run's comment must never be stored.
param(
    [Parameter(Mandatory)][string] $Profile,
    [string] $HostExecutable,
    [string] $ExpectedSha256,
    [switch] $EnableWrites,
    [switch] $DisableDataWarehouse,
    [Parameter(Mandatory)][guid] $AlertId
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/../ConnectionRecoveryCheck.ps1"
$id = $AlertId.ToString('D')
$stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ')
$notSentComment = "Story 028 development check $stamp, connection lost before the update: this must never be stored."
$unknownComment = "Story 028 development check $stamp, connection lost after the update was sent."

function Invoke-UpdateFault([string] $Fault, [string] $Comment) {
    $arguments = @{ alertId = $id; comment = $Comment } | ConvertTo-Json -Compress
    $trace = Invoke-RecoveryCheck $Profile $Fault 2 @(
        'scom_test_connection with {}'
        "scom_update_alert with $arguments"
        'scom_test_connection with {}'
    ) -Tool scom_update_alert
    Assert-CallShape $trace @('scom_test_connection', 'scom_update_alert', 'scom_test_connection')
    Assert-Connected $trace.Calls[0] $trace.Lab 0 'Call 1'
    Assert-That ($trace.Calls[1].input.alertId -ceq $id -and $trace.Calls[1].input.comment -ceq $Comment -and $trace.Calls[1].input.Count -eq 2) 'call 2 did not send exactly the alert ID and comment'
    Assert-That ($null -ne $trace.Disposal -and $trace.Disposal.expressionEvaluated -eq $true) 'the debugger did not dispose the group'
    Assert-That (Test-Path "$($trace.Scratch)/resumed.txt") 'the debugger did not resume the host'
    Assert-Connected $trace.Calls[2] $trace.Lab 1 'Call 3'
    Assert-That ($trace.Calls[2].result.lastReconnect.kind -ceq 'full') "the reconnect kind was $($trace.Calls[2].result.lastReconnect.kind), not full"
    Assert-OnlyIdentity $trace.Calls $trace.Lab 'the calls'
    $trace
}

# Run 1: lost before the update was sent.
$notSent = Invoke-UpdateFault 'DisposeAtUpdate' $notSentComment
$r = $notSent.Calls[1].result
$expected = "The SCOM connection was lost before the update to alert $id was sent, so nothing was stored. Call scom_update_alert again; the next call reconnects."
Assert-That ($notSent.Disposal.frame -like '*AlertOperations.UpdateAlert*') "the disposal was at $($notSent.Disposal.frame), not the update's entry"
Assert-That ($r.error -ceq $expected) "call 2's error was '$($r.error)'"
Assert-That ($null -eq $r.alert -and $null -eq $r.currentAlert -and $null -eq $r.recentHistory) 'the not-sent error carried an alert'
Assert-That (@($notSent.Stderr | Where-Object { $_ -match 'connection failure found during a write' }).Count -eq 1) 'stderr did not show one failure during the write'

# Run 2: lost after the update was sent.
$unknown = Invoke-UpdateFault 'DisposeAtReadBack' $unknownComment
$r = $unknown.Calls[1].result
Assert-That ($unknown.Disposal.frame -like '*AlertOperations.ReadBack*') "the disposal was at $($unknown.Disposal.frame), not the read-back"
Assert-That ($r.error -ceq "The SCOM connection was lost after the update to alert $id was sent, so the change may or may not have been stored. Read the alert with scom_get_alert before trying again.") "call 2's error was '$($r.error)'"
Assert-That ($null -eq $r.alert) 'the outcome-unknown error carried alert'
Assert-That ($r.currentAlert.id -ceq $id) 'currentAlert is missing or another alert'
$history = @($r.recentHistory)
Assert-That ($history.Count -ge 1 -and $history.Count -le 5) "recentHistory had $($history.Count) rows"
Assert-That (@($history | Where-Object { $_.comments -ceq $unknownComment }).Count -eq 1) 'the sent comment is not in recentHistory exactly once'
Assert-That (@($history | Where-Object { $_.comments -ceq $notSentComment }).Count -eq 0) 'the not-sent comment was stored'
Assert-That (@($unknown.Stderr | Where-Object { $_ -match 'connection failure found during a write' }).Count -eq 1) 'stderr did not show one failure during the write'

$assertions = @(
    'NotSent: the debugger disposed the group at AlertOperations.UpdateAlert''s entry; the call returned the "nothing was stored" error exactly, with no alert, currentAlert or recentHistory, and the next call reported reconnects 1, kind full.'
    'Unknown: the debugger disposed the group at AlertOperations.ReadBack, after Update was sent; the call returned the outcome-unknown error exactly, with currentAlert (this alert) and recentHistory read on the restored connection, and the next call reported reconnects 1, kind full.'
    'The sent comment appeared exactly once in recentHistory, and the not-sent comment did not appear.'
)
# The summary's results are the Unknown run's calls; the NotSent run's are in notes.notSent.
Save-RecoveryCheck $unknown 'dev-update-alert-fault' $assertions @{
    alertId = $id
    notSent = @{ calls = @($notSent.Calls); disposal = $notSent.Disposal; fault = $notSent.Fault; serverStderr = $notSent.Stderr; callMs = @($notSent.Calls | ForEach-Object { $_.ms }); hostProcessIds = @(Get-Content "$($notSent.Scratch)/owned-host.txt") }
    unknownDisposal = $unknown.Disposal
}
exit $LASTEXITCODE
