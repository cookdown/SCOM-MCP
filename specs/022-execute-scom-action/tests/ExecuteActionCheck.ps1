# Shared by the two retained story 022 checks. These scripts require PowerShell 7.5.
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')).Path
. "$root/tests/ScomMcpLabProfile.ps1"
$tool = 'scom_execute_action'
$profileFile = Join-Path $root ".claude/scom-$Profile.json"
if (!$FixturePath) { $FixturePath = Join-Path $root 'tests/fixtures/local/expected-execute-action.json' }
$fixture = Get-Content -LiteralPath $FixturePath -Raw | ConvertFrom-Json -AsHashtable -Depth 20 -DateKind String
if ($fixture.profile -cne $Profile -or $fixture.packVersion -cne '1.0.2.0' -or !$fixture.kept.alertId) {
    throw 'The fixture snapshot did not qualify.'
}
try {
    $sourceProfile = Get-Content -LiteralPath $profileFile -Raw | ConvertFrom-Json -AsHashtable
    if ($sourceProfile.mcpServers.Count -ne 1) { throw }
    $mcpServerKey = @($sourceProfile.mcpServers.Keys)[0]
    $profileServer = $sourceProfile.mcpServers[$mcpServerKey]
    $expectedIdentity = $profileServer.env.SCOM_USERNAME
    if (!$expectedIdentity -or $expectedIdentity -ine $fixture.identity) { throw }
} catch {
    throw 'The profile must name the recorded SCOM account.'
}
if ($HostExecutable -or $ExpectedSha256) {
    $hostPath = Resolve-ScomMcpLabHostExecutable $HostExecutable $ExpectedSha256
} else {
    $launchPath = $profileServer.command
    if (![IO.Path]::IsPathRooted($launchPath)) { $launchPath = Join-Path $root $launchPath }
    $hostPath = (Resolve-Path -LiteralPath $launchPath).Path
    if ((Split-Path -Leaf $hostPath) -cne 'cookdown-scom-mcp.exe') { throw 'The profile must launch the reviewed Release host.' }
}
$profileArguments = @(Get-ScomMcpLabHostArguments $profileServer -EnableWrites:$EnableWrites -DisableDataWarehouse:$DisableDataWarehouse)
if (-not (Test-ScomMcpLabWritesEnabled $profileArguments)) { throw 'Use -EnableWrites or explicitly enable writes in the profile for story 022.' }
$revision = ((Get-Item -LiteralPath $hostPath).VersionInfo.ProductVersion -split '\+', 2)[1]
if ($revision -cnotmatch '^[a-f0-9]{40}$') { throw 'The Release host must identify its source revision.' }

function New-ActionPrivateDirectory {
    $parent = Join-Path $root 'tests/.out'
    [void][IO.Directory]::CreateDirectory($parent)
    $path = Join-Path $parent ('story-022-private-' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($path)
    try {
        $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User
        $acl = [Security.AccessControl.DirectorySecurity]::new()
        $acl.SetOwner($sid)
        $acl.SetAccessRuleProtection($true, $false)
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid, 'FullControl',
            'ContainerInherit,ObjectInherit', 'None', 'Allow'))
        Set-Acl -LiteralPath $path -AclObject $acl
        $path
    } catch {
        [IO.Directory]::Delete($path, $false)
        throw 'Could not establish a private story 022 scratch directory.'
    }
}

