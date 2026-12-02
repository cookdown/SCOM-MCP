#Requires -Version 7.5
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]+$')][string] $Profile,
    [Parameter(Mandatory)][string] $FrozenManifest,
    [string] $FixturePath,
    [string] $ResultPath,
    [string] $ProgressPath,
    [string] $HostExecutable,
    [string] $ExpectedSha256,
    [switch] $EnableWrites,
    [switch] $DisableDataWarehouse,
    [switch] $ApproveExactFixtureActions
)
$ErrorActionPreference = 'Stop'
if (!$ApproveExactFixtureActions) { throw 'Specific approval for the three exact marker actions is required.' }
. "$PSScriptRoot/ExecuteActionCheck.ps1"

function Assert-RunIdentity($Result, $Inputs, [string] $RunId, [bool] $Submitted) {
    $row = $Result.run
    $id = [guid]::Empty
    if ($Result.Count -ne 1 -or !$row -or $row.submitted -isnot [bool] -or $row.submitted -ne $Submitted -or
        $row.actionKind -cne $Inputs.actionKind -or $row.actionId -ine $Inputs.actionId -or $row.objectId -ine $Inputs.objectId -or
        $row.state -cnotin @('stillRunning','finished') -or ![guid]::TryParse($row.runId,[ref]$id) -or $id -eq [guid]::Empty -or
        ($RunId -and $row.runId -ine $RunId)) { throw 'The result did not match the exact action, object and run.' }
    $row
}

function Assert-SameRows($Before, $After, [string[]] $Keys) {
    foreach ($key in $Keys) {
        $left = @($Before.kept[$key] | ForEach-Object id | Sort-Object)
        $right = @($After.kept[$key] | ForEach-Object id | Sort-Object)
        if (($left -join ',') -cne ($right -join ',')) { throw "Unexpected result row change in $key." }
    }
}

function Assert-OriginalChain($Before, $After) {
    Assert-SameRows $Before $After @('fixedDiagnosticRows','chainedRecoveryRows')
    $left = @($Before.kept.events9604 | Sort-Object)
    $right = @($After.kept.events9604 | Sort-Object)
    if (($left -join ',') -cne ($right -join ',')) { throw 'The earlier chained recovery marker history changed.' }
}

function Save-Progress([string] $Phase) {
    if (!$ProgressPath) { return }
    [ordered]@{ revision=$revision; stage=$Phase; runs=$results.ToArray() } |
        ConvertTo-Json -Depth 15 | Set-Content -LiteralPath $ProgressPath -Encoding utf8
}

if ($ProgressPath) {
    $ProgressPath = [IO.Path]::GetFullPath($ProgressPath)
    $ignoredRoot = [IO.Path]::GetFullPath((Join-Path $root 'tests/.out')) + [IO.Path]::DirectorySeparatorChar
    if (!$ProgressPath.StartsWith($ignoredRoot,[StringComparison]::OrdinalIgnoreCase) -or (Test-Path -LiteralPath $ProgressPath)) {
        throw 'Use a fresh ignored path for the sanitized progress receipt.'
    }
}

$before = Read-ActionSnapshot
$rowKeys = 'taskRows','standaloneDiagnosticRows','recoveryRows','fixedDiagnosticRows','chainedRecoveryRows'
Assert-OriginalChain $fixture $before
$cutoff = ([DateTime]::Parse($before.recordedAtUtc).ToUniversalTime()).AddMinutes(-5)
foreach ($key in 'taskRows','standaloneDiagnosticRows','plainRecoveryRows') {
    if (@($before.kept[$key] | Where-Object { !$_.finished -or [DateTime]::Parse($_.finished).ToUniversalTime() -ge $cutoff }).Count) {
        throw 'The kept fixture still has an unfinished or recent action result.'
    }
}
$discovery = Invoke-ActionCheck 'scom_get_alert_actions' @{ alertId=[string]$before.kept.alertId }
$actions = $discovery.result.actions
if ($actions.alert.id -ine $before.kept.alertId -or $actions.alert.source.id -ine $before.kept.objectId) {
    throw 'Discovery returned another alert or source object.'
}
$kinds = @(
    @{ kind='diagnostic'; id=[string]$before.standaloneDiagnosticId; list='diagnostics'; rows='standaloneDiagnosticRows'; marker='COOKDOWN-022-DIAG-OK' }
    @{ kind='recovery'; id=[string]$before.recoveryId; list='recoveries'; rows='recoveryRows'; marker=$null }
    @{ kind='task'; id=[string]$before.taskId; list='tasks'; rows='taskRows'; marker='COOKDOWN-011-TASK-OK' }
)
foreach ($entry in $kinds) {
    if (@($actions[$entry.list].items | Where-Object id -ieq $entry.id).Count -ne 1) { throw 'An exact fixture action is absent from discovery.' }
}

