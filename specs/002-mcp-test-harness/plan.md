# Implementation Plan: Scripted MCP tests through Claude Code

**Branch**: `002-mcp-test-harness` | **Date**: 2026-11-18 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/002-mcp-test-harness/spec.md`. Owner note: the harness uses the already signed-in Claude Code CLI (2026-11-18).

## Summary

A PowerShell 7 harness, `tests/Invoke-McpTest.ps1`, runs one non-interactive Claude Code session (Sonnet, medium effort) with only the profile's MCP server and only the named tool available. It reads the streamed JSON for the model, the version, each tool call and each structured result, and prints one summary with a mechanical exit code. Story 001's two tests become scripts in `specs/001-mcp-studio-base/tests/` that assert on that summary. A shared `tests/Save-McpTestResult.ps1` sanitises a passing run's summary and saves it as the test’s last passing local result. A probe with a stand-in MCP server confirmed the flags, the stream shape, and that one session uses one server process ([research](research.md)).

## Technical Context

**Language/Version**: PowerShell 7 or later (`#Requires -Version 7`).

**Primary Dependencies**: Claude Code CLI, already installed and signed in (verified with 2.1.327). No modules.

**Storage**: files only. Raw streams in `tests/.out/` (git-ignored); local results in `specs/<story>/tests/results/`.

**Testing**: the three lab runs in [quickstart.md](quickstart.md). No test project; the harness is proved by the runs it exists to perform.

**Target Platform**: the story 001 test machine (Windows, the built server allowed to run, lab access).

**Project Type**: command-line scripts.

**Performance Goals**: none. One run takes seconds to a minute; a fixed 300-second timeout stops a hung run ([research R6](research.md#r6-powershell-version-and-layout)).

**Constraints**:
- Never print or commit a profile's `env` values, or any server, group or account name.
- Decide pass or fail only from structured tool results, never from the model's text.
- Exactly three harness parameters, all required, with no fallback profile.
- **Risk** (carried from story 001): Defender blocks newly built executables on the development workstation. The runs need the test machine. Otherwise the verdict is `blocked`. On a blocked machine, the harness reports `failure: server`, because the exe never starts.

**Scale/Scope**: one harness, one sanitising helper, two test scripts, three runs.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.* Checked against constitution 1.2.0.

| Rule | Pre-design | Post-design |
|---|---|---|
| I. Lean proof first | Pass. One outcome, three verdicts, half-day timebox. | Pass. The Defender risk is a declared blocking condition. |
| II. Domain handoff | Pass. Known call, target, expected output and trap (false pass) are in the spec. | Pass. The probe verified the call and the stream (R1–R4). |
| III. Narrow spec | Pass. | Pass. |
| IV. One story at a time | Pass. Story 001 has its verdict (`proved`). | Pass. |
| V. Build only what the story uses | Pass. | Pass. Two harness-side scripts, each with two callers in this story. No runner, discovery, retries, CI or assertion library. `Save-McpTestResult.ps1` is shared code for a shared safety invariant (no secrets committed), as Principle V allows. |
| VI. Exactly two tests, trap detectable; Claude Code, Sonnet medium, unattended, structured results; scripts and results in the story folder | Pass. | Pass. The third run is the trap check the spec names. The model is checked from the stream (exit 5). The tool is forced with `--tools ""`. |
| VII. One canonical record | Pass. | Pass. `proof.md` is the record and identifies the scripts to regenerate results. `research.md`, both contracts and `quickstart.md` name their readers. `data-model.md` is not generated, because the spec's Key Entities and the two contracts already define every shape. The `docs/` overview follows the verdict. |
| Dependency injection, SDK stays in the Adapter, scoped access, connection hides the SDK group, lean with the SDK, caching | N/A. No server code changes. | N/A. |
| One identity, no fallback | Pass. The profile is required by name. | Pass. A missing profile exits 2 with the list of profiles found; nothing is guessed. |
| Text from SCOM is data | Pass. | Pass. Error text is kept as a data field in results. The model's prose is not read. |

**Gate result**: pass. No unresolved clarifications.

## Project Structure

### Documentation (this feature)

```text
specs/002-mcp-test-harness/
├── spec.md
├── plan.md                         # this file
├── research.md                     # decisions and evidence (reader: implementer)
├── quickstart.md                   # the three lab runs (reader: whoever runs the proof)
├── contracts/
│   ├── invoke-mcptest.md           # harness parameters, summary, exit codes (reader: implementer, test authors)
│   └── test-scripts.md             # test scripts, local results, sanitising (reader: implementer, test authors)
├── checklists/requirements.md
└── proof.md                        # written during implementation (Principle VII)
```

### Source Code (repository root)

```text
.gitignore                          # add tests/.out/
tests/
├── Invoke-McpTest.ps1              # the harness (contracts/invoke-mcptest.md)
├── Save-McpTestResult.ps1          # sanitise, leak-check, write the local result (contracts/test-scripts.md)
└── .out/                           # raw streams, git-ignored
specs/001-mcp-studio-base/
├── proof.md                        # rerun guidance for Test 2
└── tests/
    ├── test-connection-happy.ps1
    ├── test-connection-wrong-password.ps1
    └── results/                    # local results from passing runs, written only by passing runs
docs/
└── 002-mcp-test-harness.md         # terse overview, after the verdict
```

**Structure Decision**: the harness and its helper live in a top-level `tests/` folder because they serve every story. Each story's test scripts and results live in that story's folder, as constitution 1.2.0 requires. No server project changes.

**Key design points**, each detailed in research:
- `--tools ""` plus `--strict-mcp-config` leaves the profile's one tool as the only tool the model has (R1).
- Results come from `tool_use_result.structuredContent` on the stream's user messages, falling back to parsing the result text (R2, R4).
- The model is checked from the init message; the effort is fixed and recorded as requested, because the stream does not report it (R2).
- One session is one server process (R3), so the wrong-password test's two calls, with no MCP error, show the server survived a failed connect.

## Complexity Tracking

No constitution violations. One choice is recorded because it could look like speculative structure:

| Item | Why it is here | Simpler alternative rejected because |
|---|---|---|
| `tests/Save-McpTestResult.ps1` as a separate script | Both test scripts need the same sanitising and leak check before writing a local result; it is a safety invariant (no secrets committed). | Writing it into each test script would duplicate a security rule; putting it in the harness would make the harness decide pass or fail, which the spec forbids. |
