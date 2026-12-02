#Requires -Version 7.4
[CmdletBinding()]
param([Parameter(Mandatory)][string] $HostExecutable)

$ErrorActionPreference = 'Stop'
$launcher = [Diagnostics.ProcessStartInfo]::new((Resolve-Path -LiteralPath $HostExecutable).Path)
$launcher.UseShellExecute = $false
$launcher.CreateNoWindow = $true
$launcher.Environment['SCOM_Scom__ManagementServer'] = '127.0.0.1'
$stdio = "$PSScriptRoot/Invoke-McpStdio.ps1"
$offline = @{ Profile = 'offline'; LocalLauncher = $launcher }
$installed = (& $stdio @offline -ListTools | Out-String | ConvertFrom-Json -AsHashtable).tools
$catalogue = (& $stdio @offline -Tool scom_get_help | Out-String | ConvertFrom-Json -AsHashtable).structuredContent

foreach ($name in @('scom_get_alert', 'scom_get_object', 'scom_get_object_effective_monitoring', 'scom_find_monitoring_inventory', 'scom_find_alerts', 'scom_list_recent_alerts')) {
    $tool = $installed | Where-Object name -CEQ $name
    $row = $catalogue.tools | Where-Object name -CEQ $name
    $result = & $stdio @offline -Tool scom_get_help -Arguments @{ toolName = $name } | Out-String | ConvertFrom-Json -AsHashtable
    $detail = $result.structuredContent
    if ($result.isError -or $detail.name -cne $name -or $detail.changesScom -ne $false -or
        $row.purpose -cne $detail.purpose -or -not $tool.description.StartsWith($detail.purpose, [StringComparison]::Ordinal)) {
        throw "The installed description and named help disagree for $name."
    }
    $schema = $tool.inputSchema | ConvertTo-Json -Depth 40 -Compress
    if ($schema -cne ($detail.inputSchema | ConvertTo-Json -Depth 40 -Compress) -or
        -not (Test-Json -Json ($detail.guide.exampleArguments | ConvertTo-Json -Compress) -Schema $schema)) {
        throw "The help example or schema differs from the advertised contract for $name."
    }
    switch ($name) {
        'scom_get_alert' {
            if ($detail.purpose -notmatch 'object\.host\.id' -or $detail.guide.nextStep -notmatch 'object\.host\.id' -or
                $detail.guide.limitations -notmatch 'top-level' -or $detail.guide.limitations -notmatch 'actions\.reset\.stateLastModified') {
                throw 'The hosted-alert route or the monitor-history limit is missing.'
            }
        }
        'scom_get_object_effective_monitoring' {
            if ($detail.purpose -notmatch 'threshold' -or $detail.guide.limitations -notmatch 'threshold') {
                throw 'The limit of the effective Enabled read is missing.'
            }
            if ($detail.guide.whenToUse -notmatch 'scom_find_monitoring_inventory') {
                throw 'The effective monitoring guide is missing the inventory handoff.'
            }
        }
        'scom_find_monitoring_inventory' {
            $inputSchema = $tool.inputSchema
            if ($inputSchema.additionalProperties -ne $false -or $inputSchema.required.Count -ne 0 -or
                $inputSchema.properties.Count -ne 6 -or $inputSchema.properties.match.default -cne 'exact' -or
                $inputSchema.properties.limit.default -ne 50 -or $inputSchema.properties.limit.minimum -ne 1 -or
                $inputSchema.properties.limit.maximum -ne 200 -or $detail.guide.limitations -notmatch '50.+1–200' -or
                $detail.guide.nextStep -notmatch 'scom_get_object_effective_monitoring\.objectId') {
                throw 'The inventory schema, limits or workflow handoff differ from the installed contract.'
            }
        }
        'scom_get_object' {
            if ($detail.guide.nextStep -notmatch 'counters\.computer\.id' -or
                $detail.guide.nextStep -notmatch 'foundBy' -or $detail.guide.nextStep -notmatch 'containment') {
                throw 'The computer lookup must preserve the distinction between hosting and containment.'
            }
        }
    }
}

$qualified = 'mcp__fastlab__scom_get_alert'
$reply = & $stdio @offline -Tool scom_get_help -Arguments @{ toolName = $qualified } | Out-String | ConvertFrom-Json -AsHashtable
if (-not $reply.isError -or $reply.structuredContent.requestedName -cne $qualified -or
    $reply.structuredContent.recovery -notmatch 'tools\[\]\.name' -or $reply.structuredContent.guide) {
    throw 'A client-qualified name should return the exact-name recovery instruction.'
}
Write-Output 'Passed six installed-guide checks and the client-qualified name recovery check.'
exit 0
