# Implementation Plan: SCOM connection proof on the Cookdown SCOM MCP base

**Branch**: `001-mcp-studio-base` | **Date**: 2026-11-17 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/001-mcp-studio-base/spec.md`. Owner note for planning: the build machine will have the environment variables it needs set, so the build reads the SDK location from `SCOM_SDK_PATH` and does not search for it.

## Summary

A `net48` x64 stdio MCP server exposes one tool, `scom_test_connection`. It connects to the configured management server through an Adapter-layer connection that keeps the SDK `ManagementGroup` private, then returns `isConnected`, the group name and the identity SCOM reports (`GetUserName()`). It is proven by two manual lab runs: one connect as a second account, one with a wrong password. Most of the host and SDK loading is adapted from cookdown. What is new is the narrowed connection interface, explicit credentials, and an identity read from SCOM.

## Technical Context

**Language/Version**: C# (latest), .NET Framework 4.8, x64 exe. Core is `netstandard2.0`.

**Primary Dependencies**: `ModelContextProtocol` 2.2.0, `Microsoft.Extensions.Hosting` 10.0.10 and `Microsoft.NETFramework.ReferenceAssemblies` 1.0.3. The SCOM SDK (`Microsoft.EnterpriseManagement.Core`, `.OperationsManager`) is compiled against from `SCOM_SDK_PATH` and never shipped. See [research R1 and R3](research.md).

**Storage**: N/A.

**Testing**: two manual lab runs per [quickstart.md](quickstart.md). No test project.

**Target Platform**: Windows with .NET Framework 4.8 and the SCOM SDK, launched by Claude Desktop over stdio.

**Project Type**: stdio MCP server (console exe) with a Core library and an Adapter library.

**Performance Goals**: none in scope.

**Constraints**:
- stdout carries MCP traffic only.
- No SDK binaries in the build output.
- One identity per connection, with no fallback.
- The password is never logged or returned.
- **Risk**: Defender blocks newly built executables on the development workstation ([research R2](research.md#r2-defender-blocks-newly-built-executables-on-the-development-workstation)). The lab runs need a machine where the exe may run. Otherwise the verdict is `blocked`.

**Scale/Scope**: one management group, one connection, one tool.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

| Rule | Pre-design | Post-design |
|---|---|---|
| I. Lean proof first | Pass. One outcome, three verdicts, half-day timebox. | Pass. The R2 risk is pre-declared as a blocking condition, not something to work around. |
| II. Domain handoff | Pass. Spec carries the SDK call, target, expected output and trap. | Pass. Reflection confirmed the SDK calls exist (R4). |
| III. Narrow spec | Pass. | Pass. |
| IV. One story at a time | Pass. No follow-on story planned. | Pass. |
| V. Build only what the story uses | Pass. | Pass. Every type has a caller (see [Complexity Tracking](#complexity-tracking)). There is no `IOperations` or `IAlertOperations` yet, no caching, no logging in the Adapter, no shipped `appsettings.json` and no build-time SDK search. |
| VI. Exactly two tests, trap detectable | Pass. | Pass. Account A ≠ account B, and letter case is altered (quickstart). |
| VII. One canonical record | Pass. | Pass. One proof record, [proof.md](proof.md), plus the terse `docs/` overview (constitution 1.1.0). `research.md`, the contract and `quickstart.md` each name their reader; facts are linked, not repeated. `data-model.md` is not generated, because the spec's Key Entities and the contract already cover it. |
| Dependency injection | Pass. | Pass. `AddMcpServer()`, with the factory and connection as singletons. |
| SDK stays in the Adapter | Pass. | Pass. Only the Adapter has SDK references. The host's `ScomSdkResolver` loads assemblies by name and mentions no SDK types. |
| Scoped access | Pass. | Pass. The tool reaches SCOM only through `UseManagementGroup<T>` and materialises its result inside the callback. |
| Connection hides the SDK group | Pass. | Pass. `ManagementGroupConnection` exposes no SDK type. |
| Lean with the SDK | Pass. | Pass. The only SDK calls are `Name`, `IsConnected` and `GetUserName()`; no objects are loaded. |
| Caching | N/A. | N/A. Nothing is cached. |
| One identity, no fallback | Pass. | Pass. No default server. The identity comes from SCOM (FR-014). Windows-account mode is the configured identity when both variables are unset (spec assumption). |
| Text from SCOM is data | Pass. | Pass. The group name and error text are returned as labelled fields. |

**Gate result**: pass. No unresolved clarifications.

## Project Structure

### Documentation (this feature)

```text
specs/001-mcp-studio-base/
├── spec.md
├── plan.md                         # this file
├── research.md                     # decisions and evidence (reader: implementer)
├── quickstart.md                   # the two lab test runs (reader: tester)
├── proof.md                        # canonical record: setup, verdict, results (Principle VII)
├── contracts/
│   └── scom_test_connection.md     # tool input/output (reader: implementer, tester)
└── checklists/requirements.md
```

### Source Code (repository root)

```text
Directory.Build.props              # LangVersion, Nullable, warnings as errors; ScomSdkPath from SCOM_SDK_PATH, fail if missing (R3)
Cookdown.Scom.Mcp.slnx
src/
├── Cookdown.Scom.Mcp.Core/        # netstandard2.0
│   └── ScomConnectionOptions.cs    # ManagementServer (no default); section "Scom"
├── Cookdown.Scom.Mcp.Adapter/     # net48; the only project with SDK references (Private=false)
│   ├── IAuthorisedScomConnectionFactory.cs
│   ├── AuthorisedScomConnectionFactory.cs
│   ├── IAuthorisedScomConnection.cs      # UseManagementGroup<T>(Func<ManagementGroupConnection, T>)
│   ├── AuthorisedScomConnection.cs       # validate config, read credentials, connect under lock, don't cache failure, dispose
│   └── ManagementGroupConnection.cs      # private SDK group; IsConnected, ManagementGroupName, ManagementServer, Identity
└── Cookdown.Scom.Mcp.Host/        # net48 x64 exe "cookdown-scom-mcp"; AfterBuild guard: no SDK dlls in output (R8)
    ├── Program.cs                  # resolver first; content root = exe folder; SCOM_ env; stderr logging; DI; tool-list cache hints; SDK-missing warning
    ├── ScomSdkResolver.cs          # copied from cookdown; message text renamed to this exe
    └── ConnectionTools.cs          # scom_test_connection + its result class (contract)
