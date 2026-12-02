# Dot-sourced by the three story 028 checks. One Claude Code session (Sonnet, medium effort) makes the
# listed calls through the fault host, so all of them reach one server process. Pass or fail comes
# from the structured results only.
. "$PSScriptRoot/ConnectionRecoveryLab.ps1"
$hostPath = Resolve-ScomMcpLabHostExecutable $HostExecutable $ExpectedSha256
$runtime = Split-Path -Parent $hostPath
$hostSha256 = (Get-FileHash -LiteralPath $hostPath).Hash
$buildRevision = (((Get-Item -LiteralPath $hostPath).VersionInfo.ProductVersion) -split '\+', 2)[1]
if ($buildRevision -cnotmatch '^[0-9a-f]{40}$') { throw 'The Release host must identify its source commit.' }
# The recovery code is in the Adapter, so its bytes are identified too, with the Core library they share.
$runtimeSha256 = [ordered]@{}
foreach ($file in 'cookdown-scom-mcp.exe', 'CookdownCommunity.Scom.Mcp.Adapter.dll', 'CookdownCommunity.Scom.Mcp.Core.dll') {
    $runtimeSha256[$file] = (Get-FileHash -LiteralPath (Join-Path $runtime $file)).Hash
}
$adapterSymbols = Join-Path $runtime 'CookdownCommunity.Scom.Mcp.Adapter.pdb'
if (Test-Path -LiteralPath $adapterSymbols -PathType Leaf) {
    $runtimeSha256['CookdownCommunity.Scom.Mcp.Adapter.pdb'] = (Get-FileHash -LiteralPath $adapterSymbols).Hash
}

