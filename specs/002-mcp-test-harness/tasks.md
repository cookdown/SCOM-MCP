---

description: "Task list for scripted MCP tests through Claude Code"
---

# Tasks: Scripted MCP tests through Claude Code

**Input**: Design documents from `specs/002-mcp-test-harness/`

**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md), [contracts/invoke-mcptest.md](contracts/invoke-mcptest.md), [contracts/test-scripts.md](contracts/test-scripts.md), [quickstart.md](quickstart.md)

**Tests**: Exactly two, the happy path and the wrong-password path, plus the trap-check run the spec names (constitution 1.2.0, Principle VI). They are the story 001 test scripts this story builds, run against the lab. No other tests.

**Organization**: One user story (US1). The harness and the sanitising helper are foundational because every later story's tests will use them.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies on incomplete tasks)
- **[Story]**: Which user story this task belongs to (US1 only)

## Names used throughout

| Item | Value |
|---|---|
| Harness | `tests/Invoke-McpTest.ps1` |
| Sanitising helper | `tests/Save-McpTestResult.ps1` |
| Raw output folder | `tests/.out/` (git-ignored) |
| Story 001 test scripts | `specs/001-mcp-studio-base/tests/test-connection-happy.ps1`, `specs/001-mcp-studio-base/tests/test-connection-wrong-password.ps1` |
| Local results | `specs/001-mcp-studio-base/tests/results/<test>.json` |
| Profiles (never committed) | `.claude/scom-test-lab-mcp.json`, `.claude/scom-lab-wrong-password.json` |
| Tool | `scom_test_connection`; allowed as `mcp__<server key>__scom_test_connection` |

## Stream reference (from the probe, trimmed)

The harness reads these lines from Claude Code's `stream-json` output, one JSON object per line ([research R2](research.md#r2-what-the-stream-carries)). Other line types (for example `rate_limit_event`) are ignored.

```jsonc
{"type":"system","subtype":"init","model":"claude-sonnet-5-5","claude_code_version":"2.1.327","tools":["mcp__scom__scom_test_connection"],"mcp_servers":[{"name":"scom","status":"connected"}], ...}
{"type":"assistant","message":{"content":[{"type":"tool_use","id":"toolu_01…","name":"mcp__scom__scom_test_connection","input":{}}]}, ...}
{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"toolu_01…","content":"{\"isConnected\":false,…}"}]},"tool_use_result":{"content":"{\"isConnected\":false,…}","structuredContent":{"isConnected":false,…}}, ...}
{"type":"result","subtype":"success","is_error":false,"duration_ms":14210,"num_turns":3,"permission_denials":[], ...}
```

A `tool_result` for a failed MCP call has `"is_error": true`. `content` may be a string or an array of `{ "type": "text", "text": "…" }` items; handle both.

---

## Phase 1: Setup

**Purpose**: Keep raw output out of git before any run happens.

- [X] T001 Add `tests/.out/` to `.gitignore` at the repo root, under a comment `# Raw MCP test streams: hold real server, group and account names`. Confirm `.claude/scom-*.json` is already ignored (it is, from story 001), and do not change that entry.

---

## Phase 2: Foundational (harness and sanitising helper)

**Purpose**: The two shared scripts. Both are needed before the story 001 test scripts can run.

**⚠️ CRITICAL**: The story 001 test scripts call both of these.

