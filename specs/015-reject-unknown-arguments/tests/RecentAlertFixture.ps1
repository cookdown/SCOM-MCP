# Shared configuration and trace reading for the two retained checks.
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
. "$root/tests/ScomMcpLabProfile.ps1"
$tool = 'scom_list_recent_alerts'
$profilePath = "$root/.claude/scom-$Profile.json"
$config = Get-ScomMcpLabProfile $Profile
$build = New-ScomMcpLabProcessStartInfo $Profile
Push-Location -LiteralPath $root
try { $command = (Resolve-Path -LiteralPath $config.command).Path }
finally { Pop-Location }
if ($command -ine $build.FileName) { throw 'The Claude Code profile must launch the Release host in this worktree.' }

$expected = Get-Content -Raw -LiteralPath $FixturePath | ConvertFrom-Json -AsHashtable -DateKind String
$fixtureId = [guid]::Empty
if ($expected.profile -cne $Profile -or
    $expected.managementServer -cne $config.env['SCOM_Scom__ManagementServer'] -or
    -not $expected.managementGroup -or -not $expected.identity -or -not $expected.observedAt -or
    -not [guid]::TryParse($expected.alertId, [ref]$fixtureId) -or
    $expected.since -cnotmatch 'Z$' -or $expected.limit -isnot [long] -or $expected.limit -lt 1) {
    throw 'The independently observed fixture is incomplete or belongs to a different profile.'
}
$request = [ordered]@{ since = $expected.since; limit = $expected.limit }
$notes = @{
    fixture = $expected
    buildVersion = (Get-Item -LiteralPath $command).VersionInfo.ProductVersion
    hostSha256 = (Get-FileHash -LiteralPath $command).Hash
}

function Invoke-RecentAlertCheck([string] $Prompt) {
    $run = & "$root/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool $tool -Prompt $Prompt |
        Out-String | ConvertFrom-Json -DateKind String
    if ($run.harnessExitCode -ne 0) { throw "Claude Code harness failed ($($run.failure)). See ignored raw output." }
    $events = Get-Content -LiteralPath (Join-Path $root $run.rawOutput) | ForEach-Object {
        ConvertFrom-Json -InputObject $_ -AsHashtable -Depth 70 -DateKind String
    }
    $calls = @($events | Where-Object type -eq 'assistant' | ForEach-Object { $_.message.content } | Where-Object type -eq 'tool_use')
    $name = "mcp__$($run.server.key)__$tool"
    if (@($calls | Where-Object name -CNE $name).Count -gt 0) { throw 'Claude invoked another tool.' }
    @{ run = $run; calls = $calls; replies = @($events | Where-Object type -eq 'user') }
}

function Assert-RecentAlertInput($InputObject, [int] $Count) {
    if ($InputObject.Count -ne $Count -or $InputObject.since -cne $request.since -or
        $InputObject.limit -isnot [long] -or $InputObject.limit -ne $request.limit) {
        throw 'The recorded call did not use the configured recent-alert fixture arguments.'
    }
}
