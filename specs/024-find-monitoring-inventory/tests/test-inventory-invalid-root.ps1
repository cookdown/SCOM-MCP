#Requires -Version 7.5
param(
    [Parameter(Mandatory)][string] $Profile,
    [Parameter(Mandatory)][string] $FixturePath,
    [string] $ResultPath
)

. "$PSScriptRoot/InventoryCheck.ps1"

Assert-InventoryGuid $fixture.alertId
$arguments = @{withinObjectId=$fixture.alertId} | ConvertTo-Json -Compress
$trace = Invoke-InventoryCheck "Call $inventoryName exactly once with this JSON argument object: $arguments. Use only the key shown, then stop."
$call = $trace.calls[0]
if ($trace.calls.Count -ne 1 -or $call.arguments.Count -ne 1 -or
    $call.arguments.withinObjectId -isnot [string] -or $call.arguments.withinObjectId -cne $fixture.alertId -or
    $call.result.Count -ne 1 -or $call.result.error -notlike "Could not resolve inventory root $($fixture.alertId).*") {
    throw 'Expected the supplied alert ID on the wire and a structured root-lookup error with no inventory or cursor.'
}

Save-InventoryCheck $trace.summary 'test-inventory-invalid-root' @(
    'Matched the alert GUID input and structured root-lookup error by call ID.'
    'No inventory or continuation was returned.'
) @{callId=$call.id; suppliedId=$fixture.alertId}
