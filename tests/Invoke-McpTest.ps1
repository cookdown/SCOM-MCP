#Requires -Version 7
# Runs one Claude Code session against one MCP server and reports what happened.
# Contract: specs/002-mcp-test-harness/contracts/invoke-mcptest.md
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]+$')][string]$Profile,
    [Parameter(Mandatory)][string]$Tool,
    [Parameter(Mandatory)][string]$Prompt,
    # Further tools of the same server the session may call. The summary still counts and reports
    # only -Tool's calls; a caller that needs the others reads them from the raw output.
    [ValidatePattern('^[a-z0-9_]+$')][string[]]$AlsoAllow = @(),
    [string]$HostExecutable,
    [string]$ExpectedSha256,
    [string]$WinRmDeployment,
    [switch]$EnableWrites,
    [switch]$DisableDataWarehouse
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$profilePath = Join-Path $root ".claude/scom-$Profile.json"

$summary = [ordered]@{
    profile           = $Profile
    tool              = $Tool
    server            = [ordered]@{ key = $null; status = $null }
    model             = $null
    effort            = 'medium'
    claudeCodeVersion = $null
    toolCalls         = $null
    results           = $null
    mcpErrors         = $null
    durationMs        = $null
    claudeExitCode    = $null
    harnessExitCode   = $null
    failure           = $null
    rawOutput         = $null
}

$failureNames = @{ 2 = 'profile'; 3 = 'claude'; 4 = 'server'; 5 = 'model'; 6 = 'not-called'; 7 = 'unparseable' }

function Complete-Run([int]$Code, [string]$Reason) {
    $summary.harnessExitCode = $Code
    $summary.failure = if ($Code -eq 0) { $null } else { $failureNames[$Code] }
    if ($Code -ne 0 -and $Reason) { [Console]::Error.WriteLine($Reason) }
    $summary | ConvertTo-Json -Depth 20
    exit $Code
}