$results = [Collections.Generic.List[object]]::new()
$oldDiagnostic = Invoke-ActionCheck $tool @{
    actionKind='diagnostic'; actionId=[string]$before.diagnosticId; objectId=[string]$before.kept.objectId
}
if ($oldDiagnostic.result.Count -ne 1 -or $oldDiagnostic.result.error -cne
    'This diagnostic has a linked recovery. Use a standalone diagnostic. Nothing was run.') {
    throw 'The original linked diagnostic did not return its preview refusal.'
}
$afterRefusal = Read-ActionSnapshot
Assert-SameRows $before $afterRefusal $rowKeys
Assert-OriginalChain $before $afterRefusal
Save-Progress 'linkedDiagnosticRefused'
foreach ($entry in $kinds) {
    $inputs = @{ actionKind=$entry.kind; actionId=$entry.id; objectId=[string]$before.kept.objectId }
    $previewTrace = Invoke-ActionCheck $tool $inputs
    $preview = Assert-ActionPreview $previewTrace $entry.kind $entry.id $before.kept
    $afterPreview = Read-ActionSnapshot
    Assert-SameRows $before $afterPreview $rowKeys
    Assert-OriginalChain $before $afterPreview

    $confirmation = $inputs + @{ confirm=$true; previewToken=$preview.previewToken }
    if ($entry.kind -ne 'task') { $confirmation.stateChangeEventId = [string]$preview.stateChangeEvent.id }
    $confirmed = Invoke-ActionCheck $tool $confirmation
    $run = Assert-RunIdentity $confirmed.result $inputs '' $true
    if (($entry.kind -eq 'task' -and $run.Contains('stateChangeEventId')) -or
        ($entry.kind -ne 'task' -and $run.stateChangeEventId -ine $before.kept.actionEvent.id)) {
        throw 'The submission did not preserve the exact event context.'
    }

    $deadline = $confirmed.before.AddSeconds(60)
    do {
        $readReceipt = Invoke-ActionCheck $tool ($inputs + @{ runId=[string]$run.runId })
        $read = Assert-RunIdentity $readReceipt.result $inputs $run.runId $false
        if ($read.Contains('stateChangeEventId')) { throw 'An exact run ID read must omit stateChangeEventId.' }
    } while ($read.state -ceq 'stillRunning' -and [DateTime]::UtcNow -lt $deadline)
    if ($read.state -cne 'finished' -or $read.status -cne 'Succeeded' -or $read.submittedBy -ine $expectedIdentity -or
        !$read.finished -or [DateTime]::Parse($read.finished).ToUniversalTime() -gt $deadline) {
        throw 'The one fixture run did not succeed under the expected identity within 60 seconds.'
    }
    if ($entry.marker) {
        if ($read.output -isnot [string] -or !$read.output.Contains($entry.marker)) { throw 'The fixture result is missing its marker.' }
    } elseif ($read.output) { throw 'The plain marker recovery returned unexpected output.' }

    $after = Read-ActionSnapshot
    $old = @($before.kept[$entry.rows])
    $new = @($after.kept[$entry.rows] | Where-Object id -notin $old.id)
    if ($new.Count -ne 1 -or $after.kept[$entry.rows].Count -ne $old.Count + 1 -or
        $new[0].actionId -ine $entry.id -or $new[0].objectId -ine $before.kept.objectId -or
        $new[0].runId -ine $run.runId -or $new[0].status -cne 'Succeeded') {
        throw 'Independent result rows did not grow by exactly one for the selected action.'
    }
    Assert-SameRows $before $after @($rowKeys | Where-Object { $_ -ne $entry.rows })
    Assert-OriginalChain $before $after
    if (!$confirmed.timing -or !$confirmed.timing.Contains('checks') -or !$confirmed.timing.Contains('submit') -or
        !$confirmed.timing.Contains('poll') -or ($entry.kind -ne 'task' -and !$confirmed.timing.Contains('event'))) {
        throw 'The timing receipt for the one authorized submission is incomplete.'
    }
    $results.Add([ordered]@{
        kind=$entry.kind; objectId=$before.kept.objectId; actionId=$entry.id; runId=$run.runId
        eventId=$run.stateChangeEventId; rowId=$new[0].id; status=$read.status; finished=$read.finished
        outputLength=([string]$read.output).Length; errorTextLength=([string]$read.errorText).Length
        markerPredicatePassed=$true; locationId=$new[0].locationId
        timingMs=$confirmed.timing; clientMs=$confirmed.durationMs; wallMs=($confirmed.after-$confirmed.before).TotalMilliseconds
    })

    Save-Progress "$($entry.kind)Succeeded"

    if ($entry.kind -ceq 'task') {
        if ([DateTime]::UtcNow -ge [DateTime]::Parse($read.finished).ToUniversalTime().AddMinutes(5)) {
            throw 'The task repeat guard check window elapsed.'
        }
        $repeat = Invoke-ActionCheck $tool $confirmation
        if ($repeat.result.Count -ne 1 -or !$repeat.result.error -or
            !$repeat.result.error.Contains([string]$run.runId) -or !$repeat.result.error.Contains('Succeeded')) {
            throw 'The fixture task repeat did not report and refuse the prior run.'
        }
        $afterRepeat = Read-ActionSnapshot
        Assert-SameRows $after $afterRepeat $rowKeys
        Assert-OriginalChain $after $afterRepeat
        $after = $afterRepeat
    }
    $before = $after
}

$blocked = @(
    @{ id=$before.resettingRecoveryId; reason='Recoveries that reset the monitor cannot be run by this tool.' }
    @{ id=$before.chainedRecoveryId; reason='Recoveries chained to a diagnostic cannot be run by this tool.' }
)
foreach ($choice in $blocked) {
    $refusal = Invoke-ActionCheck $tool @{
        actionKind='recovery'; actionId=[string]$choice.id; objectId=[string]$before.kept.objectId
    }
    if ($refusal.result.Count -ne 1 -or $refusal.result.error -cne $choice.reason) {
        throw 'A prohibited recovery did not return the specified refusal.'
    }
}
$end = Read-ActionSnapshot
Assert-SameRows $before $end $rowKeys
Assert-OriginalChain $before $end
Save-Progress 'completed'
Save-ActionCheck 'test-execute-action-run' ([ordered]@{
    clientVersion=$discovery.clientVersion; model=$discovery.model; effort='medium'; runs=$results.ToArray()
    taskRepeatRefused=$true; prohibitedRecoveriesRefused=$true; linkedDiagnosticRefused=$true
    originalDiagnosticRecoveryAnd9604Unchanged=$true
    recoveryMarkerEventObserved=[bool]$end.kept.events9608.Count
})
