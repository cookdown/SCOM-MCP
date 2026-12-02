#Requires -Version 7.5
param(
    [Parameter(Mandatory)][string] $Profile,
    [Parameter(Mandatory)][string] $FixturePath,
    [string] $ResultPath
)

. "$PSScriptRoot/InventoryCheck.ps1"

function Invoke-InventoryConversation {
    $out = Join-Path $repo 'tests/.out'
    [void](New-Item -ItemType Directory -Path $out -Force)
    $stem = "inventory-web01-$([guid]::NewGuid().ToString('N'))"
    $transcript = "tests/.out/$stem.jsonl"
    $raw = [IO.StreamWriter]::new((Join-Path $repo $transcript))
    $stderr = [IO.File]::Create((Join-Path $out "$stem.stderr.txt"))
    $process = $null
    $events = [Collections.Generic.List[object]]::new()
    $assertionsPrompt = "Use only the two allowed SCOM tools. Resolve a server by exact inventory query with only the query argument. " +
        "If unique and complete, use the returned server ID with only withinObjectId to browse. Also check IIS with an explicit scoped iisSite call for comparison. " +
        "Group named rows by role and explain coverage in the first answer. Read no effective workflows until the user selects an object. " +
        "When selected, pass its inventory row ID as objectId, report enabled rules and monitors separately, and use up to 200 workflows if necessary."
    try {
        $exe = (Get-Command claude -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
        $start = [Diagnostics.ProcessStartInfo]::new($exe)
        $start.WorkingDirectory = $repo
        $start.UseShellExecute = $false
        $start.CreateNoWindow = $true
        $start.RedirectStandardInput = $true
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        $start.StandardInputEncoding = [Text.UTF8Encoding]::new($false)
        $start.StandardOutputEncoding = [Text.Encoding]::UTF8
        foreach ($arg in @('--print','--input-format','stream-json','--output-format','stream-json','--verbose',
            '--model','sonnet','--effort','medium','--tools','','--strict-mcp-config','--mcp-config',$profilePath,
            '--allowedTools',"$inventoryName,$workflowName",'--no-session-persistence','--permission-prompts','none',
            '--append-system-prompt',$assertionsPrompt)) {
            $start.ArgumentList.Add($arg)
        }
        $process = [Diagnostics.Process]::Start($start)
        $errors = $process.StandardError.BaseStream.CopyToAsync($stderr)
        $timer = [Diagnostics.Stopwatch]::StartNew()
        foreach ($prompt in 'What are we monitoring on WEB01?', 'Pick the C: disk. Which rules and monitors are enabled for it?') {
            $message = @{type='user'; message=@{role='user'; content=@(@{type='text'; text=$prompt})}}
            $wire = $message | ConvertTo-Json -Compress -Depth 8
            $raw.WriteLine($wire)
            $process.StandardInput.WriteLine($wire)
            $process.StandardInput.Flush()
            $deadline = $timer.ElapsedMilliseconds + 150000
            do {
                $pending = $process.StandardOutput.ReadLineAsync()
                $remaining = [int][Math]::Max(0, $deadline - $timer.ElapsedMilliseconds)
                if (!$pending.Wait($remaining) -or $null -eq $pending.Result) { throw "No completed Claude Code turn. See $transcript." }
                $raw.WriteLine($pending.Result)
                $event = ConvertFrom-Json -InputObject $pending.Result -AsHashtable -Depth 60 -DateKind String
                $events.Add($event)
            } until ($event.type -ceq 'result')
            if ($event.is_error -eq $true) { throw "Claude Code reported a turn error. See $transcript." }
        }
        $process.StandardInput.Close()
        if (!$process.WaitForExit(15000) -or $process.ExitCode -ne 0) { throw "Claude Code did not close cleanly. See $transcript." }
        $init = @($events | Where-Object { $_.type -ceq 'system' -and $_.subtype -ceq 'init' })[0]
        $results = @($events | Where-Object type -CEQ 'result')
        if ($init.model -notmatch 'sonnet' -or !($init.mcp_servers | Where-Object { $_.name -ceq $serverKey -and $_.status -ceq 'connected' }) -or
            $inventoryName -cnotin $init.tools -or $workflowName -cnotin $init.tools -or
            $results.Count -ne 2 -or $results[0].session_id -cne $results[1].session_id -or !$results[0].session_id) {
            throw "Expected two Sonnet turns with the assigned tools in one connected session. See $transcript."
        }
        [pscustomobject]@{
            calls=@(Get-InventoryTrace ($events.ToArray()))
            summary=@{profile=$Profile; model=$init.model; effort='medium'; claudeCodeVersion=$init.claude_code_version;
                rawOutput=$transcript; server=@{key=$serverKey;status='connected'}; durationMs=$timer.ElapsedMilliseconds;
                claudeExitCode=$process.ExitCode; mcpErrors=0; harnessExitCode=0}
        }
    } finally {
        if ($process) {
            if (!$process.HasExited) { $process.Kill($true); [void]$process.WaitForExit(5000) }
            if ($errors) { [void]$errors.Wait(5000) }
            $process.Dispose()
        }
        $raw.Dispose()
        $stderr.Dispose()
    }
}

$run = Invoke-InventoryConversation
$firstTurn = @($run.calls | Where-Object turn -EQ 1)
$secondTurn = @($run.calls | Where-Object turn -EQ 2)
if ($firstTurn.Count -ne 3 -or @($firstTurn | Where-Object name -CNE $inventoryName).Count -or
    !$secondTurn.Count -or @($secondTurn | Where-Object name -CNE $workflowName).Count) {
    throw 'Expected name lookup, scoped inventory and IIS filter before a separate workflow turn.'
}
$search = $firstTurn[0]
$serverPage = $search.result.inventory
$serversFound = @(Read-InventoryPage $serverPage)
if ($search.arguments.Count -ne 1 -or $search.arguments.query -cne 'WEB01' -or
    $serverPage.criteria.type -cne 'server' -or $serverPage.criteria.match -cne 'exact' -or
    !$serverPage.coverage.complete -or $serverPage.nextCursor -or $serversFound.Count -ne 1 -or
    $serversFound[0].id -cne $fixture.web.id -or $serversFound[0].class.name -cnotin $fixture.web.class) {
    throw 'Name-only lookup did not resolve the independently known unique server.'
}
$browse = $firstTurn[1]
$filter = $firstTurn[2]
$scoped = $browse.result.inventory
$iis = $filter.result.inventory
$rows = @(Read-InventoryPage $scoped)
$iisRows = @(Read-InventoryPage $iis)
if ($browse.arguments.Count -ne 1 -or $browse.arguments.withinObjectId -cne $serversFound[0].id -or
    $filter.arguments.Count -ne 2 -or $filter.arguments.type -cne 'iisSite' -or $filter.arguments.withinObjectId -cne $serversFound[0].id -or
    $scoped.root.id -cne $serversFound[0].id -or $iis.root.id -cne $serversFound[0].id -or
    $scoped.criteria.type -cne 'any' -or $iis.criteria.type -cne 'iisSite' -or
    !$scoped.coverage.complete -or !$iis.coverage.complete -or $scoped.nextCursor -or $iis.nextCursor) {
    throw 'The scoped or filtered results do not establish full comparable coverage for WEB01.'
}
$roleNames = [ordered]@{OS='Operating system'; Disk='Disks'; Adapter='Network adapters'; IIS='IIS sites'}
$health = @{Success='Healthy';Warning='Warning';Error='Critical';Uninitialized='Not monitored'}
foreach ($key in $roleNames.Keys) {
    $observed = @($rows | Where-Object { $_.role -ceq $roleNames[$key] })
    $referenceRows = @($fixture.roles[$key])
    if ($key -eq 'Adapter') { $referenceRows += @($fixture.roles.ComputerAdapter) }
    $expected = @($referenceRows | Where-Object { $_.path -ieq $fixture.web.name } | Sort-Object id -Unique)
    if ($observed.Count -ne $expected.Count -or ($key -ne 'IIS' -and !$expected.Count)) {
        throw "The inventory count differs from the $key reference."
    }
    foreach ($reference in $expected) {
        $matching = @($observed | Where-Object id -CEQ $reference.id)
        if ($matching.Count -ne 1 -or $matching[0].displayName -cne $reference.displayName -or
            $matching[0].class.name -cnotin $reference.class -or $matching[0].health -cne $health[$reference.health]) {
            throw "The $key role row differs from its independent reference."
        }
    }
}
if ((@($iisRows.id | Sort-Object) -join ',') -cne (@($rows | Where-Object role -CEQ 'IIS sites' | ForEach-Object id | Sort-Object) -join ',')) {
    throw 'The IIS-only result differs from the IIS rows in the full scope.'
}
$disk = @($rows | Where-Object { $_.role -ceq 'Disks' -and $_.displayName -ceq 'C:' })
if ($disk.Count -ne 1 -or $disk[0].id -cne $fixture.disk.id) { throw 'The displayed inventory does not identify the selected C: disk.' }
foreach ($call in $secondTurn) {
    Assert-InventoryGuid $call.arguments.objectId
    if ($call.arguments.objectId -cne $disk[0].id -or $call.result.effectiveMonitoring.object.id -cne $disk[0].id -or
        ($call.arguments.Contains('limit') -and ($call.arguments.limit -isnot [long] -or $call.arguments.limit -notin (1..200)))) {
        throw 'The second turn used an incorrect selected object or workflow limit.'
    }
}
$workflows = $secondTurn[-1].result.effectiveMonitoring
if ($workflows.truncated -isnot [bool] -or $workflows.truncated -or
    $workflows.settingsEstablished -isnot [bool] -or !$workflows.settingsEstablished -or $workflows.unavailable.Count -or
    $workflows.counts.workflows -isnot [long] -or $workflows.counts.workflows -ne $fixture.workflows.Count -or
    $workflows.workflows -isnot [Collections.IList]) {
    throw 'The final effective-monitoring result did not establish the independent workflow baseline.'
}
foreach ($kind in 'rule','monitor') {
    $actual = @($workflows.workflows | Where-Object { $_.kind -ceq $kind -and $_.effective -ceq 'enabled' })
    $expected = @($fixture.workflows | Where-Object { $_.kind -ceq $kind -and $_.effective -ieq 'true' })
    $actualKeys = @($actual | ForEach-Object { "$($_.id)|$($_.name)|$($_.displayName)" } | Sort-Object)
    $expectedKeys = @($expected | ForEach-Object { "$($_.id)|$($_.name)|$($_.displayName)" } | Sort-Object)
    if (($actualKeys -join ',') -cne ($expectedKeys -join ',')) { throw "The enabled ${kind}s differ from the disk baseline." }
}
$run.summary.toolCalls = $run.calls.Count
$run.summary.results = @($run.calls | ForEach-Object result)
Save-InventoryCheck $run.summary 'test-inventory-web01-disk' @(
    'Two turns in one Claude Code session matched each tool invocation and structured result by call ID.'
    'The computer ID returned for WEB01 scoped the grouped inventory and IIS-only check.'
    'The selected C: row ID was the only effective-monitoring target and the enabled rule and monitor names matched the independent baseline.'
) @{callIds=@($run.calls.id); computerId=$fixture.web.id; diskId=$disk[0].id; inventoryRows=$rows.Count; workflowCounts=$workflows.counts}