docs/
└── 001-scom-connection-test.md     # terse overview; the canonical record is specs/001-mcp-studio-base/proof.md
```

**Structure Decision**: three projects, because the spec (FR-018) and the architecture constraints separate Core, Adapter and host. There are no tests folders: both tests are manual lab runs. Names match the reference implementation `cookdown-scom-mcp` (`Cookdown.Scom.Mcp.*`, exe `cookdown-scom-mcp`): only the GitHub repo name differs, and the two never ship or install together (owner decision, 2026-11-18; the draft's "MCP Studio" was a slip). The feature folder keeps its `001-mcp-studio-base` ID.

**Key design points**, each detailed in research:
- Nothing throws during DI resolution or in `Create`. All validation and the connect happen on the first `UseManagementGroup` call, inside the tool's `try` (R6).
- The tool maps a missing-SDK load failure to `ScomSdkResolver.NotFoundMessage`, and any other exception to its message (R6).
- The identity is read once with `GetUserName()` right after the connect succeeds (R4).

## Complexity Tracking

No constitution violations. Two choices are recorded because they could look like speculative structure:

| Item | Why it is here | Simpler alternative rejected because |
|---|---|---|
| `IAuthorisedScomConnectionFactory` with a single implementation | Required by FR-011 and the architecture board. Its caller in this story is the DI registration in `Program`. | Registering `AuthorisedScomConnection` directly would contradict the spec. The owner can drop FR-011 if they prefer. |
| `AfterBuild` guard against SDK dlls in the output | Safety invariant (licensing), which Principle V allows. | Relying on `Private=false` alone would let a project-reference change silently ship Microsoft binaries. |
