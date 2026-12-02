$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
$tool = 'scom_get_management_group_status'
. "$root/tests/ScomMcpLabProfile.ps1"
$runtime = (Resolve-Path "$root/src/CookdownCommunity.Scom.Mcp.Host/bin/Release/net48").Path
$hostPath = Join-Path $runtime 'cookdown-scom-mcp.exe'
$hostSha256 = (Get-FileHash -LiteralPath $hostPath).Hash
$productVersion = (Get-Item -LiteralPath $hostPath).VersionInfo.ProductVersion
$buildRevision = ($productVersion -split '\+', 2)[1]
if ($buildRevision -cnotmatch '^[0-9a-f]{40}$') { throw 'The Release host must identify its source commit.' }
$profilePath = "$root/.claude/scom-$Profile.json"
$baselineConfig = Get-ScomMcpLabProfile $Profile
$profileCommand = if ([IO.Path]::IsPathRooted($baselineConfig.command)) { $baselineConfig.command }
    else { Join-Path $root $baselineConfig.command }
if ((Resolve-Path -LiteralPath $profileCommand).Path -ine $hostPath) {
    throw 'The normal fixture profile must use the Release host in this worktree.'
}
if (!$FixturePath) { $FixturePath = "$root/tests/fixtures/local/expected-management-group-status.json" }

function Assert-StatusValue($Actual, $Expected, [string] $Label) {
    if ($Expected -is [Collections.IDictionary]) {
        if ($Actual -isnot [Collections.IDictionary] -or $Actual.Count -ne $Expected.Count) {
            throw "$Label has an unexpected JSON object shape."
        }
        foreach ($key in $Expected.Keys) {
            if ($Actual.Keys -cnotcontains $key) { throw "$Label.$key is absent." }
            Assert-StatusValue $Actual[$key] $Expected[$key] "$Label.$key"
        }
    } elseif ($Expected -is [Collections.IList]) {
        if ($Actual -isnot [Collections.IList] -or $Actual.Count -ne $Expected.Count) {
            throw "$Label has an unexpected array size or JSON type."
        }
        for ($i = 0; $i -lt $Expected.Count; $i++) { Assert-StatusValue $Actual[$i] $Expected[$i] "$Label[$i]" }
    } elseif ($null -eq $Expected) {
        if ($null -ne $Actual) { throw "$Label must be null." }
    } elseif ($Actual -isnot $Expected.GetType() -or $Actual -cne $Expected) {
        throw "$Label differs in JSON type or value."
    }
}

function Read-StatusFixture([switch] $Save) {
    $argsForRecorder = @('-NoProfile', '-NonInteractive', '-File', "$PSScriptRoot/Get-ManagementGroupStatusFixture.ps1", '-Profile', $Profile)
    if ($Save) { $argsForRecorder += @('-OutputPath', $FixturePath) }
    $raw = & "$env:WINDIR/System32/WindowsPowerShell/v1.0/powershell.exe" @argsForRecorder
    if ($LASTEXITCODE -ne 0) { throw 'The independent SDK recorder failed.' }
    $fixture = $raw | Out-String | ConvertFrom-Json -AsHashtable -DateKind String
    $maintenance = @($fixture.agentEvidence | Where-Object { $_.inMaintenance -eq $true -and
        $_.isAvailable -eq $true -and $_.state -ceq 'Uninitialized' })
    if ($fixture.profile -cne $Profile -or !$fixture.group -or !$fixture.identity -or
        !$fixture.managementServers.Count -or !$maintenance.Count) { throw 'The active maintenance fixture did not qualify.' }
    $fixture
}