function Invoke-RecoveryCheck([string] $Profile, [string] $Fault, [int] $FaultBefore, [string[]] $Calls, [string] $Tool = 'scom_find_management_packs') {
    if ($Fault -like 'Dispose*' -and -not (Test-Path -LiteralPath $adapterSymbols -PathType Leaf)) {
        throw 'Debugger fault injection requires the Adapter PDB from the same build as the selected host.'
    }
    $lab = Get-ConnectionRecoveryLab $Profile
    $name = 'connection-recovery-' + [guid]::NewGuid().ToString('N')
    $scratch = "$root/tests/.out/$name"
    [void](New-Item -ItemType Directory -Path $scratch)
    $manifest = "$scratch/frozen-runtime.json"
    New-FrozenRuntimeManifest $runtime $manifest
    $checkStarted = Get-Date
    $launcherArguments = @('-NoProfile', '-NonInteractive', '-File', "$PSScriptRoot/Start-ConnectionRecoveryFaultHost.ps1",
        '-Profile', $Profile, '-FrozenManifest', $manifest, '-Scratch', $scratch, '-Fault', $Fault, '-FaultBefore', [string]$FaultBefore,
        '-HostExecutable', $hostPath, '-ExpectedSha256', $hostSha256)
    if ($EnableWrites) { $launcherArguments += '-EnableWrites' }
    if ($DisableDataWarehouse) { $launcherArguments += '-DisableDataWarehouse' }
    $config = @{ mcpServers = @{ 'cookdown-scom-mcp' = @{
        command = (Get-Process -Id $PID).Path
        args = $launcherArguments
    } } }
    $configPath = "$root/.claude/scom-$name.json"
    $numbered = for ($i = 0; $i -lt $Calls.Count; $i++) { "$($i + 1). $($Calls[$i])" }
    $prompt = "Make exactly $($Calls.Count) tool calls, one at a time, in this order, waiting for each result before the next. " +
        "Use exactly the arguments given and no other keys.`n" + ($numbered -join "`n") +
        "`nMake every call even if an earlier call returns an error or takes a long time. Then stop."
    $priorTimeout = $env:MCP_TOOL_TIMEOUT
    try {
        [IO.File]::WriteAllText($configPath, ($config | ConvertTo-Json -Depth 6))
        # A recovery can hold a call for up to a minute (spec FR-012); keep the client's tool timeout above it.
        $env:MCP_TOOL_TIMEOUT = '150000'
        $run = & "$root/tests/Invoke-McpTest.ps1" -Profile $name -Tool $Tool -AlsoAllow scom_test_connection -Prompt $prompt |
            Out-String | ConvertFrom-Json -DateKind String
    } finally {
        $env:MCP_TOOL_TIMEOUT = $priorTimeout
        Remove-Item -LiteralPath $configPath -ErrorAction SilentlyContinue
        # Handback, whatever happened: no owned IDE left, OMSDK running, an independent connect succeeding.
        $ideLeft = $false
        if (Test-Path -LiteralPath "$scratch/owned-ide.txt") {
            $ide = Get-Process -Id ([int](Get-Content -LiteralPath "$scratch/owned-ide.txt" -Raw)) -ErrorAction SilentlyContinue
            # Only the IDE this check started: same name and started after the check.
            if ($ide -and $ide.ProcessName -ceq 'devenv' -and $ide.StartTime -ge $checkStarted) {
                if (!$ide.WaitForExit(10000)) { $ide.Kill(); [void]$ide.WaitForExit(4000) }
                $ideLeft = !$ide.HasExited
            }
        }
        Invoke-LabService $lab Start
        $handback = [ordered]@{ services = Get-LabServices $lab; canary = Wait-LabCanary $lab; ideStillRunning = $ideLeft }
    }
    if ($run.claudeExitCode -ne 0 -or $run.server.status -cne 'connected' -or [string]$run.model -notmatch 'sonnet' -or $run.harnessExitCode -notin 0) {
        throw "The reference client did not complete the session ($($run.failure)). See $($run.rawOutput)."
    }
    $events = @(Get-Content -LiteralPath (Join-Path $root $run.rawOutput) | ForEach-Object {
        ConvertFrom-Json -InputObject $_ -AsHashtable -Depth 80 -DateKind String
    })
    $uses = @($events | Where-Object type -CEQ 'assistant' | ForEach-Object { $_.message.content } | Where-Object type -CEQ 'tool_use')
    $timing = @(Get-Content -LiteralPath "$scratch/calls.json" -Raw | ConvertFrom-Json -AsHashtable -DateKind String | Sort-Object { [int]$_.index })
    if ($timing.Count -ne $uses.Count) { throw "The relay saw $($timing.Count) tool calls; the client made $($uses.Count)." }
    $made = for ($i = 0; $i -lt $uses.Count; $i++) {
        $use = $uses[$i]
        $event = @($events | Where-Object { $_.type -ceq 'user' -and $_.message.content.tool_use_id -ccontains $use.id })
        if ($event.Count -ne 1) { throw "Call $($i + 1) has no single result event." }
        $item = @($event[0].message.content | Where-Object { $_.type -ceq 'tool_result' -and $_.tool_use_id -ceq $use.id })
        $result = $event[0].tool_use_result.structuredContent
        if ($null -eq $result) {
            $content = $item[0].content
            $text = if ($content -is [string]) { $content } else { ($content | Where-Object type -CEQ 'text').text -join '' }
            $result = ConvertFrom-Json -InputObject $text -AsHashtable -DateKind String
        }
        $time = $timing[$i]
        if ($time.tool -cne $use.name -and $time.tool -cne ($use.name -replace '^mcp__cookdown-scom-mcp__', '')) { throw "Relay call $($i + 1) was $($time.tool), not $($use.name)." }
        $ms = if ($time -and $time.respondedUtc) { [int]([DateTime]::Parse($time.respondedUtc).ToUniversalTime() - [DateTime]::Parse($time.requestedUtc).ToUniversalTime()).TotalMilliseconds } else { $null }
        [ordered]@{ tool = ($use.name -replace '^mcp__cookdown-scom-mcp__', ''); input = $use.input; result = $result; isError = ($item[0].is_error -eq $true); ms = $ms }
    }
    [pscustomobject]@{
        Lab = $lab; Run = $run; Calls = @($made); Scratch = $scratch
        Fault = (Get-Content -LiteralPath "$scratch/fault.json" -Raw | ConvertFrom-Json -AsHashtable -DateKind String)
        Handback = $handback
        Stderr = @(Get-Content -LiteralPath "$scratch/host.stderr.txt" | Where-Object { $_ -match 'cookdown-scom-mcp: ' })
        Disposal = if (Test-Path "$scratch/disposed.json") { Get-Content "$scratch/disposed.json" -Raw | ConvertFrom-Json -AsHashtable -DateKind String } else { $null }
    }
}

