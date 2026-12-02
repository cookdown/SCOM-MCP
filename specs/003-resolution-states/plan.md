# Implementation Plan: List alert resolution states

**Branch**: `003-resolution-states` | **Date**: 2026-11-18 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/003-resolution-states/spec.md`. Branch rebased onto `main` after story 002 merged (2026-11-18).

## Summary

A second tool, `scom_list_resolution_states`, returns every alert resolution state in the management group, built-in and custom, as `{ code, name, isSystem }` ordered by code. The tool reaches SCOM through `UseManagementGroup`, then `ManagementGroupConnection.Alerts` (a new, lazily created `AlertOperations`). That calls `OperationalData.GetMonitoringAlertResolutionStates()` once per connection, converts the result to an immutable Core list, and keeps it in the area's cache. Before the tool is added, the three projects move into folders with matching namespaces, and story 001's two scripts are re-run as a regression check. Two new test scripts, built on story 002's harness, prove the tool against the lab. The happy path depends on a custom state the owner creates, which no static table can contain.

## Technical Context

**Language/Version**: C# (latest). Host and Adapter target .NET Framework 4.8, x64. Core targets `netstandard2.0`. Test scripts use PowerShell 7.

**Primary Dependencies**: unchanged from story 001 (`ModelContextProtocol` 2.2.0, `Microsoft.Extensions.Hosting`, the SCOM SDK from `SCOM_SDK_PATH`). The harness and `Save-McpTestResult.ps1` from story 002 are used unchanged. No new packages.

**Storage**: an in-memory cache per connection. Test configuration in the git-ignored `.claude/expected-resolution-state.json`. Local results in `specs/003-resolution-states/tests/results/`.

**Testing**: the two scripted lab runs plus the regression check in [quickstart.md](quickstart.md). No unit test project.

**Target Platform**: the story 001 and 002 test machine.

**Project Type**: stdio MCP server (three projects), plus test scripts.

**Performance Goals**: none. One small configuration read per connection.

**Constraints**:
- No SDK type outside the Adapter. The result type lives in Core.
- `isSystem` comes only from the SDK property. Names come only from the catalogue, never from the SDK enum `SystemMonitoringAlertResolutionState`, which disagrees with it ([research R1](research.md#r1-the-sdk-call-and-what-it-returns)).
- `scom_test_connection` is unchanged on the wire.
- No committed file holds a server, account or custom state name.
- **Lab prerequisite**: the owner creates a custom resolution state before the tests run. If it cannot be created, the verdict is `blocked`.
- **Risk** (carried from story 001): Defender blocks newly built executables on the development workstation, so the runs need the test machine.

**Scale/Scope**: one new tool, one operation area, one Core type, two test scripts, a folder and namespace move across three projects.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.* Checked against constitution 1.2.0.

| Rule | Pre-design | Post-design |
|---|---|---|
| I. Lean proof first | Pass. One outcome, three verdicts, half-day timebox. | Pass. A custom state that cannot be created is a declared blocking condition. |
| II. Domain handoff | Pass. The spec carries the SDK call, target, expected output and trap. | Pass. The prototype's C02 code and lab test confirm the call, the `null` guard, numeric ordering and `IsSystem` behaviour (R1). |
| III. Narrow spec | Pass. | Pass. |
| IV. One story at a time | Pass. Story 002 has its verdict (`proved`) and is merged. Story 004 is not specified. | Pass. |
| V. Build only what the story uses | **Exception**: `BaseManagementGroupOperation` has one subclass, and `IOperations.ClearCache()` has no caller. | Exception recorded in [Complexity Tracking](#complexity-tracking). Everything else has a caller: `ScomSdkResolver.IsMissingSdk` has two (R5); `ManagementGroupConnection.Group` is `internal` and used by `AlertOperations` (R4). There is no `ResolutionStateList` wrapper, no `MemoryCache`, no lookup by code or name, no `InvalidateCaches()`, and no change to the harness or `Save-McpTestResult.ps1` (R2, R3, R8). |
| VI. Exactly two tests, trap detectable; Claude Code, Sonnet medium, unattended, structured results; scripts and results in the story folder | Pass. | Pass. The owner-created state defeats a static catalogue; strict ascending order defeats ordering by name. The code-range `isSystem` trap is reported unverified unless the chosen code exposes it. The story 001 rerun is a regression check, not a third test. |
| VII. One canonical record | Pass. | Pass. `proof.md` and `docs/003-resolution-states.md` follow the verdict. `research.md`, both contracts and `quickstart.md` name their readers. `data-model.md` is not generated: the spec's Key Entities and the tool contract define every shape. |
| Dependency injection | Pass. | Pass. `AlertTools` receives `IAuthorisedScomConnection` by injection and is found by `WithToolsFromAssembly()`. |
| SDK stays in the Adapter | Pass. | Pass. `ResolutionState` is a Core type. The Host sees only Core and Adapter types. |
| Scoped access | Pass. | Pass. The tool calls `UseManagementGroup(c => c.Alerts.GetResolutionStates())`, which returns an already materialised, immutable list. |
| Connection hides the SDK group | Pass. | Pass. `Alerts` is the only new public member. The SDK group is reachable only through an `internal` property, and the Adapter has no `InternalsVisibleTo`. |
| Lean with the SDK | Pass. | Pass. One parameterless call. No full objects beyond what the call returns, and no `Partial*` alternative exists for it. |
| Caching | Pass. Resolution states are configuration. | Pass. The cache is held by the area, per connection, and is discarded with the connection. What is cached is our own immutable Core list, not SDK objects. Failed reads are not cached (R3). |
| One identity, no fallback | Pass. | Pass. No connection change. |
| Text from SCOM is data | Pass. | Pass. Names appear only as `name` values. The tool description is fixed text. |

**Gate result**: pass, with one Principle V exception justified below. No unresolved clarifications.

## Project Structure

### Documentation (this feature)

```text
specs/003-resolution-states/
├── spec.md
├── plan.md                                  # this file
├── research.md                              # decisions and evidence (reader: implementer)
├── quickstart.md                            # the lab runs (reader: whoever runs the proof)
├── contracts/
│   ├── scom_list_resolution_states.md       # tool listing, output, caching (reader: implementer, tester)
│   └── test-scripts.md                      # what story 003's scripts add to story 002's contract (reader: implementer)
├── checklists/requirements.md
├── tests/                                   # written during implementation
│   ├── test-resolution-states-happy.ps1
│   ├── test-resolution-states-wrong-password.ps1
│   └── results/                             # local results from passing runs
└── proof.md                                 # written during implementation (Principle VII)
```

### Source Code (repository root)

`→` marks a moved file; `+` marks a new one.

```text
.gitignore                                   # + .claude/expected-resolution-state.json
src/
├── Cookdown.Scom.Mcp.Core/
│   ├── Configuration/
│   │   └── ScomConnectionOptions.cs         → namespace Cookdown.Scom.Mcp.Core.Configuration
│   └── Alerts/
│       └── ResolutionState.cs               + immutable: int Code, string Name, bool IsSystem
├── Cookdown.Scom.Mcp.Adapter/
│   ├── Connection/                          # namespace Cookdown.Scom.Mcp.Adapter.Connection
│   │   ├── IAuthorisedScomConnectionFactory.cs   →
│   │   ├── AuthorisedScomConnectionFactory.cs    →
│   │   ├── IAuthorisedScomConnection.cs          →
│   │   ├── AuthorisedScomConnection.cs           →
│   │   └── ManagementGroupConnection.cs          → + Alerts (Lazy<IAlertOperations>), + internal Group
│   └── Operations/                          # namespace Cookdown.Scom.Mcp.Adapter.Operations
│       ├── IOperations.cs                   + ClearCache()
│       ├── BaseManagementGroupOperation.cs  + abstract; protected Connection, protected Cache (ConcurrentDictionary)
│       └── Alerts/                          # namespace Cookdown.Scom.Mcp.Adapter.Operations.Alerts
│           ├── IAlertOperations.cs          + GetResolutionStates()
│           └── AlertOperations.cs           + read, order, convert, cache
└── Cookdown.Scom.Mcp.Host/
    ├── Program.cs                           # stays at root; using lines only
    ├── Tools/                               # namespace Cookdown.Scom.Mcp.Host.Tools
    │   ├── ConnectionTools.cs               → calls ScomSdkResolver.IsMissingSdk; otherwise unchanged
    │   └── AlertTools.cs                    + scom_list_resolution_states and ResolutionStatesResult
    └── Sdk/
        └── ScomSdkResolver.cs               → namespace Cookdown.Scom.Mcp.Host.Sdk; + IsMissingSdk(Exception), moved from ConnectionTools
