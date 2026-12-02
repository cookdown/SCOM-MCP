# Feature Specification: Scripted MCP tests through Claude Code

**Created**: 2026-11-18

**Status**: Implemented

**Input**: Owner request (2026-11-18): a PowerShell harness that runs one MCP tool test through Claude Code from a git-ignored profile and returns a compact JSON summary. Per-story test scripts call it and assert on the result, so an agent running the build can check MCP behaviour unattended. Its first use is to re-run story 001's two tests as scripts. Governed by constitution 1.2.0, Principle VI.

**Source**: [constitution](../../.specify/memory/constitution.md) Principle VI; story 001 [spec](../001-mcp-studio-base/spec.md), [quickstart](../001-mcp-studio-base/quickstart.md), [contract](../001-mcp-studio-base/contracts/scom_test_connection.md) and [proof](../001-mcp-studio-base/proof.md); the owner's local launch scripts (`run-claude-*.bat`) and profiles (`.claude/scom-*.json`).

## Goal

An agent running the build can re-run story 001's two tests unattended and get a mechanical pass or fail for each, decided from the tool's structured result.

**Pass**: against the lab, the scripted happy-path test and the scripted wrong-password test both exit 0, and the happy-path test exits non-zero when it is run with the wrong-password profile. **Fail**: anything else.

## Domain handoff

The "domain" here is Claude Code driving an MCP server, not SCOM itself. SCOM behaviour is taken from story 001's handoff and proof.

| Item | Value |
|---|---|
| Known call | `claude -p "<prompt>"` with Sonnet at medium effort, `--mcp-config <profile>`, `--strict-mcp-config`, `--allowedTools mcp__<server-key>__<tool>` and `--output-format stream-json --verbose`. The stream carries the session's initial message (with the exact model and the Claude Code version), each tool call and its result, and the final result message. The owner's batch scripts already set the model, the effort and the MCP config; the plan confirms the exact flags from them. |
| Known target | The lab management group from story 001, through `scom_test_connection`, with two local profiles: one for lab account B with the right password, and one with a wrong password. |
| Expected output | One summary per run, for example `{ "toolCalls": 2, "results": [ { "isConnected": false, "error": "..." }, { "isConnected": false, "error": "..." } ], "model": "<exact model id>", "claudeCodeVersion": "<x.y.z>", "durationMs": 0, "harnessExitCode": 0 }`. |
| Likely trap | A **false pass**. The model answers in prose without calling the tool, calls it fewer times than asked, or paraphrases a result, and a check that reads the model's text, or a script that exits 0 regardless, reports success. Story 001's proof already shows the cost: the second call of Test 2 was asked for but not recorded. |

## Clarifications

### Session 2026-11-18

- Q: Where does each passing run write its summary? → A: Under the story’s ignored `tests/results/` directory. Raw output also stays local (FR-017, FR-018).

