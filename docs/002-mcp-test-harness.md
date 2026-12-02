# 002 · Scripted MCP tests

Use the scripted tool tests for structured assertions, the stdio client for direct MCP calls,
and the conversation harness to review how Sonnet or Opus answers support questions.

## Run it

1. Create two git-ignored profiles in `.claude/`, in the [profile format](../specs/002-mcp-test-harness/contracts/invoke-mcptest.md#profile): one with the right password, and one identical except for a wrong `SCOM_PASSWORD`.
2. Happy path: `pwsh specs/001-mcp-studio-base/tests/test-connection-happy.ps1 -Profile <name>`
3. Wrong password: `pwsh specs/001-mcp-studio-base/tests/test-connection-wrong-password.ps1 -Profile <wrong-password-name>`

Exit 0 is a pass.

## Run the MCP server directly

Use the local stdio client for tool discovery, direct calls, and a smoke test of the built executable.
Run from the repo root with PowerShell 7.4 or later and the SCOM SDK configured as described in
[the connection test](001-scom-connection-test.md).

```powershell
dotnet build src/CookdownCommunity.Scom.Mcp.Host/CookdownCommunity.Scom.Mcp.Host.csproj -c Release
./tests/Invoke-McpStdio.ps1 -Profile test-lab-fast-mcp -ListTools
./tests/Invoke-McpStdio.ps1 -Profile test-lab-fast-mcp -ExpectedManagementGroup ScomLabFast
./tests/Invoke-McpStdio.ps1 -Profile test-lab-fast-mcp -Tool scom_list_recent_alerts -Arguments @{ limit = 1 }
```

The client launches the Release build from this checkout and applies the selected profile's
arguments and environment variables. Output is JSON. The smoke test fails if the connection
fails or the returned management group differs from the expected name. For a direct tool call,
pass its inputs as a PowerShell hashtable with `-Arguments`. Use `-ListTools` to inspect the input schemas.

## Run a model conversation

Use a signed-in Claude Code CLI, PowerShell 7.4 or later, and the Release build above.
Run the single checked-in smoke question first. Sonnet at medium effort is the default. To test
another model on the same cases, pass `-Model opus` (or a full model ID) and optionally `-Effort`.

```powershell
./tests/Invoke-McpConversation.ps1 -Profile test-lab-fast-mcp `
    -ExpectedManagementGroup ScomLabFast -Case recent-alert-smoke
./tests/Invoke-McpConversation.ps1 -Profile test-lab-fast-mcp `
    -ExpectedManagementGroup ScomLabFast -Case recent-alert-smoke -Model opus
```

Each case begins a fresh conversation in which the model chooses among the allowlisted
read-only SCOM tools. With `-ExpectedManagementGroup`, the harness verifies the lab locally before
sending a question to the model. A case fails if the session reports a different model. The launcher loads the lab profile when it starts the local MCP host.

Each run prints the path to `summary.json`, which holds the answers, tool names and inputs,
resolved model, and any failures. Use each case's JSONL transcript to compare its answer with the
actual tool results. The run folder also records the prompts, guidance, advertised tool schemas,
and host executable hash in `manifest.json`. Run artifacts go under the git-ignored
`tests/.out/conversations/` and can contain lab data.

For a longer run, use `-CaseFile` with a JSON object containing a `cases` array, following the
[smoke case](../tests/fixtures/conversations.json). Each case needs a unique `id` and a
`prompt`. Use `-Case` to select one or more IDs. To compare guidance, rerun the same cases with
`-GuidancePath` pointing to the candidate instructions. An optional `expectedTool` makes a
successful call to that tool a mechanical check. Review the answer against the tool results to
assess accuracy, completeness, and whether the model used the requested scope.

## Run the smoke case over WinRM

This runs the Release build on a lab management server and Claude Code on the workstation.
Use the server's DNS name, a working Kerberos WinRM connection, and a lab account authorized
for WinRM and SCOM. The lab profile must set `SCOM_USERNAME` as `DOMAIN\user` and set
`SCOM_PASSWORD`. The launcher signs in to WinRM as `user@<server DNS domain>` with that password. The server needs .NET Framework
4.8 and its installed SCOM SDK.

Stage the Release output in a fresh directory on the management server. Use the installed SDK
path on that server if the SDK assemblies are outside the GAC.

```powershell
$server = 'SCOM01.scomlab.test'
$remoteDir = 'C:\McpLab\CookdownSmoke'
$release = './src/CookdownCommunity.Scom.Mcp.Host/bin/Release/net48'
$credential = Get-Credential -UserName '<lab-user>@scomlab.test' -Message 'SCOM lab WinRM sign-in'
$session = New-PSSession -ComputerName $server -Authentication Kerberos -Credential $credential
try {
    Invoke-Command -Session $session -ArgumentList $remoteDir -ScriptBlock {
        param($path)
        New-Item -ItemType Directory -Path $path -ErrorAction Stop | Out-Null
    } -ErrorAction Stop
    $files = Get-ChildItem -LiteralPath $release -File | Where-Object Extension -In '.exe', '.dll', '.config'
    Copy-Item -LiteralPath $files.FullName -Destination $remoteDir -ToSession $session -ErrorAction Stop
} finally {
    Remove-PSSession $session
}

$deployment = 'tests/.out/winrm-deployment.json'
New-Item -ItemType Directory -Path 'tests/.out' -Force | Out-Null
@{
    WinRmComputerName = $server
    Executable = Join-Path $remoteDir 'cookdown-scom-mcp.exe'
    Sha256 = (Get-FileHash -LiteralPath (Join-Path $release 'cookdown-scom-mcp.exe')).Hash
    SdkPath = 'C:\Program Files\Microsoft System Center\Operations Manager\Server\SDK Binaries'
} | ConvertTo-Json | Set-Content -LiteralPath $deployment -Encoding utf8
```

Verify the remote connection, then send one case through the same deployment.

```powershell
./tests/Invoke-McpStdio.ps1 -Profile test-lab-fast-mcp -WinRmDeployment $deployment `
    -ExpectedManagementGroup ScomLabFast
./tests/Invoke-McpConversation.ps1 -Profile test-lab-fast-mcp -WinRmDeployment $deployment `
    -ExpectedManagementGroup ScomLabFast -Case recent-alert-smoke
```

The launcher checks the remote DNS host name and executable hash before each start. If either
differs, or the Kerberos sign-in or profile check fails, the stdio client shows the launcher's
error. For a conversation, `remote-launches.jsonl` in the run folder records the remote
hostname, process ID, and build hash.

The relay sends requests one at a time. A single request may take up to `-TimeoutSeconds`, the
same value the stdio client or conversation uses, and the relay fails if it takes longer. For a
conversation, `-TimeoutSeconds` also limits the whole case. At the end the relay closes the
remote process. If the launcher is killed first, for example when a case times out, a watchdog
on the server stops the MCP host and its WinRM shell about a minute later. If a request was
still running, the watchdog waits until that request's timeout has passed, then about a minute more.

## Compare with the SCOM Web Console

Open the SCOM Web Console for the same management group as the MCP profile. To check an open
alert, use **Monitoring → Active Alerts** with matching permissions and filters. Compare the
alert ID, severity, resolution state, creation time, and monitor or rule. Then compare the model's
answer with the actual MCP tool result in the transcript.

For a focused comparison, make a case file with one question that gives the open alert ID and
asks for its severity, resolution state, and reported trigger. Set `expectedTool` to
`scom_get_alert` and pass the case file with `-CaseFile`.

The Active Alerts view shows open alerts. `scom_list_recent_alerts` includes closed alerts. If
an alert from a run is missing from Active Alerts, use `scom_get_alert` with its ID to check its
current resolution state and last modified time. For fields the browser view does not expose,
use the [local SCOM SDK probe](../tools/scom/README.md).

## Details

- [Rerun the checks](../specs/002-mcp-test-harness/proof.md)
- [Spec](../specs/002-mcp-test-harness/spec.md): the domain handoff and what's out of scope
- [Harness contract](../specs/002-mcp-test-harness/contracts/invoke-mcptest.md)
- [Test-script contract](../specs/002-mcp-test-harness/contracts/test-scripts.md)