# Property read that is safe under StrictMode: $null when the object or property is missing.
function Get-Field($Object, [string]$Name) {
    if ($null -eq $Object -or $Object -isnot [System.Management.Automation.PSCustomObject]) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

# --- Profile checks (exit 2). Only the server key is read; contents are never printed.
if (-not (Test-Path -LiteralPath $profilePath -PathType Leaf)) {
    $names = @(Get-ChildItem -LiteralPath (Join-Path $root '.claude') -Filter 'scom-*.json' -File -ErrorAction SilentlyContinue |
        ForEach-Object { $_.Name -replace '^scom-', '' -replace '\.json$', '' })
    $available = if ($names.Count -gt 0) { $names -join ', ' } else { 'none' }
    Complete-Run 2 "Profile '$Profile' not found at .claude/scom-$Profile.json. Available profiles: $available"
}

try {
    $profileJson = Get-Content -LiteralPath $profilePath -Raw | ConvertFrom-Json -Depth 50
} catch {
    $profileJson = $null
    # The parser's message can quote the file, so it is not shown.
    Complete-Run 2 "Profile '$Profile' is not valid JSON."
}

$servers = Get-Field $profileJson 'mcpServers'
$keys = @(if ($servers -is [System.Management.Automation.PSCustomObject]) { $servers.PSObject.Properties | ForEach-Object Name })
if ($keys.Count -ne 1) {
    Complete-Run 2 "Profile '$Profile' must name exactly one server in mcpServers; it names $($keys.Count)."
}
$key = [string]$keys[0]
$summary.server.key = $key
$toolName = "mcp__${key}__$Tool"
$allowedToolNames = (@($toolName) + @($AlsoAllow | ForEach-Object { "mcp__${key}__$_" })) -join ','
$launcher = $null
if ($HostExecutable -or $ExpectedSha256 -or $WinRmDeployment -or $EnableWrites -or $DisableDataWarehouse) {
    try {
        . "$PSScriptRoot/ScomMcpLabProfile.ps1"
        if (-not $WinRmDeployment) { $null = Resolve-ScomMcpLabHostExecutable $HostExecutable $ExpectedSha256 }
        $launcher = New-ScomMcpLabLauncherStartInfo $Profile $WinRmDeployment 120 $HostExecutable $ExpectedSha256 `
            -EnableWrites:$EnableWrites -DisableDataWarehouse:$DisableDataWarehouse
    } catch {
        Complete-Run 2 $_.Exception.Message
    }
}

# --- Prompt: a path to an existing file, or the text itself.
$promptText = if (Test-Path -LiteralPath $Prompt -PathType Leaf) { Get-Content -LiteralPath $Prompt -Raw } else { $Prompt }

# --- Raw output. CreateNew claims the name atomically, so two runs started in the same second
# get separate files: the second gets a -2 suffix, and so on.
$outDir = Join-Path $root 'tests/.out'
New-Item -ItemType Directory -Path $outDir -Force | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$outFile = $null
for ($n = 1; $null -eq $outFile; $n++) {
    $baseName = "$stamp-$Profile-$Tool" + $(if ($n -gt 1) { "-$n" } else { '' })
    $outPath = Join-Path $outDir "$baseName.jsonl"
    try {
        $outFile = [System.IO.FileStream]::new($outPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::Read)
    } catch {
        if ($n -ge 100 -or -not (Test-Path -LiteralPath $outPath)) { throw }
    }
}
$errPath = Join-Path $outDir "$baseName.stderr.txt"
$errFile = [System.IO.FileStream]::new($errPath, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::Read)
$summary.rawOutput = "tests/.out/$baseName.jsonl"

# --- Launch (research R1, R8).
# claude is started directly, not through PowerShell's native-command layer. ArgumentList quotes each
# argument, including the empty one after --tools, and the raw stdout bytes are copied to the file
# without being decoded, so the stream's UTF-8 is kept whatever the console code page is.
$claudeReason = $null
$claudeCommand = Get-Command claude -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
$proc = $null
$launchProfilePath = $profilePath
$temporaryProfile = $null
try {
    if ($launcher) {
        $temporaryProfile = Join-Path $outDir ('.launch-' + [guid]::NewGuid().ToString('N') + '.json')
        @{ mcpServers = @{ $key = @{ command = $launcher.FileName; args = @($launcher.ArgumentList) } } } |
            ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $temporaryProfile -Encoding utf8
        $launchProfilePath = $temporaryProfile
    }
    $argv = [string[]]@('-p', $promptText, '--model', 'sonnet', '--effort', 'medium', '--output-format', 'stream-json', '--verbose',
        '--tools', '', '--mcp-config', $launchProfilePath, '--strict-mcp-config', '--allowedTools', $allowedToolNames,
        '--no-session-persistence', '--permission-prompts', 'none')
    if ($null -eq $claudeCommand) {
        $claudeReason = 'Claude Code could not be started: claude was not found on PATH.'
    } else {
        $psi = [System.Diagnostics.ProcessStartInfo]::new($claudeCommand.Source)
        $psi.WorkingDirectory = $root
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        foreach ($a in $argv) { $psi.ArgumentList.Add($a) }
        try {
            $proc = [System.Diagnostics.Process]::Start($psi)
        } catch {
            $claudeReason = "Claude Code could not be started. $($_.Exception.Message)"
        }
    }
    if ($null -ne $proc) {
        # The prompt is an argument; closing stdin stops Claude Code waiting for piped input.
        $proc.StandardInput.Close()
        $copies = [System.Threading.Tasks.Task[]]@(
            $proc.StandardOutput.BaseStream.CopyToAsync($outFile),
            $proc.StandardError.BaseStream.CopyToAsync($errFile))
        if ($proc.WaitForExit(300 * 1000)) {
            $summary.claudeExitCode = $proc.ExitCode
            if ($proc.ExitCode -ne 0) {
                $claudeReason = "Claude Code exited with code $($proc.ExitCode); see $($summary.rawOutput -replace '\.jsonl$', '.stderr.txt')."
            }
        } else {
            $claudeReason = 'Claude Code did not finish within 300 seconds; it was stopped.'
            # Kill(true) stops the whole tree, including the MCP server Claude Code started.
            try { $proc.Kill($true) } catch { }
            [void]$proc.WaitForExit(10 * 1000)
        }
        # A grandchild that inherited the output handles could hold the pipes open, so do not wait on it for long.
        try { [void][System.Threading.Tasks.Task]::WaitAll($copies, 10 * 1000) } catch { }
    }
} finally {
    if ($null -ne $proc) { $proc.Dispose() }
    $outFile.Dispose()
    $errFile.Dispose()
    if ($temporaryProfile) { Remove-Item -LiteralPath $temporaryProfile -ErrorAction SilentlyContinue }
}

# --- Parse the stream.
$init = $null
$resultMessage = $null
$callIds = [System.Collections.Generic.List[string]]::new()
$toolResults = @{}

$lines = @(if (Test-Path -LiteralPath $outPath -PathType Leaf) { Get-Content -LiteralPath $outPath -Encoding utf8 })
foreach ($line in $lines) {
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    try { $msg = ConvertFrom-Json -InputObject $line -Depth 50 } catch { continue }
    $type = Get-Field $msg 'type'
    $content = @(Get-Field (Get-Field $msg 'message') 'content')
    switch ($type) {
        'system' {
            if ($null -eq $init -and (Get-Field $msg 'subtype') -eq 'init') { $init = $msg }
        }
        'assistant' {
            foreach ($item in $content) {
                if ((Get-Field $item 'type') -eq 'tool_use' -and (Get-Field $item 'name') -eq $toolName) {
                    $callIds.Add([string](Get-Field $item 'id'))
                }
            }
        }
        'user' {
            $resultItems = @($content | Where-Object { (Get-Field $_ 'type') -eq 'tool_result' })
            # tool_use_result belongs to the whole message, so it can be tied to a call only when the
            # message carries exactly one tool_result. Otherwise each call falls back to its own content.
            $messageResult = if ($resultItems.Count -eq 1) { Get-Field $msg 'tool_use_result' } else { $null }
            foreach ($item in $resultItems) {
                $id = [string](Get-Field $item 'tool_use_id')
                if ($id -notin $callIds) { continue }
                $toolResults[$id] = [pscustomobject]@{
                    IsError       = (Get-Field $item 'is_error') -eq $true
                    Content       = Get-Field $item 'content'
                    ToolUseResult = $messageResult
                }
            }
        }
        'result' { $resultMessage = $msg }
    }
}

$codes = [System.Collections.Generic.List[int]]::new()
$reasons = @{}
function Add-Failure([int]$Code, [string]$Reason) {
    $codes.Add($Code)
    if (-not $reasons.ContainsKey($Code)) { $reasons[$Code] = $Reason }
}

if ($claudeReason) { Add-Failure 3 $claudeReason }
if ($lines.Count -eq 0) { Add-Failure 3 'Claude Code wrote no output.' }
if ($null -eq $resultMessage) { Add-Failure 3 'The stream has no result message.' }
elseif ((Get-Field $resultMessage 'is_error') -eq $true) { Add-Failure 3 'The result message reports is_error: true.' }
$summary.durationMs = Get-Field $resultMessage 'duration_ms'

$summary.model = Get-Field $init 'model'
$summary.claudeCodeVersion = Get-Field $init 'claude_code_version'
$serverEntry = @(Get-Field $init 'mcp_servers') | Where-Object { (Get-Field $_ 'name') -eq $key } | Select-Object -First 1
$summary.server.status = Get-Field $serverEntry 'status'
if ($summary.server.status -ne 'connected') {
    Add-Failure 4 "Server '$key' status is '$($summary.server.status)', not 'connected'."
}
if ([string]$summary.model -notmatch 'sonnet') {
    Add-Failure 5 "Model '$($summary.model)' is not Sonnet."
}

$results = [System.Collections.Generic.List[object]]::new()
$mcpErrors = 0
foreach ($id in $callIds) {
    $tr = $toolResults[$id]
    if ($null -eq $tr) {
        $results.Add($null)
        Add-Failure 7 "Call $id has no tool result."
        continue
    }
    if ($tr.IsError) {
        $results.Add($null)
        $mcpErrors++
        continue
    }
    $structured = Get-Field $tr.ToolUseResult 'structuredContent'
    if ($null -ne $structured) { $results.Add($structured); continue }

    $text = Get-Field $tr.ToolUseResult 'content'
    if ($text -isnot [string]) {
        if ($tr.Content -is [string]) { $text = $tr.Content }
        else { $text = (@($tr.Content) | ForEach-Object { Get-Field $_ 'text' } | Where-Object { $_ -is [string] }) -join '' }
    }
    $parsed = $null
    $ok = $false
    if (-not [string]::IsNullOrWhiteSpace($text)) {
        try { $parsed = ConvertFrom-Json -InputObject $text -Depth 50; $ok = $true } catch { $ok = $false }
    }
    $results.Add($parsed)
    if (-not $ok) { Add-Failure 7 "Call $id returned a result that is neither structured content nor JSON text." }
}
$summary.toolCalls = $callIds.Count
$summary.results = $results.ToArray()
$summary.mcpErrors = $mcpErrors
if ($callIds.Count -eq 0) { Add-Failure 6 "The tool $toolName was never called." }

if ($codes.Count -eq 0) { Complete-Run 0 $null }
$lowest = ($codes | Measure-Object -Minimum).Minimum
Complete-Run $lowest $reasons[[int]$lowest]