Other defaults are recorded in [Assumptions](#assumptions).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Re-run story 001's tests unattended (Priority: P1)

As the developer, or an agent (Opus or Fable) running the build for me, I run one script per test, passing the name of a local profile. Each script tells me pass or fail by its exit code and prints a short JSON summary I can read or quote in a proof, without opening Claude Code by hand.

**Why this priority**: it is the only story. It turns the manual lab procedure into something repeatable, and every later story's two tests will use the same harness (constitution Principle VI).

**Independent Test**: with the server built and the two lab profiles present, run the two story 001 test scripts, then run the happy-path script once more with the wrong-password profile.

**Acceptance Scenarios**:

1. **Happy path (the acceptance example, against the lab)**. **Given** the built server and the lab profile for account B, **When** the happy-path test script runs, **Then** the summary shows exactly one call to `scom_test_connection` whose result has `isConnected: true`, a non-empty `managementGroup`, and an `identity` that is not the account running the test, and that matches the profile's `SCOM_USERNAME` ignoring letter case but not exactly. The script exits 0.
2. **Named failure path: wrong password (against the lab)**. **Given** the wrong-password profile, **When** the wrong-password test script runs, asking for two calls in one session, **Then** the summary shows exactly two calls to `scom_test_connection`, both returning `isConnected: false` with a non-empty `error`, and neither returning an MCP error. The script exits 0.

**Trap detection in the acceptance example**: **Given** the wrong-password profile, **When** the *happy-path* test script runs, **Then** it exits non-zero and its summary shows why (`isConnected: false`). This is the run that proves a failing expectation is caught rather than reported as a pass. Both acceptance scenarios also fail if the tool was called fewer times than asked, whatever the model's prose says.

### Edge Cases

These behaviours are required (see the requirement numbers) but none of the three runs exercises them. The story's record reports each as unverified.

- The named profile does not exist (FR-003).
- The profile holds more than one server, or none (FR-004).
- The model does not call the tool at all (FR-010).
- A tool result is not valid JSON (FR-010).
- Claude Code itself fails, is not installed, or is not signed in (FR-010).
- The prompt is given as a file path rather than text (FR-002).

## Stop condition

The story stops when the three runs above have happened and one verdict is recorded: `proved`, `disproved` or `blocked`. If something blocks the story (for example Claude Code cannot run unattended on the test machine, the stream does not carry tool results, the model cannot be pinned, or the lab cannot be reached), the first blocking condition is recorded and work stops for a scope decision. The timebox is half a day, with a checkpoint at any block.

## Out of scope

- Tests for any tool other than `scom_test_connection`, and any story other than 001.
- Building the server. The harness runs whatever exe the profile points to; the caller builds first.
- Proving FR-017 of story 001 (a failed connect is not cached). Two identical wrong-password results cannot tell a retried connect from a remembered failure, so FR-017 stays unverified. The second call does settle the other half of story 001's scenario 2: the server survives a failed connect and answers again.
- Running in CI, on a schedule, or in parallel.
- Retrying a run when the model misbehaves. A run that does not call the tool as asked fails.
- A shared assertion library, test discovery, or a runner for many scripts (Principle V: wait for a second story).
- Claude Desktop or any client other than Claude Code.
- Creating, editing or committing profiles. The harness only reads them.
- Changing the server, for example to report its process ID.

## Requirements *(mandatory)*

### Functional Requirements

**Harness**

- **FR-001**: There MUST be one harness script, `tests/Invoke-McpTest.ps1`, that runs one Claude Code session against the server and reports on it.
- **FR-002**: The harness MUST take three required parameters: `-Profile` (a profile name), `-Tool` (the tool's name as the server exposes it, such as `scom_test_connection`) and `-Prompt` (prompt text, or a path to a file holding it). There are no defaults.
- **FR-003**: `-Profile <name>` MUST resolve to `.claude/scom-<name>.json` in the repository. If the file does not exist, the harness MUST exit non-zero without starting Claude Code, and list the profile names it did find. It MUST NOT fall back to any other profile or configuration (constitution: one identity, no fallback).
- **FR-004**: The profile MUST name exactly one MCP server. The harness reads that server's key to build the allowed tool name (`mcp__<key>__<tool>`). If the profile names no server or more than one, the harness exits non-zero without starting Claude Code.
- **FR-005**: The harness MUST run Claude Code non-interactively with Sonnet at medium effort (constitution Principle VI), only the profile's MCP server (strict MCP config), only the named tool allowed, and the session streamed as JSON.
- **FR-006**: The raw stream MUST be written to a git-ignored folder in the repository, one file per run, named with the run's start time, profile and tool.
- **FR-007**: The harness MUST print one JSON summary to stdout and nothing else there: the number of calls to the named tool, each call's structured result in call order, whether any call returned an MCP error, the exact model, the Claude Code version, the run's duration, Claude Code's exit code and the raw output file's path.
- **FR-008**: The harness MUST NOT print, log or write to the summary any part of the profile's `env` block, and MUST NOT echo the profile's contents. Diagnostics go to stderr.
- **FR-009**: The harness MUST read results only from the tool results in the stream, never from the model's text.
- **FR-010**: The harness MUST exit non-zero on a mechanical failure only: the profile is missing or malformed, Claude Code fails or cannot start, the tool is never called, or a tool result is not valid JSON. A result that is valid but unexpected (for example `isConnected: false`) is not a harness failure.

**Story 001 test scripts**

- **FR-011**: Story 001's two tests MUST be committed as `specs/001-mcp-studio-base/tests/test-connection-happy.ps1` and `specs/001-mcp-studio-base/tests/test-connection-wrong-password.ps1`, each taking `-Profile` as a required parameter, calling the harness, and asserting on its summary.
- **FR-012**: Each test script MUST exit 0 when every assertion holds and non-zero otherwise, and MUST print the harness summary followed by one line per assertion stating pass or fail. A non-zero exit from the harness is a test failure.
- **FR-013**: The happy-path script MUST assert: exactly one tool call; `isConnected` is `true`; `managementGroup` is non-empty; `identity` is not the account running the script; `identity` equals the profile's `SCOM_USERNAME` ignoring case; and `identity` does not equal it exactly. If the last assertion fails, the script reports the identity check as **unverified**, not failed, as story 001's quickstart does.
- **FR-014**: The wrong-password script MUST ask for two calls in one session and assert: exactly two tool calls; both return `isConnected: false` with a non-empty `error`; and no MCP error.
- **FR-015**: Test scripts MAY read the profile to make an assertion (FR-013 needs `SCOM_USERNAME`), but MUST NOT print any of its values.
- **FR-016**: No committed script MAY contain a server name, account name or password.

**Local results**

- **FR-017**: When every assertion holds, a test script MUST write the run's summary, sanitised, to `specs/<story>/tests/results/<test>.json` (for example `specs/001-mcp-studio-base/tests/results/test-connection-happy.json`), overwriting the previous file. This file is the test's last known good local result. A failing run MUST NOT write or change it, so the trap-check run leaves the happy-path result untouched.
- **FR-018**: *(Amended 2026-11-18 by the constitution's Redaction section; the original rule replaced server, group, identity and raw output with placeholders.)* Redaction MUST replace only values that look like a password or secret key with `<redacted>`: any property whose name looks like a secret, and any `name=value` secret pair inside a string. Lab names (server, group, identity) and the raw output path are kept. The script MUST also check that no secret value from the profile's `args` or `env` appears anywhere in the redacted text, and fail without writing the file if one does. Error text from SCOM, the model id, the Claude Code version, call counts and durations are kept.

### Key Entities

| Entity | What it is |
|---|---|
| Profile | A git-ignored MCP config at `.claude/scom-<name>.json`, naming one server (its command, launch arguments and `env`, including credentials). Owned by the developer; never committed. |
| Harness | `tests/Invoke-McpTest.ps1`. Runs one session and reports mechanically. Knows nothing about what a correct result is. |
| Test script | A per-story script under `specs/<story>/tests/`. Holds the expectations and decides pass or fail. |
| Run summary | The harness's stdout JSON (FR-007). Holds lab names, which are kept; only secrets are redacted. |
| Local result | The sanitised summary of a test's last passing run, at `specs/<story>/tests/results/<test>.json` (FR-017, FR-018). Generated locally on a passing run. |
| Raw output | The full stream for one run. Bulky and not checked for secrets; stays local. |

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Against the lab, the happy-path script exits 0 and the wrong-password script exits 0, each in a single unattended run with no prompts.
- **SC-002**: The happy-path script run with the wrong-password profile exits non-zero (the trap check).
- **SC-003**: The wrong-password run's summary shows two tool calls in one session, settling the second-call condition of story 001's scenario 2.
- **SC-004**: No committed file contains a server name, account name or password (checked by searching the committed tree for the real values).
- **SC-005**: The two passing runs leave two local results under `specs/001-mcp-studio-base/tests/results/`, and the trap-check run leaves the happy-path result unchanged.
- **SC-006**: The story closes with one verdict and one proof record that identifies the scripts to regenerate results, quotes the trap-check run's summary sanitised, and states the exact model, the Claude Code version, and every case left unverified.

## Documentation

Per constitution 1.2.0, Principle VII:

- **Proof record**: `specs/002-mcp-test-harness/proof.md`. It covers how to create a profile (the keys, with placeholders), how to run the harness and the two test scripts, what the summary holds, where local results go, and the proof itself. It identifies the scripts to regenerate results rather than repeating them.
- **Overview**: `docs/002-mcp-test-harness.md`, terse, added once the verdict is in.

## Assumptions

- **Profile format**: each `.claude/scom-<name>.json` is a Claude Code MCP config (`{ "mcpServers": { "<key>": { "command", "args", "env" } } }`), as the owner's batch scripts already pass to `--mcp-config`. The owner creates the two profiles this story needs, for example `scom-lab` and `scom-lab-wrong-password`.
- **One session is one server process**: Claude Code starts a stdio server once per session. If the server crashed after the first call, the second call would come back as an MCP error, which FR-014 checks for. That is how the summary shows the same server answered both calls, without the server reporting its process ID.
- **The account running the script is the account running the server**: Claude Code launches the server as the same Windows user, so FR-013 compares `identity` with the current user's `DOMAIN\user`.
- **Model choice**: "Sonnet" resolves to the newest Sonnet that Claude Code offers. The exact model is recorded from the stream, not pinned further.
- **Sign-in**: Claude Code is installed and signed in on the test machine, and may run non-interactively there.
- **Test machine**: the same kind of machine as story 001's runs: allowed to run the built exe, with the SCOM SDK and access to the lab.
- **Where the tests live**: story 001's test scripts live with story 001, because they test it. This story's proof records their results, because this story is what they prove.
- **Timebox**: half a day, as for story 001.
- **Account lockout**: the two runs with the wrong-password profile make up to four failed logons for account B (two calls each). The lab's lockout threshold allows this.

## Decisions

- 2026-11-18: The test client is Claude Code with Sonnet at medium effort (constitution 1.2.0).
- 2026-11-18: The harness requires a named profile and never looks for or assumes one.
- 2026-11-18: The harness checks mechanics; test scripts hold expectations; an Opus or Fable agent running the build reads the summaries, and its judgement is a note in the proof, not the verdict.
