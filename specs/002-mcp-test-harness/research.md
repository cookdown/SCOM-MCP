# Research: Scripted MCP tests through Claude Code

**Reader**: whoever implements this story. As in story 001, each decision states its evidence: *verified* (run on the development machine on 2026-11-18), *documented* (CLI help or known behaviour, not run) or *unverified*.

## R1. Claude Code invocation

- **Decision**: `claude -p <prompt> --model sonnet --effort medium --output-format stream-json --verbose --tools "" --mcp-config <profile> --strict-mcp-config --allowedTools mcp__<key>__<tool> --no-session-persistence --permission-prompts none`, run with the existing signed-in CLI.
- **Why each flag**:
  - `--tools ""` turns off every built-in tool, so the profile's MCP tool is the only tool the model has. That is what forces the call.
  - `--strict-mcp-config` loads only the profile's server, ignoring user and project MCP config.
  - `--allowedTools` pre-approves the one tool, and `--permission-prompts none` denies anything that would prompt instead of waiting, so the run never hangs on a question.
  - `--no-session-persistence` keeps test sessions out of the developer's resume list.
- **Not used**:
  - `--bare`: it reads auth only from `ANTHROPIC_API_KEY` or `apiKeyHelper`. The owner uses an already signed-in CLI (2026-11-18).
  - `--fallback-model`: a busy model must not be silently swapped for another (Principle VI pins Sonnet).
- **Evidence**: *verified* with Claude Code 2.1.327. A probe run with a stand-in MCP server (see R3) and exactly these flags exited 0. The init message listed one tool, `mcp__scom__scom_test_connection`, and the server as `connected`. The model made the two calls it was asked for. `--effort` accepts `low`, `medium`, `high`, `xhigh` and `max` (*documented*, CLI help).

## R2. What the stream carries

- **Decision**: read four message types from the stream, one JSON object per line:
  - `system`/`init`: `model` (exact id), `claude_code_version`, `tools`, and `mcp_servers` (each with `name` and `status`).
  - `assistant`: `message.content[]` items with `type: "tool_use"`, carrying `name` and `id`.
  - `user`: `message.content[]` items with `type: "tool_result"`, carrying `tool_use_id` and `is_error`. The same message also has a `tool_use_result` field holding the raw MCP result, including `structuredContent`.
  - `result`: `is_error`, `duration_ms`, `num_turns` and `permission_denials`.
- **Evidence**: *verified* by the probe. The init message reported `model: "claude-sonnet-5-5"` and `claude_code_version: "2.1.327"`. Each tool result arrived as `tool_use_result: { "content": "<json text>", "structuredContent": { ... } }`.
- **Effort is not echoed**: the stream does not report the effort level. The summary records the effort the harness requested, which is fixed at `medium`.
- **Model check**: the harness fails a run whose init `model` does not contain `sonnet`. This is a mechanical guard on Principle VI, because managed settings or an alias change could otherwise swap the model silently.

## R3. Same server process across calls

- **Decision**: the spec's assumption holds. One Claude Code session starts the stdio server once and sends every call to that process.
- **Evidence**: *verified*. The stand-in server reported its process ID in each result, and both calls in the session returned the same one (`pid: 8056`). The real server does not report its process ID, and this story does not change that. The wrong-password test therefore relies on this finding, plus a check that no call returned an MCP error, which is what a crashed server would produce.
- **Probe kept out of the repo**: the stand-in server was a 40-line Node script in the session scratchpad. It is not part of the deliverable.

## R4. Reading the result

- **Decision**: a call's result is `tool_use_result.structuredContent`, matched to its `tool_use` by id. If `structuredContent` is absent, the harness parses `tool_use_result.content` (or the `tool_result` text) as JSON. If neither parses, that is a mechanical failure (FR-010). An MCP error is a `tool_result` with `is_error: true`.
- **Evidence**: *verified* for a server that returns both `content` and `structuredContent`, which is what `ModelContextProtocol` 2.2.0 does for a tool with `UseStructuredContent = true` (*documented*). *Unverified* against the real server, because the built exe cannot run on the development machine (story 001, R2). The first lab run settles it.

## R5. Secrets in the stream

- **Decision**: the harness never reads or prints the profile's `env` block, except to name the server key. Test scripts read `SCOM_USERNAME` to make one assertion, and check secret values from the profile arguments and environment before saving a local result.
- **Evidence**: *verified* that the probe profile's `env` value (`not-a-real-secret`) appeared nowhere in the stream. Values that do reach the stream are the ones the server returns: the server name, group name, identity, and SCOM's error text. That is why local results are sanitised (spec FR-018).
- **Sanitising check**: the leak check skips values shorter than four characters, because a short value such as `1` would match by chance and block every write.

## R6. PowerShell version and layout

- **Decision**: PowerShell 7 or later (`#Requires -Version 7`), because the scripts need `ConvertFrom-Json -Depth` and `-AsHashtable`. The harness finds the repo root from its own location (`$PSScriptRoot`), so the scripts work from any current directory. Claude Code runs with the repo root as its working directory.
- **Raw output**: `tests/.out/<yyyyMMdd-HHmmss>-<profile>-<tool>.jsonl`, git-ignored.
- **Timeout**: the harness stops Claude Code after 300 seconds and reports a mechanical failure. A test that hangs would otherwise stall the agent running the build. The limit is fixed rather than a parameter, because the spec allows exactly three parameters.

## R7. Where sanitising lives

- **Decision**: a second script, `tests/Save-McpTestResult.ps1`, sanitises a summary, runs the leak check and writes the local result. Both story 001 test scripts call it.
- **Why not in the harness**: the harness reports what happened and knows nothing about pass or fail. Writing the local result is a test decision (FR-017).
- **Why not in each test script**: the same safety rule would be written twice. Principle V allows shared code for a shared safety invariant, and keeping secrets out of the repo is one.

## R8. Launching Claude Code with a timeout

- **Decision**: run `claude` as a normal PowerShell command inside `Start-Job`, passing the argument array through `$using:` and redirecting stdout and stderr to files. Wait with `Wait-Job -Timeout 300`. On timeout, stop the job and end any `claude` or `node` process it started (found by parent process ID), then report `failure: claude`.
- **Why not `ProcessStartInfo`**: `claude` can be installed as `claude.exe`, `claude.cmd` or an npm `claude.ps1` shim. On the development machine the `.exe` found on `PATH` is a wrapper that fails on a space in its install path ("'C:\Users\…\Author' is not recognized"), and a `.ps1` shim cannot be started by `ProcessStartInfo` at all. Calling `claude` from PowerShell resolves it the same way an interactive call does.
- **Pitfall**: passing the argument array as `Start-Job -ArgumentList (,$argv)` collapsed it into one string in the job, so Claude Code saw an unknown option. `$using:argv` cast to `[string[]]` passes every argument intact, including the empty value of `--tools ""`.
- **Evidence**: *verified* on 2026-11-18 with Claude Code 2.1.327 and the stand-in server: exit 0, init listed only the MCP tool and `connected`, and one structured result came back. *Unverified*: the timeout path, which was not triggered.