function Invoke-ManagementGroupStatusCheck([string] $ClientProfile, [string] $Kind) {
    for ($attempt = 1; $attempt -le 2; $attempt++) {
        $before = Read-StatusFixture -Save
        $arguments = if ($Kind -eq 'Filter') { @{ managementServer = $before.managementServers[0].displayName } } else { @{} }
        $wire = ConvertTo-Json -InputObject $arguments -Compress
        $prompt = "Call $tool exactly once with this exact JSON object: $wire. Use the exact key names, include no other keys, and stop after that call."
        $run = & "$root/tests/Invoke-McpTest.ps1" -Profile $ClientProfile -Tool $tool -Prompt $prompt |
            Out-String | ConvertFrom-Json -DateKind String
        $after = Read-StatusFixture
        try {
            foreach ($key in 'profile', 'group', 'identity', 'managementServers', 'agents', 'agentEvidence', 'serverEvidence') {
                Assert-StatusValue $after[$key] $before[$key] "Independent bracket.$key"
            }
        } catch {
            # The selective launcher is single-use. Its caller supplies a fresh receipt for a repeat.
            if ($attempt -eq 2 -or $Kind -eq 'Unavailable') { throw }
            continue
        }
        break
    }
    $expectedErrors = if ($Kind -eq 'Filter') { 1 } else { 0 }
    if ($run.harnessExitCode -ne 0 -or $run.mcpErrors -ne $expectedErrors -or $run.toolCalls -ne 1) {
        throw "Reference client harness did not complete the target call ($($run.failure)). See ignored output."
    }
    $events = @(Get-Content -LiteralPath (Join-Path $root $run.rawOutput) | ForEach-Object {
        ConvertFrom-Json -InputObject $_ -AsHashtable -Depth 70 -DateKind String
    })
    $calls = @($events | Where-Object type -CEQ 'assistant' | ForEach-Object { $_.message.content } | Where-Object type -CEQ 'tool_use')
    if ($calls.Count -ne 1 -or $calls[0].name -cne "mcp__$($run.server.key)__$tool" -or !$calls[0].id) {
        throw 'Expected exactly one target tool call with its call ID.'
    }
    $call = $calls[0]
    Assert-StatusValue $call.input $arguments 'Recorded arguments'
    $eventsForCall = @($events | Where-Object { $_.type -ceq 'user' -and $_.message.content.tool_use_id -ccontains $call.id })
    if ($eventsForCall.Count -ne 1) { throw 'Missing or ambiguous result event.' }
    $event = $eventsForCall[0]
    $item = @($event.message.content | Where-Object { $_.type -ceq 'tool_result' -and $_.tool_use_id -ceq $call.id })
    if ($item.Count -ne 1 -or ($item[0].is_error -eq $true) -ne ($expectedErrors -eq 1)) {
        throw 'Unexpected MCP result error flag.'
    }
    $result = $event.tool_use_result.structuredContent
    if ($null -eq $result) {
        $content = $item[0].content
        $text = if ($content -is [string]) { $content } else { ($content | Where-Object type -CEQ 'text').text -join '' }
        $result = ConvertFrom-Json -InputObject $text -AsHashtable -DateKind String
    }
    @{ run=$run; callId=$call.id; input=$call.input; result=$result; before=$before; after=$after; isError=($expectedErrors -eq 1) }
}

function Save-ManagementGroupStatusCheck($Trace, [string] $Test, [string[]] $Assertions, [hashtable] $Details = @{}) {
    $Trace.run.results = @(@{ callId=$Trace.callId; input=$Trace.input; result=$Trace.result; isError=$Trace.isError })
    $notes = @{
        managementGroup = $Trace.before.group; identity = $Trace.before.identity
        checkedBeforeUtc = $Trace.before.recordedAtUtc; checkedAfterUtc = $Trace.after.recordedAtUtc
        hostSha256 = $hostSha256; revision = $buildRevision
    } + $Details
    $output = if ($ResultPath) { $ResultPath } else { "$PSScriptRoot/results/$Test.json" }
    & "$root/tests/Save-McpTestResult.ps1" -Summary $Trace.run -ProfilePath $profilePath -Test $Test -ResultPath $output -Assertions $Assertions -Notes $notes
}
