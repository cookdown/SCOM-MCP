# Contract: `tests/Invoke-McpTest.ps1`

**Reader**: the implementer, and anyone writing a test script that calls the harness.

Runs one Claude Code session against one MCP server and reports what happened. It does not judge whether a result is correct.

## Invocation

```powershell
pwsh tests/Invoke-McpTest.ps1 -Profile <name> -Tool <tool> -Prompt <text-or-path>
```

| Parameter | Required | Meaning |
|---|---|---|
| `-Profile` | yes | Profile name. Resolves to `.claude/scom-<name>.json` under the repo root. |
| `-Tool` | yes | The tool's name as the server exposes it, for example `scom_test_connection`. |
| `-Prompt` | yes | The prompt text. If the value is a path to an existing file, the file's contents are used instead. |
| `-AlsoAllow` | no | Further tool names of the same server the session may call (story 028). The summary still counts only `-Tool`'s calls; the caller reads the others from the raw output. Omitted, the session is limited to `-Tool` as before. |

There are no other parameters, and only `-AlsoAllow` has a default (none). The model (Sonnet), the effort (`medium`) and the timeout (300 seconds) are fixed ([research R1, R6](../research.md)).

## Profile

A Claude Code MCP config naming exactly one server:

```json
{ "mcpServers": { "<key>": { "command": "<path to exe>", "args": ["--Scom:ManagementServer=<server>"], "env": { "SCOM_USERNAME": "<DOMAIN\\user>", "SCOM_PASSWORD": "<password>" } } } }
```

The allowed tool is `mcp__<key>__<Tool>`. The harness reads only `mcpServers` and its key, and never prints the profile's contents.

## Output

- **stdout**: exactly one JSON object, the run summary below, and nothing else. It is printed even when the run fails mechanically, as far as the run got.
- **stderr**: diagnostics, such as the reason for a failure or the list of available profiles.
- **Raw output**: the full stream, at `tests/.out/<yyyyMMdd-HHmmss>-<profile>-<tool>.jsonl` (git-ignored).

### Run summary

```json
{
  "profile": "<name>",
  "tool": "scom_test_connection",
  "server": { "key": "scom", "status": "connected" },
  "model": "claude-sonnet-5-5",
  "effort": "medium",
  "claudeCodeVersion": "2.1.327",
  "toolCalls": 2,
  "results": [ { "isConnected": false, "error": "..." }, { "isConnected": false, "error": "..." } ],
  "mcpErrors": 0,
  "durationMs": 14210,
  "claudeExitCode": 0,
  "harnessExitCode": 0,
  "failure": null,
  "rawOutput": "tests/.out/20261118-143000-lab-wrong-password-scom_test_connection.jsonl"
}
```

| Field | Source |
|---|---|
| `server.status` | `mcp_servers[].status` in the init message |
| `model`, `claudeCodeVersion` | the init message |
| `effort` | always `medium`; the stream does not report it |
| `toolCalls` | count of `tool_use` items whose `name` is `mcp__<key>__<Tool>` |
| `results` | per call, in call order: `structuredContent`, or the result text parsed as JSON ([research R4](../research.md)). A call that returned an MCP error contributes `null`. |
| `mcpErrors` | count of that tool's `tool_result` items with `is_error: true` |
| `durationMs` | the `result` message's `duration_ms` |
| `failure` | `null`, or a short code from the table below |

The model's final text is not included. It is not used to decide anything, and it may repeat names.

## Exit codes

| Code | `failure` | Meaning |
|---|---|---|
| 0 | `null` | The run completed and every call's result parsed. Says nothing about whether the results are correct. |
| 2 | `profile` | The profile is missing, is not valid JSON, or names no server or more than one. Claude Code was not started. The available profile names go to stderr. |
| 3 | `claude` | Claude Code could not start, exited non-zero, timed out, or its `result` message has `is_error: true`. |
| 4 | `server` | The server's init status is not `connected` (for example, the exe was blocked from running). |
| 5 | `model` | The init model does not contain `sonnet`. |
| 6 | `not-called` | The tool was never called. |
| 7 | `unparseable` | A call's result was neither structured content nor JSON text. |

When more than one applies, the lowest code wins.