function Assert-That([bool] $Condition, [string] $Message) { if (!$Condition) { throw "Check failed: $Message" } }

function Assert-Blank($Call, [string] $Label) {
    Assert-That ($null -eq $Call.input -or ($Call.input.Keys | Measure-Object).Count -eq 0) "$Label was not a blank query"
}

# SC-002: no DOMAIN\user other than identity A anywhere in the result. ConvertTo-Json writes one
# backslash as two, so the pattern matches two.
function Assert-OnlyIdentity($Value, $Lab, [string] $Label) {
    $json = $Value | ConvertTo-Json -Depth 10
    $named = [regex]::Matches($json, '(?<![A-Za-z0-9._-])[A-Za-z0-9._-]+\\\\[A-Za-z0-9._$-]+') | ForEach-Object { $_.Value -replace '\\\\', '\' }
    $others = @($named | Where-Object { $_ -ine $Lab.Identity })
    Assert-That ($others.Count -eq 0) "$Label names another DOMAIN\user: $($others -join ', ')"
}

function Assert-CallShape($Trace, [string[]] $Tools) {
    Assert-That (@(Get-Content -LiteralPath "$($Trace.Scratch)/owned-host.txt").Count -eq 1) 'more than one server process answered the calls'
    Assert-That ($Trace.Calls.Count -eq $Tools.Count) "expected $($Tools.Count) calls, saw $($Trace.Calls.Count)"
    for ($i = 0; $i -lt $Tools.Count; $i++) {
        Assert-That ($Trace.Calls[$i].tool -ceq $Tools[$i]) "call $($i + 1) was $($Trace.Calls[$i].tool), not $($Tools[$i])"
        Assert-That (!$Trace.Calls[$i].isError) "call $($i + 1) was an MCP error"
    }
    Assert-That ($Trace.Handback.canary.ok -eq $true -and $Trace.Handback.services -match 'OMSDK=Running' -and !$Trace.Handback.ideStillRunning) 'the lab was not handed back with OMSDK running, an independent connect and no owned IDE'
}

function Assert-Connected($Call, $Lab, [int] $Reconnects, [string] $Label) {
    $r = $Call.result
    Assert-That ($r.isConnected -is [bool] -and $r.isConnected) "$Label isConnected is not JSON true"
    Assert-That ([string]::Equals($r.identity, $Lab.Identity, [StringComparison]::OrdinalIgnoreCase)) "$Label identity '$($r.identity)' is not A"
    Assert-That ($r.reconnects -is [long] -or $r.reconnects -is [int]) "$Label reconnects is not an integer"
    if ($Reconnects -ge 0) { Assert-That ($r.reconnects -eq $Reconnects) "$Label reconnects is $($r.reconnects), not $Reconnects" }
}

function Save-RecoveryCheck($Trace, [string] $Test, [string[]] $Assertions, [hashtable] $Details) {
    $Trace.Run.results = @($Trace.Calls)
    # The harness counts calls of its named tool only; these count every call the check made.
    $Trace.Run.toolCalls = $Trace.Calls.Count
    $Trace.Run.mcpErrors = @($Trace.Calls | Where-Object isError).Count
    $notes = @{
        identity = $Trace.Lab.Identity; revision = $buildRevision; hostSha256 = $hostSha256; runtimeSha256 = $runtimeSha256
        hostProcessIds = @(Get-Content -LiteralPath "$($Trace.Scratch)/owned-host.txt")
        fault = $Trace.Fault; handback = $Trace.Handback; serverStderr = $Trace.Stderr; callMs = @($Trace.Calls | ForEach-Object { $_.ms })
    } + $Details
    & "$root/tests/Save-McpTestResult.ps1" -Summary $Trace.Run -ProfilePath "$root/.claude/scom-$($Trace.Lab.Profile).json" -Test $Test `
        -ResultPath "$PSScriptRoot/results/$Test.json" -Assertions $Assertions -Notes $notes
}
