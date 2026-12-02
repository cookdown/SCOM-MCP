#Requires -Version 7.5
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]+$')][string] $Profile,
    [Parameter(Mandatory)][string] $FrozenManifest,
    [Parameter(Mandatory)][ValidateSet('Preview','Confirm')][string] $Phase,
    [Parameter(Mandatory)][ValidatePattern('^Cookdown\.Lab\.022\.(Removed|Recovered)\.[a-zA-Z0-9-]+$')][string] $SecondObjectName,
    [Parameter(Mandatory)][string] $PhaseStatePath,
    [string] $FixturePath,
    [string] $ResultPath,
    [string] $HostExecutable,
    [string] $ExpectedSha256,
    [switch] $EnableWrites,
    [switch] $DisableDataWarehouse,
    [switch] $ApproveExactFixtureDiagnostic
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/ExecuteActionCheck.ps1"
$ignored = [IO.Path]::GetFullPath((Join-Path $root 'tests/.out')) + [IO.Path]::DirectorySeparatorChar
$stateFile = [IO.Path]::GetFullPath($PhaseStatePath)
if (!$stateFile.StartsWith($ignored, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'The encrypted phase receipt must be under ignored tests/.out in this worktree.'
}

if ($Phase -eq 'Preview') {
    if (Test-Path -LiteralPath $stateFile) { throw 'Use a fresh phase receipt path.' }
    $before = Read-ActionSnapshot -SecondName $SecondObjectName
    $target = $before.second
    if (!$target -or $target.objectId -ieq $before.kept.objectId -or $target.monitorState -cne 'Error' -or
        $target.latestEvent.id -ine $target.actionEvent.id -or ($target.standaloneDiagnosticRows.Count -ne 0 -or $target.objectStandaloneDiagnosticRows.Count -ne 0)) {
        throw 'The dedicated second fixture must be in Error with an untouched diagnostic event.'
    }
    $argsMap = @{ actionKind='diagnostic'; actionId=[string]$before.standaloneDiagnosticId; objectId=[string]$target.objectId }
    $trace = Invoke-ActionCheck $tool $argsMap
    $preview = Assert-ActionPreview $trace 'diagnostic' $argsMap.actionId $target
    $after = Read-ActionSnapshot -SecondName $SecondObjectName -EventId $target.actionEvent.id
    if (($after.second.standaloneDiagnosticRows.Count -ne 0 -or $after.second.objectStandaloneDiagnosticRows.Count -ne 0) -or $after.second.latestEvent.id -ine $target.actionEvent.id) {
        throw 'The fixture drifted before the provider handoff.'
    }

    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $stateFile))
    $state = [ordered]@{
        profile=$Profile; group=$fixture.group; hostSha256=(Get-FileHash -LiteralPath $hostPath).Hash
        objectName=$SecondObjectName; objectId=$target.objectId; actionId=$argsMap.actionId
        event=$target.actionEvent; expires=$preview.expires; token=$preview.previewToken
    }
    $state | ConvertTo-Json -Depth 12 -Compress | ConvertTo-SecureString -AsPlainText -Force |
        Export-Clixml -LiteralPath $stateFile -NoClobber
    "PASS preview. Provider may recover the dedicated second object before $($preview.expires)."
    exit 0
}

if (!$ApproveExactFixtureDiagnostic) { throw 'Specific approval for the original diagnostic preview is required.' }
if (!(Test-Path -LiteralPath $stateFile -PathType Leaf)) { throw 'The encrypted prior preview receipt is absent.' }
try {
    try {
        $protected = Import-Clixml -LiteralPath $stateFile
        $prior = [Net.NetworkCredential]::new('', $protected).Password | ConvertFrom-Json -AsHashtable -Depth 15 -DateKind String
    } catch { throw 'The encrypted prior preview receipt could not be read.' }
    if ($prior.profile -cne $Profile -or $prior.group -cne $fixture.group -or $prior.objectName -cne $SecondObjectName -or
        $prior.hostSha256 -cne (Get-FileHash -LiteralPath $hostPath).Hash -or $prior.actionId -ine $fixture.standaloneDiagnosticId -or
        [DateTime]::UtcNow -ge [DateTime]::Parse($prior.expires).ToUniversalTime()) {
        throw 'The original preview is expired or differs in profile, object or runtime.'
    }
    $before = Read-ActionSnapshot -SecondName $SecondObjectName -EventId $prior.event.id
    $target = $before.second
    if ($target.objectId -ine $prior.objectId -or $target.objectId -ieq $before.kept.objectId -or
        ($target.standaloneDiagnosticRows.Count -ne 0 -or $target.objectStandaloneDiagnosticRows.Count -ne 0) -or $target.monitorState -cne 'Success' -or $target.latestEvent.newState -cne 'Success' -or
        $target.actionEvent.id -ine $prior.event.id -or $target.latestEvent.id -ieq $prior.event.id -or
        [DateTime]::Parse($target.latestEvent.time).ToUniversalTime() -le [DateTime]::Parse($prior.event.time).ToUniversalTime()) {
        throw 'Expected a newer Success event and unchanged prior result rows.'
    }
    $trace = Invoke-ActionCheck $tool @{
        actionKind='diagnostic'; actionId=[string]$prior.actionId; objectId=[string]$prior.objectId
        stateChangeEventId=[string]$prior.event.id; confirm=$true; previewToken=[string]$prior.token
    }
    $eventUtc = [DateTime]::Parse($target.latestEvent.time).ToUniversalTime().ToString('o')
    $expected = "State change event $($prior.event.id) is no longer the latest event. The monitor left that event's state at $eventUtc, entering Success. Nothing was run."
    if ($trace.result.Count -ne 1 -or $trace.result.error -cne $expected) { throw 'Expected the exact monitor drift refusal.' }
    $after = Read-ActionSnapshot -SecondName $SecondObjectName -EventId $prior.event.id
    if (($after.second.standaloneDiagnosticRows.Count -ne 0 -or $after.second.objectStandaloneDiagnosticRows.Count -ne 0) -or $after.second.latestEvent.id -ine $target.latestEvent.id) {
        throw 'A diagnostic row appeared or the recovered event changed.'
    }
    Save-ActionCheck 'test-execute-action-object-gone' ([ordered]@{
        route='monitorRecovered'; clientVersion=$trace.clientVersion; model=$trace.model; effort='medium'
        objectId=$prior.objectId; diagnosticId=$prior.actionId; errorEventId=$prior.event.id; recoveryEventId=$target.latestEvent.id
        priorMonitorState='Error'; nextMonitorState='Success'; standaloneDiagnosticRowsBefore=0; standaloneDiagnosticRowsAfter=0
        objectStandaloneDiagnosticRowsBefore=0; objectStandaloneDiagnosticRowsAfter=0; refused=$true
    })
} finally {
    if ([IO.File]::Exists($stateFile)) { [IO.File]::Delete($stateFile) }
}
