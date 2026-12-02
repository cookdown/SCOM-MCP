#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[a-zA-Z0-9_-]+$')]
    [string] $Profile,

    [string] $CaseFile = (Join-Path $PSScriptRoot 'fixtures/conversations.json'),
    [string[]] $Case,
    [string] $GuidancePath,
    [string] $ExpectedManagementGroup,
    [string] $WinRmDeployment,
    [string] $HostExecutable,
    [string] $ExpectedSha256,
    [switch] $EnableWrites,
    [switch] $DisableDataWarehouse,

    # sonnet, opus, haiku, or a full model ID such as claude-opus-5-5. The case checks that the
    # session reports this model, so aliases that resolve to another name are not accepted.
    [ValidatePattern('^(sonnet|opus|haiku|claude-[a-z0-9.-]+)(\[1m\])?$')]
    [string] $Model = 'sonnet',

    [ValidateSet('low', 'medium', 'high', 'xhigh', 'max')]
    [string] $Effort = 'medium',

    [ValidateRange(1, 900)]
    [int] $TimeoutSeconds = 120
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. "$PSScriptRoot/ScomMcpLabProfile.ps1"

$serverName = 'cookdown-scom-mcp'
$toolPrefix = "mcp__${serverName}__"
$allowedTools = @(
    'scom_test_connection', 'scom_list_recent_alerts', 'scom_list_resolution_states',
    'scom_get_alert', 'scom_get_workflow', 'scom_get_object',
    'scom_list_maintenance', 'scom_get_timeline', 'scom_get_alert_actions',
    'scom_list_performance_counters', 'scom_get_performance_data'
)

$caseDefinitions = (Get-Content -Raw -LiteralPath $CaseFile | ConvertFrom-Json -AsHashtable).cases
$byId = @{}
foreach ($definition in $caseDefinitions) {
    if ($definition.id -isnot [string] -or $definition.id -notmatch '^[a-zA-Z0-9_-]+$' -or $definition.prompt -isnot [string] -or
        [string]::IsNullOrWhiteSpace($definition.prompt)) {
        throw 'Every case needs a filename-safe id and a nonempty prompt.'
    }
    if ($byId.ContainsKey($definition.id)) { throw "Duplicate case '$($definition.id)'." }
    if ($definition.expectedTool -and $definition.expectedTool -cnotin $allowedTools) {
        throw "Case '$($definition.id)' expects a tool outside the conversation allowlist."
    }
    $byId.Add($definition.id, $definition)
}
if ($byId.Count -eq 0) { throw 'The case file must contain at least one case.' }
$selected = if ($Case) {
    foreach ($id in ($Case | Select-Object -Unique)) {
        if (-not $byId.ContainsKey($id)) { throw "Unknown conversation case '$id'." }
        $byId[$id]
    }
} else {
    $caseDefinitions
}

$instructions = 'You are a SCOM support assistant. Answer the user using the available tools when you need live SCOM facts.'
if ($GuidancePath) {
    $instructions += "`n`n" + (Get-Content -Raw -LiteralPath $GuidancePath).Trim()
}
$claude = (Get-Command claude -CommandType Application | Select-Object -First 1).Source
$launchOptions = @{
    HostExecutable = $HostExecutable; ExpectedSha256 = $ExpectedSha256
    EnableWrites = $EnableWrites; DisableDataWarehouse = $DisableDataWarehouse
}
$stdio = @{ Profile = $Profile; WinRmDeployment = $WinRmDeployment } + $launchOptions
$catalog = & "$PSScriptRoot/Invoke-McpStdio.ps1" @stdio -ListTools |
    Out-String | ConvertFrom-Json -AsHashtable
foreach ($name in $allowedTools) {
    $knownTool = $catalog.tools | Where-Object name -CEQ $name
    if ($knownTool.annotations.readOnlyHint -ne $true) {
        throw "Expected read-only MCP tool '$name' is missing or no longer marked read-only."
    }
}
$deniedTools = @($catalog.tools.name | Where-Object { $_ -cnotin $allowedTools })