- [X] T002 [P] Create `tests/Invoke-McpTest.ps1` per [contracts/invoke-mcptest.md](contracts/invoke-mcptest.md). Requirements:
  - `#Requires -Version 7`. `[CmdletBinding()]` with three `[Parameter(Mandatory)]` string parameters: `Profile`, `Tool`, `Prompt`. Nothing else, no defaults (spec FR-002). `Set-StrictMode -Version Latest`; `$ErrorActionPreference = 'Stop'`.
  - Repo root is `Split-Path $PSScriptRoot -Parent`. Profile path is `<root>/.claude/scom-<Profile>.json`.
  - **Profile checks (exit 2, `failure: "profile"`)**, all before Claude Code starts: the file is missing (write to stderr the names found by `Get-ChildItem <root>/.claude -Filter 'scom-*.json'`, with `scom-` and `.json` stripped, or "none"); the file is not valid JSON; `mcpServers` has zero keys or more than one. Read only the server key; never print or log the profile's contents (FR-008).
  - **Prompt**: if `Test-Path -LiteralPath $Prompt -PathType Leaf`, use `Get-Content -Raw` of that file; otherwise use the text.
  - **Raw output path**: `<root>/tests/.out/<yyyyMMdd-HHmmss>-<Profile>-<Tool>.jsonl`; create the folder if missing. Stderr from Claude Code goes to the same name with `.stderr.txt`.
  - **Launch** ([research R1, R8](research.md#r8-launching-claude-code-with-a-timeout)): build the argument array exactly as `'-p', $promptText, '--model', 'sonnet', '--effort', 'medium', '--output-format', 'stream-json', '--verbose', '--tools', '', '--mcp-config', $profilePath, '--strict-mcp-config', '--allowedTools', "mcp__${key}__$Tool", '--no-session-persistence', '--permission-prompts', 'none'`. Do **not** add `--bare` (needs an API key; the owner uses the signed-in CLI) or `--fallback-model`. Run it with `Start-Job -ScriptBlock { Set-Location $using:root; $a = [string[]]$using:argv; & claude @a 1> $using:outPath 2> $using:errPath; $LASTEXITCODE }`. Do not pass the array with `-ArgumentList (,$argv)`: that collapses it into one string (R8). Do not use `ProcessStartInfo`: `claude` may be a `.ps1` shim, or an `.exe` wrapper that breaks on spaces in its path (R8).
  - **Timeout**: `Wait-Job -Timeout 300`. On timeout: find processes whose parent is the job's process and that are named `claude` or `node` (`Get-CimInstance Win32_Process -Filter "ParentProcessId=<pid>"`, recursively), stop them, `Stop-Job`, and report `failure: "claude"` (exit 3). Always `Remove-Job` at the end.
  - **Parse** the raw file line by line with `ConvertFrom-Json -Depth 50`, skipping blank lines and lines that do not parse. Collect: the `system`/`init` message; each `assistant` `tool_use` item whose `name` equals `mcp__<key>__<Tool>` (keep its `id`, in order); each `user` message whose `message.content` holds a `tool_result` for one of those ids (keep `is_error`, the item's `content`, and the message's `tool_use_result`); and the `result` message.
  - **Per-call result** (R4): if `tool_use_result.structuredContent` exists, use it. Otherwise take the text (`tool_use_result.content` if it is a string, else the `tool_result` `content` string, or the joined `text` of its array items) and `ConvertFrom-Json`. A call with `is_error: true` contributes `$null` and counts towards `mcpErrors`. A non-error call whose result cannot be read either way is `failure: "unparseable"`.
  - **Failure code**, lowest wins: 3 `claude` if the job's exit value is non-zero, the raw file is empty, there is no `result` message, or `result.is_error` is true; 4 `server` if the init `mcp_servers` entry for the key is missing or its `status` is not `connected`; 5 `model` if the init `model` does not contain `sonnet` (case-insensitive); 6 `not-called` if no matching `tool_use` exists; 7 `unparseable` as above. Otherwise 0.
  - **Summary**: build an `[ordered]` hashtable with exactly the fields in the contract, in that order (`profile`, `tool`, `server{key,status}`, `model`, `effort` = `"medium"`, `claudeCodeVersion`, `toolCalls`, `results`, `mcpErrors`, `durationMs`, `claudeExitCode`, `harnessExitCode`, `failure`, `rawOutput` as a repo-relative path with forward slashes). Fill what is known; leave the rest `$null`. Write it with `ConvertTo-Json -Depth 20` as the only stdout output, even on failure. Write a one-line reason to stderr on failure. Then `exit` with the code.
  - Never include the model's text or the profile's `env` in any output (FR-007, FR-008).
- [X] T003 [P] Create `tests/Save-McpTestResult.ps1` per [contracts/test-scripts.md](contracts/test-scripts.md#local-result). Requirements:
  - `#Requires -Version 7`. Mandatory parameters: `-Summary` (the harness summary as a parsed object), `-ProfilePath` (string), `-ResultPath` (string), `-Test` (string), `-Assertions` (string array), `-Notes` (hashtable).
  - Redact secret properties and secret name/value pairs from a deep copy of the saved summary, assertions and notes (FR-018).
  - Check the redacted result for secret values from the profile’s environment and arguments, including their JSON-escaped forms. Skip values shorter than four characters. Fail without writing on a match.
  - **Write** `{ "test", "passedAt" (UTC, ISO 8601), "summary", "assertions", "notes" }` with `ConvertTo-Json -Depth 20` to `-ResultPath`, creating its folder if needed, overwriting any existing file. Exit 0.
  - It is called only after every assertion holds; it does not decide pass or fail itself.

**Checkpoint**: both shared scripts exist. Nothing has run against the lab yet.

---

## Phase 3: User Story 1 - Re-run story 001's tests unattended (Priority: P1) 🎯 MVP

**Goal**: The developer or the agent running the build runs one script per test and gets pass or fail from its exit code, with a JSON summary to read or quote.

**Independent Test**: With the server built and both lab profiles present, run the three runs in [quickstart.md](quickstart.md).

### Implementation for User Story 1

- [X] T004 [P] [US1] Create `specs/001-mcp-studio-base/tests/test-connection-happy.ps1` per [contracts/test-scripts.md](contracts/test-scripts.md#test-script). Requirements:
  - `#Requires -Version 7`; one mandatory `-Profile` parameter. Repo root is three levels up from `$PSScriptRoot`.
  - Call `& "<root>/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool scom_test_connection -Prompt 'Call the scom_test_connection tool once, then report its result.'`, capture stdout, keep `$LASTEXITCODE`, and parse the summary. Echo the summary to stdout, replacing `managementServer`, `managementGroup` and `identity` values with `<server>`, `<group>` and `<DOMAIN>\<account>` before printing (FR-015).
  - If the harness exit code is non-zero: print `FAIL harness: <failure>` and `exit 1`.
  - Read `SCOM_USERNAME` from the profile's single server `env` (do not print it). Current account: `[System.Security.Principal.WindowsIdentity]::GetCurrent().Name`.
  - Assertions, each printed as one line (`PASS <name>`, `FAIL <name>: <placeholder-safe actual>`, or `UNVERIFIED <name>: <why>`), in this order:
    1. `exactly 1 call`: `toolCalls -eq 1`.
    2. `isConnected is true`: `results[0].isConnected -eq $true`.
    3. `managementGroup is non-empty`.
    4. `identity is not the account running the test`: `-ne` (case-insensitive) the current account.
    5. `identity matches SCOM_USERNAME ignoring case`: `-eq` (PowerShell's default is case-insensitive).
    6. `identity case differs from SCOM_USERNAME`: `-cne`. If this is false, print `UNVERIFIED identity case differs from SCOM_USERNAME: SCOM returned the typed value exactly, so it cannot be told apart from an echo` (spec FR-013). It never fails the test.
  - If any line is `FAIL`, `exit 1` without writing a result. Otherwise call `tests/Save-McpTestResult.ps1` with `-ResultPath "<root>/specs/001-mcp-studio-base/tests/results/test-connection-happy.json"`, `-Test test-connection-happy`, the assertion lines, and `-Notes @{ identityCaseDiffered = <assertion 6 result> }`. Exit with its exit code.
  - No server, group, account name or password anywhere in the script (FR-016).
- [X] T005 [P] [US1] Create `specs/001-mcp-studio-base/tests/test-connection-wrong-password.ps1`, structured like T004 (same summary echo, harness-failure handling and output format). Differences:
  - Prompt: `'Call the scom_test_connection tool twice, one call after the other (not in parallel), then report both results.'`
  - Assertions, in order: `exactly 2 calls` (`toolCalls -eq 2`); `call 1 not connected with an error` and `call 2 not connected with an error` (each `isConnected -eq $false` and `error` non-empty); `no MCP errors` (`mcpErrors -eq 0`, which is what shows the same server answered both calls; [research R3](research.md#r3-same-server-process-across-calls)).
  - On pass, save to `specs/001-mcp-studio-base/tests/results/test-connection-wrong-password.json` with `-Test test-connection-wrong-password` and `-Notes @{}`.
  - It reads nothing from the profile except to pass its path to the helper.
- [X] T006 [US1] Owner, by hand: create `.claude/scom-test-lab-mcp.json` and `.claude/scom-lab-wrong-password.json` in the profile format in [contracts/invoke-mcptest.md](contracts/invoke-mcptest.md#profile). Use one server key in both (for example `scom`), the built exe's full path as `command`, `--Scom:ManagementServer=<lab server>` in `args`, and lab account B in `env`, with `SCOM_USERNAME` in a letter case that differs from its directory form. The second file differs only in a wrong `SCOM_PASSWORD`. Run `git status` and confirm neither file appears. These are never committed and an agent must not create them.
- [X] T007 [US1] On the test machine, build the server (`dotnet build -c Release` with `SCOM_SDK_PATH` set), note the start time, then do **Run 1** from [quickstart.md](quickstart.md#run-1-happy-path). Pass: exit 0, `results/test-connection-happy.json` written. Depends on T002–T006.
- [X] T008 [US1] **Run 2** from [quickstart.md](quickstart.md#run-2-wrong-password). Pass: exit 0, `toolCalls: 2`, `mcpErrors: 0`, `results/test-connection-wrong-password.json` written. Depends on T007.
- [X] T009 [US1] **Run 3, the trap check**, from [quickstart.md](quickstart.md#run-3-trap-check). Pass: exit **1**, a `FAIL isConnected is true` line, and the SHA-256 of the passing result matches the hash captured after run 1. Save the run's printed summary and assertion lines for T010. Depends on T008.

If a run is blocked (the exe cannot run, Claude Code cannot run unattended, or the lab cannot be reached), record `blocked` with the first blocking condition in T010 and stop. A harness `failure` of `server` on a machine with Defender's rule usually means the exe was blocked (story 001, research R2).

**Checkpoint**: three runs done, two local results, one trap check that failed as it should.

---

## Phase 4: Polish & Cross-Cutting Concerns

- [X] T010 Write `specs/002-mcp-test-harness/proof.md`, the story's canonical record (constitution Principle VII). Sections:
  - What you can now do, with a link to the spec.
  - How to create a profile: the keys, with placeholders only, linking to the harness contract rather than repeating it.
  - How to run the harness and each test script, and what the exit codes mean (link to the contracts).
  - Link all three invocations, including the trap and its hash comparison. State prerequisites, expected exits and coverage limits. Keep the actual verdict, run 3 summary, assertions, client version, model and timings under ignored `tests/.out/`. Depends on T009.
- [X] T011 [P] Link the scripted connection checks from story 001’s verification guide. Two wrong-password calls do not establish recovery after credentials change. Depends on T008.
- [X] T012 Leak search (SC-004): for each real value in the two profiles (server name, group name, the domain and account parts of `SCOM_USERNAME`, both passwords), run `git grep -i -F -- "<value>"` across the tree and in the staged changes (`git diff --cached`). Confirm no hits. Do this by hand, or have the agent run it without printing the values. Depends on T010, T011.
- [X] T013 After the verdict, add `docs/002-mcp-test-harness.md`, a terse overview per constitution Principle VII, in the same style as `docs/001-scom-connection-test.md`. Cover what it does in one sentence, the verdict, the three commands to run (create profiles, run the happy-path test, run the wrong-password test), and links to the proof, spec and both contracts. Depends on T010.

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: none.
- **Foundational (Phase 2)**: T002 and T003 are independent of each other and of T001.
- **User Story 1 (Phase 3)**:
  - T004 and T005 need the contracts only, so they can be written alongside T002 and T003. They can't run until both exist.
  - T006 is the owner's and can happen at any time.
  - T007 → T008 → T009 run in order, on the test machine, after T001–T006.
- **Polish (Phase 4)**: T010 after T009; T011 after T008; T012 after T010 and T011; T013 after T010.

### Parallel Opportunities

- T002, T003, T004, T005 (four separate files).
- T006 (owner) alongside any of the above.
- T011 alongside T010.

---

## Parallel Example: User Story 1

```text
Task: "Create the harness in tests/Invoke-McpTest.ps1"
Task: "Create the sanitising helper in tests/Save-McpTestResult.ps1"
Task: "Create specs/001-mcp-studio-base/tests/test-connection-happy.ps1"
Task: "Create specs/001-mcp-studio-base/tests/test-connection-wrong-password.ps1"
```

---

## Implementation Strategy

The story is the MVP; nothing follows it until its verdict (Principle IV).

1. T001–T005: the four scripts and the ignore rule. All can be written on a machine without lab access.
2. T006: the owner creates the two profiles on the test machine.
3. T007–T009: the three runs, in order. **Stop if blocked** and record the first blocking condition.
4. T010–T013: proof, the one-line note in story 001's proof, the leak search, then the `docs/` overview.

Timebox: half a day, with a checkpoint at any block.

---

## Notes

- Out of scope, do not add: tests for other tools or stories, building the server inside the harness, retries, CI, a test runner or discovery, an assertion library, Claude Desktop, creating or editing profiles from a script, or changes to the server.
- Pass or fail is never decided from the model's text.
- Up to four failed logons for account B across runs 2 and 3.