function Assert-ActionDeployment([switch] $After) {
    $runtime = Split-Path -Parent $hostPath
    $manifest = @(Get-Content -LiteralPath $FrozenManifest -Raw | ConvertFrom-Json -AsHashtable)
    $files = @(Get-ChildItem -LiteralPath $runtime -File -Recurse)
    if (!$manifest.Count -or $files.Count -ne $manifest.Count) { throw 'Frozen deployment inventory differs.' }
    foreach ($file in $files) {
        $relative = [IO.Path]::GetRelativePath($runtime, $file.FullName).Replace('\','/')
        $rows = @($manifest | Where-Object { $_.path.Replace('\','/') -ieq $relative })
        if ($rows.Count -ne 1) { throw 'A frozen runtime file is missing from its manifest.' }
        $entry = $rows[0]
        if ((Get-FileHash -LiteralPath $file.FullName).Hash -ceq $entry.sha256) { continue }
        if (!$After -or $relative -cne 'cookdown-scom-mcp.exe.config') { throw 'Frozen runtime bytes differ.' }

        $referenceDir = $FrozenManifest -replace '\.manifest\.json$',''
        $original = Join-Path $referenceDir $entry.path
        if ((Get-FileHash -LiteralPath $original).Hash -cne $entry.sha256) { throw 'The immutable configuration differs.' }
        [xml]$source = Get-Content -LiteralPath $original -Raw
        [xml]$observed = Get-Content -LiteralPath $file.FullName -Raw
        $uri = $observed.DocumentElement.SelectSingleNode('uri')
        if (!$uri -or $uri.OuterXml -cne '<uri><iriParsing enabled="true" /></uri>') { throw 'Unexpected generated config change.' }
        [void]$observed.DocumentElement.RemoveChild($uri)
        if ($observed.DocumentElement.OuterXml -cne $source.DocumentElement.OuterXml) { throw 'Generated config changed beyond IRI parsing.' }
        [IO.File]::Copy($original, $file.FullName, $true)
        if ((Get-FileHash -LiteralPath $file.FullName).Hash -cne $entry.sha256) { throw 'The generated configuration was not restored.' }
    }
}

function Read-ActionSnapshot([string] $SecondName, [string] $EventId) {
    $argsForRecorder = @('-NoProfile','-NonInteractive','-File',"$PSScriptRoot/Get-ExecuteActionFixture.ps1",'-Profile',$Profile)
    if ($SecondName) { $argsForRecorder += @('-SecondObjectName',$SecondName) }
    if ($EventId) { $argsForRecorder += @('-OriginalSecondEventId',$EventId) }
    $raw = & "$env:WINDIR/System32/WindowsPowerShell/v1.0/powershell.exe" @argsForRecorder 2>$null
    if ($LASTEXITCODE -ne 0) { throw 'Independent fixture snapshot failed.' }
    $snapshot = $raw | Out-String | ConvertFrom-Json -AsHashtable -Depth 20 -DateKind String
    if ($snapshot.group -cne $fixture.group -or $snapshot.identity -ine $expectedIdentity -or
        $snapshot.packVersion -cne $fixture.packVersion -or $snapshot.kept.objectId -ine $fixture.kept.objectId -or
        $snapshot.kept.alertId -ine $fixture.kept.alertId -or $snapshot.kept.actionEvent.id -ine $fixture.kept.actionEvent.id) {
        throw 'The independently observed fixture changed.'
    }
    foreach ($field in 'taskId','diagnosticId','standaloneDiagnosticId','recoveryId','resettingRecoveryId','chainedRecoveryId') {
        if ($snapshot[$field] -ine $fixture[$field]) { throw 'A fixture action ID changed.' }
    }
    $snapshot
}

function Invoke-ActionCheck([string] $Name, [System.Collections.IDictionary] $Arguments) {
    Assert-ActionDeployment
    $temp = New-ActionPrivateDirectory
    try {
        [void][IO.Directory]::CreateDirectory((Join-Path $temp 'tests'))
        [void][IO.Directory]::CreateDirectory((Join-Path $temp '.claude'))
        Copy-Item -LiteralPath "$root/tests/Invoke-McpTest.ps1" -Destination "$temp/tests/Invoke-McpTest.ps1"
        $actualProfile = @{ command=$hostPath; args=$profileArguments; env=$profileServer.env; expectedTool=$Name }
        $actualProfile | ConvertTo-Json -Depth 15 | Set-Content -LiteralPath "$temp/server.json" -Encoding utf8
        $wire = ConvertTo-Json -InputObject $Arguments -Compress
        ConvertTo-SecureString $wire -AsPlainText -Force | Export-Clixml -LiteralPath "$temp/expected.xml"
        $launcher = @{
            command = (Get-Process -Id $PID).Path
            args = @('-NoProfile','-NonInteractive','-File',"$PSScriptRoot/Start-ExecuteActionCheckHost.ps1",'-Scratch',$temp)
        }
        @{ mcpServers=@{ $mcpServerKey=$launcher } } | ConvertTo-Json -Depth 10 |
            Set-Content -LiteralPath "$temp/.claude/scom-$Profile.json" -Encoding utf8
        $prompt = "Call $Name exactly once with this exact JSON object: $wire. Send no other keys or calls. End with a short acknowledgement and do not quote the request, result, preview token or output."
        $before = [DateTime]::UtcNow
        try {
            $summary = & "$temp/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool $Name -Prompt $prompt 2>$null |
                Out-String | ConvertFrom-Json -AsHashtable -Depth 60 -DateKind String
        } catch { throw 'The reference client did not return a usable receipt.' }
        $after = [DateTime]::UtcNow
        if ($summary.harnessExitCode -ne 0 -or $summary.mcpErrors -ne 0 -or $summary.toolCalls -ne 1) {
            throw 'The reference client did not complete exactly one permitted tool call.'
        }

        $rawPath = Join-Path $temp $summary.rawOutput
        try {
            $events = @(Get-Content -LiteralPath $rawPath | ForEach-Object {
                ConvertFrom-Json -InputObject $_ -AsHashtable -Depth 70 -DateKind String
            })
            $calls = @($events | Where-Object type -ceq 'assistant' | ForEach-Object { $_.message.content } | Where-Object type -ceq 'tool_use')
            if ($calls.Count -ne 1 -or $calls[0].name -cne "mcp__${mcpServerKey}__$Name") { throw }
            $call = $calls[0]
            if ($call.input.Count -ne $Arguments.Count) { throw }
            foreach ($key in $Arguments.Keys) {
                if (!$call.input.Contains($key) -or $call.input[$key].GetType() -ne $Arguments[$key].GetType() -or
                    $call.input[$key] -cne $Arguments[$key]) { throw }
            }
            $reply = @($events | Where-Object { $_.type -ceq 'user' -and $_.message.content.tool_use_id -ccontains $call.id })
            if ($reply.Count -ne 1) { throw }
            $item = @($reply[0].message.content | Where-Object { $_.type -ceq 'tool_result' -and $_.tool_use_id -ceq $call.id })
            if ($item.Count -ne 1 -or $item[0].is_error) { throw }
            $result = $reply[0].tool_use_result.structuredContent
            if ($null -eq $result) { $result = $summary.results[0] }
            if ($result -isnot [System.Collections.IDictionary]) { throw }
        } catch { throw 'The reference client receipt did not match the exact permitted request and structured result.' }

        $timing = $null
        $timingFile = Join-Path $temp 'timing.json'
        if (Test-Path -LiteralPath $timingFile -PathType Leaf) {
            $timing = Get-Content -LiteralPath $timingFile -Raw | ConvertFrom-Json -AsHashtable
        }
        @{
            result=$result; before=$before; after=$after; clientVersion=$summary.claudeCodeVersion
            model=$summary.model; durationMs=$summary.durationMs; timing=$timing
        }
    } finally {
        if ([IO.Directory]::Exists($temp)) { [IO.Directory]::Delete($temp, $true) }
        Assert-ActionDeployment -After
    }
}

function Assert-ActionPreview($Trace, [string] $Kind, [string] $ActionId, $Target) {
    $preview = $Trace.result.preview
    $definition = @($fixture.actionDefinitions | Where-Object id -ieq $ActionId)
    if ($Trace.result.Count -ne 1 -or !$preview -or $definition.Count -ne 1 -or
        $preview.action.kind -cne $Kind -or $preview.action.id -ine $ActionId -or
        $preview.action.name -cne $definition[0].name -or $preview.action.displayName -cne $definition[0].displayName -or
        $preview.action.disabled -isnot [bool] -or $preview.action.disabled -ne $definition[0].disabled -or
        $preview.action.managementPack.name -cne 'Cookdown.Lab.AlertActions' -or $preview.action.managementPack.sealed -ne $false -or
        $preview.object.id -ine $Target.objectId -or $preview.object.displayName -cne $Target.displayName -or
        $preview.object.path -cne $Target.path -or $preview.previewToken -isnot [string] -or !$preview.previewToken) {
        throw 'The action preview does not match the independent fixture.'
    }
    $expires = [DateTime]::Parse($preview.expires).ToUniversalTime()
    if ($expires -lt $Trace.before.AddMinutes(15) -or $expires -gt $Trace.after.AddMinutes(15)) {
        throw 'Preview lifetime differs from the approved 15-minute window.'
    }

    $expectedWarnings = @()
    if ($definition[0].disabled) { $expectedWarnings += 'disabled' }
    if ($Kind -eq 'task') {
        if ($preview.Contains('monitor') -or $preview.Contains('stateChangeEvent') -or $preview.Contains('parameters')) {
            throw 'Task preview included an unexpected monitor, state event or parameter payload.'
        }
    } else {
        if ($preview.monitor.id -ine $Target.monitor.id -or $preview.monitor.name -cne $Target.monitor.name -or
            $preview.monitor.displayName -cne $Target.monitor.displayName -or $preview.action.executeOnState -cne 'Error' -or
            $preview.stateChangeEvent.id -ine $Target.actionEvent.id -or
            $preview.stateChangeEvent.oldState -cne $Target.actionEvent.oldState -or
            $preview.stateChangeEvent.newState -cne $Target.actionEvent.newState -or
            [DateTime]::Parse($preview.stateChangeEvent.time).ToUniversalTime() -ne
            [DateTime]::Parse($Target.actionEvent.time).ToUniversalTime()) {
            throw 'Preview did not show the exact monitor and event.'
        }
        $eventTime = [DateTime]::Parse($Target.actionEvent.time).ToUniversalTime()
        if ($expires.AddMinutes(-15) - $eventTime -gt [TimeSpan]::FromHours(1)) { $expectedWarnings += 'oldEvent' }
    }
    $actualWarnings = if ($preview.warnings) { @($preview.warnings | ForEach-Object code) } else { @() }
    if (($actualWarnings -join ',') -cne ($expectedWarnings -join ',')) { throw 'Preview warnings do not match.' }
    $preview
}

function Save-ActionCheck([string] $Test, [System.Collections.IDictionary] $Evidence) {
    $output = if ($ResultPath) { $ResultPath } else { "$PSScriptRoot/results/$Test.json" }
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($output)))
    [ordered]@{
        test=$Test; passed=$true; profile=$Profile; managementGroup=$fixture.group; identity=$expectedIdentity
        revision=$revision; hostSha256=(Get-FileHash -LiteralPath $hostPath).Hash
        manifestSha256=(Get-FileHash -LiteralPath $FrozenManifest).Hash; evidence=$Evidence
    } | ConvertTo-Json -Depth 18 | Set-Content -LiteralPath $output -Encoding utf8
    "PASS $Test"
}
