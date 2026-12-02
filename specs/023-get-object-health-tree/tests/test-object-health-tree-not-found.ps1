#Requires -Version 7.5
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]+$')][string] $Profile,
    [string] $ResultPath
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/ObjectHealthTreeCheck.ps1"

$path = Join-Path $repo 'tests/fixtures/local/expected-alert-details.json'
$fixture = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable -DateKind String
$id = [guid]::Empty
if ($fixture.monitorAlert.id -isnot [string] -or ![guid]::TryParse($fixture.monitorAlert.id, [ref]$id) -or
    $id -eq [guid]::Empty) { throw 'The independent story 005 monitor alert ID is missing.' }
$trace = Invoke-TreeCall ([ordered]@{ objectId = $id.ToString('D') })
Assert-TreeJson $trace.result @{ error = "No object has ID $($id.ToString('D'))." } 'Known alert not-found result'
Save-TreeCheck $trace 'test-object-health-tree-not-found' @(
    'The exact known alert ID was supplied on the wire.',
    'The matched response returned only the exact structured not-found error without an MCP error.'
) @{}
exit $LASTEXITCODE
