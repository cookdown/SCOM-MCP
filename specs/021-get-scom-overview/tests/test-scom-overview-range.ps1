#Requires -Version 7.5
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]+$')][string] $Profile,
    [string] $ResultPath
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/ScomOverviewCheck.ps1"

$trace = Invoke-OverviewCalls @(@{ hours = 169 })
$result = $trace.summary.results[0].result
Assert-OverviewKeys $result @('error') 'Range failure'
if ($result.error -isnot [string] -or $result.error -notmatch '\b1\s+(?:to|through)\s+168\b') {
    throw 'The range error did not identify the allowed hours.'
}
Save-OverviewCheck $trace 'test-scom-overview-range' @(
    'The recorded integer 169 returned a structured range error naming 1 to 168 with no overview or MCP error.'
) @{}
exit $LASTEXITCODE