$connection = if ($ExpectedManagementGroup) {
    & "$PSScriptRoot/Invoke-McpStdio.ps1" @stdio -ExpectedManagementGroup $ExpectedManagementGroup |
        Out-String | ConvertFrom-Json -AsHashtable
}

$runId = [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
$run = New-Item -ItemType Directory -Force -Path (Join-Path $PSScriptRoot ".out/conversations/$runId")
$configPath = Join-Path $run.FullName 'mcp-config.json'
$launcher = New-ScomMcpLabLauncherStartInfo $Profile $WinRmDeployment $TimeoutSeconds @launchOptions
$launcherEnvironment = @{}
if (-not $WinRmDeployment -and $env:SCOM_SDK_PATH) { $launcherEnvironment.SCOM_SDK_PATH = $env:SCOM_SDK_PATH }
if ($WinRmDeployment) {
    $launcherEnvironment.COOKDOWN_SCOM_MCP_LAUNCH_LOG = Join-Path $run.FullName 'remote-launches.jsonl'
}
@{
    mcpServers = @{
        $serverName = @{
            command = $launcher.FileName
            args = @($launcher.ArgumentList)
            env = $launcherEnvironment
        }
    }
} | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $configPath -Encoding utf8

$remote = if ($WinRmDeployment) { Get-Content -Raw -LiteralPath $WinRmDeployment | ConvertFrom-Json }
$hostHash = if ($remote) {
    $remote.Sha256
} else {
    $hostStart = New-ScomMcpLabProcessStartInfo $Profile @launchOptions
    (Get-FileHash -LiteralPath $hostStart.FileName).Hash
}
$manifest = [ordered]@{
    profile = $Profile
    managementGroup = $connection.managementGroup
    startedAtUtc = [DateTime]::UtcNow.ToString('o')
    hostSha256 = $hostHash
    transport = if ($remote) { 'WinRM' } else { 'local' }
    winRmComputerName = $remote.WinRmComputerName
    model = $Model
    effort = $Effort
    instructions = $instructions
    cases = @($selected)
    tools = @($catalog.tools | Where-Object { $_.name -cin $allowedTools })
}
$manifest | ConvertTo-Json -Depth 70 |
    Set-Content -LiteralPath (Join-Path $run.FullName 'manifest.json') -Encoding utf8

function Invoke-ModelCase($Definition) {
    $stdout = Join-Path $run.FullName "$($Definition.id).jsonl"
    $stderr = Join-Path $run.FullName "$($Definition.id).stderr.txt"
    $start = [System.Diagnostics.ProcessStartInfo]::new($claude)
    $start.WorkingDirectory = $root
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    foreach ($name in @($start.Environment.Keys | Where-Object { $_ -like 'SCOM_*' })) {
        [void] $start.Environment.Remove($name)
    }
    $arguments = @(
        '-p', $Definition.prompt, '--model', $Model, '--effort', $Effort,
        '--output-format', 'stream-json', '--verbose', '--no-session-persistence',
        '--tools', '', '--strict-mcp-config', '--mcp-config', $configPath,
        '--setting-sources', '', '--disable-slash-commands', '--permission-prompts', 'none',
        '--system-prompt', $instructions, '--allowedTools'
    ) + @($allowedTools | ForEach-Object { "$toolPrefix$_" })
    if ($deniedTools.Count) {
        $arguments += '--disallowedTools'
        $arguments += @($deniedTools | ForEach-Object { "$toolPrefix$_" })
    }
    foreach ($argument in $arguments) { $start.ArgumentList.Add($argument) }

    $out = $null
    $err = $null
    $process = $null
    $failure = $null
    $exitCode = $null
    try {
        $out = [System.IO.File]::Create($stdout)
        $err = [System.IO.File]::Create($stderr)
        $process = [System.Diagnostics.Process]::Start($start)
        $process.StandardInput.Close()
        $copies = [System.Threading.Tasks.Task[]]@(
            $process.StandardOutput.BaseStream.CopyToAsync($out),
            $process.StandardError.BaseStream.CopyToAsync($err)
        )
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            $failure = "Claude Code timed out after $TimeoutSeconds seconds."
            $process.Kill($true)
            [void] $process.WaitForExit(3000)
        } else {
            $exitCode = $process.ExitCode
        }
        if (-not [System.Threading.Tasks.Task]::WaitAll($copies, 5000) -and -not $failure) {
            $failure = 'Claude Code transcript streams did not close.'
        }
    } catch {
        if (-not $failure) { $failure = $_.Exception.Message }
    } finally {
        if ($process) {
            if (-not $process.HasExited) { $process.Kill($true) }
            $process.Dispose()
        }
        if ($err) { $err.Dispose() }
        if ($out) { $out.Dispose() }
    }

    $init = $null
    $final = $null
    $calls = [ordered]@{}
    if (Test-Path -LiteralPath $stdout) {
        foreach ($line in Get-Content -LiteralPath $stdout -Encoding utf8) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            try { $event = ConvertFrom-Json -InputObject $line -AsHashtable } catch {
                if (-not $failure) { $failure = 'Claude Code emitted an invalid transcript line.' }
                continue
            }
            switch ($event.type) {
                'system' { if ($event.subtype -eq 'init') { $init = $event } }
                'assistant' {
                    foreach ($item in ($event.message.content | Where-Object type -eq 'tool_use')) {
                        $calls[$item.id] = [ordered]@{
                            name = $item.name
                            arguments = $item.input
                            returned = $false
                            isError = $null
                        }
                    }
                }
                'user' {
                    $results = @($event.message.content | Where-Object type -eq 'tool_result')
                    foreach ($item in $results) {
                        $call = $calls[$item.tool_use_id]
                        if ($call) {
                            $call.returned = $true
                            $call.isError = [bool] $item.is_error
                            if ($results.Count -eq 1 -and $event.tool_use_result.structuredContent.error) {
                                $call.isError = $true
                            }
                        }
                    }
                }
                'result' { $final = $event }
            }
        }
    }
    $status = ($init.mcp_servers | Where-Object name -eq $serverName).status
    if (-not $failure) {
        if ($exitCode -ne 0 -or -not $final -or $final.is_error) {
            $failure = "Claude Code did not complete successfully (exit $exitCode)."
        } elseif ($init.model -notmatch [regex]::Escape(($Model -replace '\[.*$')) -or $status -ne 'connected') {
            $failure = "The session did not use model '$Model' with the SCOM MCP server connected."
        } elseif ($Definition.expectedTool -and -not ($calls.Values | Where-Object {
            $_.name -ceq "$toolPrefix$($Definition.expectedTool)" -and $_.returned -and -not $_.isError
        })) {
            $failure = "Expected a successful call to $($Definition.expectedTool)."
        }
    }
    [ordered]@{
        id = $Definition.id
        model = $init.model
        claudeCodeVersion = $init.claude_code_version
        serverStatus = $status
        exitCode = $exitCode
        failure = $failure
        answer = $final.result
        toolCalls = @($calls.Values)
        transcript = [System.IO.Path]::GetFileName($stdout)
        stderr = [System.IO.Path]::GetFileName($stderr)
    }
}

$results = @(foreach ($definition in $selected) { Invoke-ModelCase $definition })
$summaryPath = Join-Path $run.FullName 'summary.json'
$results | ConvertTo-Json -Depth 60 -AsArray | Set-Content -LiteralPath $summaryPath -Encoding utf8
$failed = @($results | Where-Object { $_.failure }).Count
[ordered]@{ summary = $summaryPath; cases = $results.Count; failed = $failed } | ConvertTo-Json
if ($failed) { exit 1 }
exit 0