docs/
└── 003-resolution-states.md                 # terse overview, after the verdict
```

**Structure Decision**: the three existing projects, reorganised into the folders FR-013 names and no others. Project files do not change, because SDK-style projects pick up files in subfolders. The tests live in the story folder and reuse story 002's top-level `tests/` scripts unchanged.

**Order of work**, so a fault is easy to place:

1. Move files and namespaces, and move `IsMissingSdk` into `ScomSdkResolver`. Build, then run story 001's two scripts (regression check, SC-003).
2. Add the Core type, the operations area and `Alerts` on the connection. Then add `AlertTools`. Build.
3. Owner creates the custom state and the expected-state file. Write the two test scripts and run them (SC-001, SC-002).
4. Write `proof.md` and `docs/003-resolution-states.md`, then run the leak search (SC-005).

**Key design points**, each detailed in research:

- Names and `isSystem` come only from the catalogue, never from the SDK's resolution-state enum (R1).
- Core's `ResolutionState` serialises to camelCase under the MCP SDK's defaults. The happy-path test asserts the field names, so a wrong assumption fails the run (R2).
- `Cache.GetOrAdd` stores only successful reads, so a failure is retried on the next call (R3).
- The happy-path test preserves custom names. The shared helper redacts secrets before saving the local result (R8).

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|-------------------------------------|
| `BaseManagementGroupOperation` (abstract) with one subclass, `AlertOperations` (Principle V: shared foundation used once) | The Adapter design names it as the shared base for every operation area, holding the protected `Connection` and `Cache` and the one `ClearCache()` implementation. Known upcoming development adds further operation areas on the same base. Owner decision in the story 003 prompt. | Putting `Connection` and the cache directly on `AlertOperations`, and extracting the base when the second area arrives. Rejected by the owner: the base is part of the agreed design, and building it now keeps every area on one shape from the start. |
| `IOperations.ClearCache()` with no caller in this story (Principle V: "an interface MUST have a caller") | The Adapter design defines `ClearCache()` on every area, for the connection's later `InvalidateCaches()`. The spec keeps it on the interface but lists calling it as out of scope. The same owner decision as the row above. | Leaving `IOperations` empty, or leaving it out until `InvalidateCaches()` is built. Rejected because the base class's `Cache` exists now, and the design fixes `ClearCache()` as its clearing contract. This exception should be closed by the story that adds reconnect or `InvalidateCaches()`. |
