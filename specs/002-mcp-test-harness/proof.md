# Proof: scripted MCP tests through Claude Code (story 002)

**Reader**: the developer, or the agent running the build, who needs to run or extend a story's tests. The [spec](spec.md) holds the domain handoff and the out-of-scope list.

## What you can now do

Run one MCP tool test through Claude Code unattended and get a mechanical pass or fail from the exit code, decided from the tool's structured result, never from the model's text. Story 001's two tests are now scripts:

- `specs/001-mcp-studio-base/tests/test-connection-happy.ps1`
- `specs/001-mcp-studio-base/tests/test-connection-wrong-password.ps1`

Both call the shared harness `tests/Invoke-McpTest.ps1`. When every assertion holds, they save a sanitised result through `tests/Save-McpTestResult.ps1`.

## Create a profile

A profile is a Claude Code MCP config at `.claude/scom-<name>.json` naming exactly one server, in the format in [the harness contract](contracts/invoke-mcptest.md#profile). `.claude/scom-*.json` is git-ignored. Create profiles by hand and never commit them.

The server can take the management server from `args` (`--Scom:ManagementServer=<server>`) or from the env value `SCOM_Scom__ManagementServer`. The leak check covers both.

Note that `.claude/scom-lab.json` and `.claude/scom-lab-fast.json` are Claude Code `--settings` files (a top-level `env` block) used by optional local `run-claude-*.bat` launchers, not MCP configs. The harness rejects them with exit 2.

## Run it

```powershell
pwsh tests/Invoke-McpTest.ps1 -Profile <name> -Tool <tool> -Prompt <text-or-path>
pwsh specs/001-mcp-studio-base/tests/test-connection-happy.ps1 -Profile <name>
pwsh specs/001-mcp-studio-base/tests/test-connection-wrong-password.ps1 -Profile <name>
```

- **Harness exit codes**: 0 means the run completed and every result parsed; it says nothing about whether the results are correct. 2 to 7 are mechanical failures. See [the harness contract](contracts/invoke-mcptest.md#exit-codes).
- **Test scripts**: exit 0 when every assertion is `PASS` or `UNVERIFIED`, and 1 otherwise. See [the test-script contract](contracts/test-scripts.md#test-script).
- **Raw streams**: go to `tests/.out/`, which is git-ignored because it holds real names.

## Verification

Follow all three invocations in order using the same checkout: [successful connection and baseline hash](quickstart.md#run-1-happy-path), [wrong-password failure path](quickstart.md#run-2-wrong-password), and [deliberately failing happy-path check and hash comparison](quickstart.md#run-3-trap-check).

- [test-connection-happy.ps1](../001-mcp-studio-base/tests/test-connection-happy.ps1)
- [test-connection-wrong-password.ps1](../001-mcp-studio-base/tests/test-connection-wrong-password.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.

Each worktree needs its own local MCP profile. Two failed connection attempts do not establish recovery after credentials change.


For a longer read-only conversation run, copy the [operator cases](../../tests/fixtures/operator-conversations.json) to `tests/fixtures/local/operator-conversations.json`. Fill in the computer name and an alert ID with a known raising monitor. From the repository root run `pwsh -File tests/Invoke-McpConversation.ps1 -Profile <name> -CaseFile tests/fixtures/local/operator-conversations.json`. Review the returned arguments and answers separately from the expected-tool assertions. The original `noc-open` case expects `scom_list_recent_alerts`; that assertion measures tool selection only. A complete active queue requires `scom_find_alerts`.
