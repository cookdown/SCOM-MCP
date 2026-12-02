# Feature Specification: List alert resolution states

**Created**: 2026-11-18

**Status**: Implemented

**Input**: Owner's story 003 specify prompt (2026-11-18): an operator lists every alert resolution state in the management group, built-in and custom, through a new tool `scom_list_resolution_states`; the C# projects move into folders as part of the story. Governed by constitution 1.2.0.

**Source**: [constitution](../../.specify/memory/constitution.md); prototype design notes (`adapter-components.md`) (Adapter design: connection, operation areas, caching rules); prototype design notes (`alert-operations-sdk-usage.md`) (validated SDK usage, row C02 ResolutionStateCatalogue, prototype tool `scom_list_resolution_states`); story 001 [spec](../001-mcp-studio-base/spec.md) and [proof](../001-mcp-studio-base/proof.md) (connection shell); story 002 [spec](../002-mcp-test-harness/spec.md) (test harness `tests/Invoke-McpTest.ps1`).

## Goal

From an MCP client, an operator lists every alert resolution state in the management group, built-in and custom, with its code and name.

**Pass**: against the lab, `scom_list_resolution_states` returns the full catalogue ordered by code, including the lab's custom states marked as not built-in. **Fail**: anything else.

## Domain handoff

| Item | Value |
|---|---|
| Known SDK call | `ManagementGroup.OperationalData.GetMonitoringAlertResolutionStates()`, reading `ResolutionState` (byte), `Name` and `IsSystem` from each `MonitoringAlertResolutionState`. |
| Known target | The lab management group from story 001. Before the tests run, the owner creates at least one custom resolution state in the lab (in the SCOM console: Administration, Settings, Alerts). Its code and name are recorded in local, git-ignored configuration that the test script reads. |
| Expected output | The 7 built-in states with `isSystem: true` (0 New, 247 Awaiting Evidence, 248 Assigned To Engineering, 249 Acknowledged, 250 Scheduled, 254 Resolved, 255 Closed) plus every custom state with `isSystem: false`, including the one the owner created, all ordered by code. |
| Likely trap | **A hard-coded or partial catalogue.** Returning the well-known built-in states (as integrations often do from a static table) looks right but drops custom states, or shows them as unknown. Secondary: `isSystem` taken from the code range instead of the SDK property; ordering by name instead of code. |

## User Scenarios & Testing *(mandatory)*

### User Story 1 - List every resolution state (Priority: P1)

As an operator using an MCP client, I ask for the alert resolution states in my management group and get every one, built-in and custom, with its code, its name, and whether it is built-in, in code order. I can then read or set an alert's resolution state knowing what each code means in this management group, not just in a default install.

**Why this priority**: it is the only story. Resolution states are the vocabulary for every later alert read or update, and a management group's custom states are exactly what a static table gets wrong.

**Independent Test**: with the server built, the lab profile present, and the owner's custom state created in the lab, run the happy-path test script; then run the wrong-password test script with the wrong-password profile.

**Acceptance Scenarios**:

1. **Happy path (the acceptance example, against the lab)**. **Given** the built server, the lab profile for account B, and the owner-created custom state recorded in local configuration, **When** the happy-path test script calls `scom_list_resolution_states` once, **Then** the result has no `error` and its `resolutionStates` contain: the 7 built-in states, each with its expected code and name and `isSystem: true`; the owner-created state with its configured code and name and `isSystem: false`; every other row with `isSystem: false`; and every row in strictly ascending code order. The script exits 0.
2. **Named failure path: wrong password (against the lab)**. **Given** the existing wrong-password profile, **When** the wrong-password test script asks for two calls to `scom_list_resolution_states` in one session, **Then** both calls return a non-empty `error` and no `resolutionStates`, and neither returns an MCP error. The script exits 0.

**Trap detection in the acceptance example**: the owner-created state cannot come from any static list, so an implementation that returns a hard-coded or partial catalogue fails scenario 1. Ordering by name also fails scenario 1, because the built-in names in alphabetical order (Acknowledged, Assigned To Engineering, Awaiting Evidence, Closed, New, ...) are not in code order. `isSystem` derived from the code range is caught only if the owner's custom code falls inside a range such a rule would treat as built-in; otherwise the proof reports that secondary trap as unverified.

### Edge Cases

These behaviours are required but neither test exercises them. The proof record reports each as unverified.

- The SCOM SDK assemblies are missing: the tool returns the same `error` text as `scom_test_connection` does (FR-005).
- A second call on the same live connection is answered from the area's cache rather than a new SDK read (FR-011). The happy path calls once; the wrong-password path never connects.
- A custom state created or renamed in the console while the server holds a connection is not seen until the connection is discarded (FR-011). Each test run starts a new server process, so the owner creates the custom state before running the tests.
- The lab holds custom states other than the owner's: each must appear with `isSystem: false` (asserted by FR-016), but the script cannot know that none is missing. The proof records the count returned and the count the console shows.

## Stop condition

The story stops when both tests have run and one verdict is recorded: `proved`, `disproved` or `blocked`. If something blocks the story (for example the custom state cannot be created in the lab, or the SDK call is refused for account B), the first blocking condition is recorded and work stops for a scope decision. The timebox is half a day, with a checkpoint at any block.

## Out of scope

- Alerts of any kind, including `GetManagementGroupAlerts` and `scom_list_recent_alerts` (story 004).
- Creating, renaming or deleting resolution states.
- Calling `ClearCache()`, or adding `InvalidateCaches()`, reconnect or the interval health check. `ClearCache()` exists on the interface because the design defines it, but nothing calls it in this story.
- Connection-wide caches (groups, management packs, overrides) and a resolution-state cache on the connection.
- Single-item `MemoryCache` lookups.
- Lookup of one state by code or name.
- Restricted-role identities. The proof runs as lab account B, as in story 001.
- Any client other than Claude Code.
- Folders or namespaces for areas this story does not build.
- Moving `ConnectionTestResult` or changing any part of `scom_test_connection` other than its file's folder and namespace.
- Changing the harness `tests/Invoke-McpTest.ps1`.

## Requirements *(mandatory)*

### Functional Requirements

**Tool**

- **FR-001**: The server MUST expose a tool named `scom_list_resolution_states` that takes no inputs and is marked read-only, idempotent and not open-world, returning structured content.
- **FR-002**: On success the tool MUST return `{ "resolutionStates": [ { "code": <0-255>, "name": "<text>", "isSystem": <bool> }, ... ] }`, with `code` taken from each state's `ResolutionState`, `name` from its `Name` as SCOM returns it, and `isSystem` from its `IsSystem` property. `isSystem` MUST NOT be derived from the code.
- **FR-003**: `resolutionStates` MUST hold every resolution state SCOM returns for the management group, and only those. It MUST NOT be filled, completed or relabelled from a static table.
- **FR-004**: `resolutionStates` MUST be ordered by `code`, ascending.
- **FR-005**: Any failure (the connection cannot be made, the SDK is missing, or the read throws) MUST be returned as a result with a non-empty `error` and no `resolutionStates`, never as an MCP error. A missing SDK MUST give the same `error` text as `scom_test_connection`.
- **FR-006**: State names are SCOM text. They MUST appear only as `name` values in the result, never in the tool's title or description.
- **FR-007**: The tool MUST reach SCOM only through `IAuthorisedScomConnection.UseManagementGroup<T>(...)`, and the list MUST be fully materialised inside that callback.

**Adapter**

- **FR-008**: `ManagementGroupConnection` MUST expose `Alerts : IAlertOperations`, created on first use through a private `Lazy<IAlertOperations>`, one per connection. It MUST still never expose the SDK `ManagementGroup`.
- **FR-009**: `IOperations` MUST define `ClearCache()`. `IAlertOperations : IOperations` MUST define `GetResolutionStates()` and nothing else.
- **FR-010**: `BaseManagementGroupOperation` MUST be abstract, implement `IOperations`, and hold a protected `Connection` and a protected `Cache`; its `ClearCache()` clears that cache. `AlertOperations : BaseManagementGroupOperation, IAlertOperations` MUST be its only subclass in this story.
- **FR-011**: `GetResolutionStates()` MUST read the catalogue from the SDK on its first call on a connection, keep it in the area's `Cache`, and answer later calls on the same connection from that cache. The cache belongs to the area, which belongs to one `ManagementGroupConnection`, so it is discarded with the connection. There MUST be no resolution-state cache on the connection itself.
- **FR-012**: The resolution-state result type MUST live in Core and contain no SDK type. The Host MUST NOT reference an SDK type to build the tool's result.

**Code organisation**

- **FR-013**: The C# projects MUST be organised into these folders, with namespaces matching the folders, and no other new folders:
  - Adapter: `Connection/` (`IAuthorisedScomConnectionFactory`, `AuthorisedScomConnectionFactory`, `IAuthorisedScomConnection`, `AuthorisedScomConnection`, `ManagementGroupConnection`); `Operations/` (`IOperations`, `BaseManagementGroupOperation`); `Operations/Alerts/` (`IAlertOperations`, `AlertOperations`).
  - Core: `Configuration/` (`ScomConnectionOptions`); `Alerts/` (the resolution-state result type).
  - Host: `Tools/` (`ConnectionTools`, `AlertTools`); `Sdk/` (`ScomSdkResolver`); `Program.cs` stays at the project root.
- **FR-014**: The move MUST NOT change `scom_test_connection` behaviour. Story 001's two test scripts MUST still pass after it. That rerun is a regression check, not one of this story's two tests.

**Tests**

- **FR-015**: This story's two tests MUST be committed as `specs/003-resolution-states/tests/test-resolution-states-happy.ps1` and `specs/003-resolution-states/tests/test-resolution-states-wrong-password.ps1`. Each takes `-Profile` as a required parameter, calls `tests/Invoke-McpTest.ps1` unchanged with the one tool `scom_list_resolution_states`, decides only from the harness summary's structured results, prints the summary followed by one pass or fail line per assertion, and exits 0 only when every assertion holds. A non-zero exit from the harness is a test failure.
- **FR-016**: The happy-path script MUST assert: exactly one tool call; no MCP error; no `error`; each of the 7 built-in states present with its expected code, its expected name and `isSystem: true`; the configured custom state present with its configured code and name and `isSystem: false`; every row whose code is not one of the 7 built-in codes has `isSystem: false`; and codes strictly ascending.
- **FR-017**: The wrong-password script MUST ask for two calls in one session and assert: exactly two tool calls; both return a non-empty `error`; neither returns `resolutionStates`; and no MCP error.
- **FR-018**: The custom state's code and name MUST come from local, git-ignored configuration or the environment, never from a committed file. If they are missing, the happy-path script MUST exit non-zero, saying what is missing, without starting Claude Code.
- **FR-019**: When every assertion holds, a test script MUST write the run's summary, with secrets redacted as story 002 requires, to `specs/003-resolution-states/tests/results/<test>.json`, overwriting the previous file; a failing run MUST NOT write or change it. *(Amended 2026-11-18 by the constitution's Redaction section: custom state names are no longer replaced by a placeholder or leak-checked.)*

### Key Entities

| Entity | What it is |
|---|---|
| Resolution state | One entry in the management group's catalogue: a code from 0 to 255, a name, and whether SCOM marks it as built-in (`isSystem`). |
| Resolution-state list | The tool's result: every resolution state in the management group, in code order. Its type lives in Core and holds no SDK type. |
| Alert operations area | The Adapter's alert area (`IAlertOperations`), reached through `ManagementGroupConnection.Alerts`. Owns the resolution-state cache for its connection. |
| Custom state configuration | The owner's local, git-ignored record of the custom state's code and name. Never committed. |
| Local result | The summary of a test's last passing run, with secrets redacted, under `specs/003-resolution-states/tests/results/`. |

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Against the lab, the happy-path script exits 0 in a single unattended run.
- **SC-002**: Against the lab, the wrong-password script exits 0 in a single unattended run, showing two tool calls in one session.
- **SC-003**: After the code move, story 001's two test scripts both exit 0 (regression check).
- **SC-004**: The number of states the tool returns equals the number the SCOM console lists under Administration, Settings, Alerts, as recorded in the proof.
- **SC-005**: No committed file contains a server name, account name, password or the custom state's name (checked by searching the committed tree for the real values).
- **SC-006**: The story closes with one verdict and one proof record that identifies the scripts to regenerate results and states the exact model, the Claude Code version, the effective identity, the elapsed time, and every case left unverified.

## Documentation

Per constitution 1.2.0, Principle VII:

- **Proof record**: `specs/003-resolution-states/proof.md`. It covers what the operator can now do, how to create the custom state and record it in local configuration (with placeholders), how to run the two test scripts and the regression check, and the proof itself. It identifies the scripts to regenerate results rather than repeating them.
- **Overview**: `docs/003-resolution-states.md`, terse, added once the verdict is in.

## Assumptions

- **Story 002 is on `main`**: this story's branch starts from a `main` that holds story 002's harness (`tests/Invoke-McpTest.ps1`, `tests/Save-McpTestResult.ps1`) and story 001's test scripts.
- **Built-in names are English**: the lab's SCOM console is English, so the 7 built-in names match the handoff exactly.
- **Profiles**: the lab profile for account B and the wrong-password profile from story 002 are reused unchanged.
- **Account B may read resolution states**: the lab account from story 001 can call `GetMonitoringAlertResolutionStates()`. If it cannot, that is the first blocking condition.
- **One session is one server process**: as in story 002, so each test run starts with an empty resolution-state cache.
- **Account lockout**: the wrong-password run makes two more failed logons for account B. The lab's lockout threshold allows this.
- ~~**Custom names are always sanitised**~~ *(Superseded 2026-11-18 by the constitution's Redaction section: lab names, including custom state names, are kept; only passwords and secret keys are redacted.)*
- **Timebox**: half a day.

## Decisions

- 2026-11-18: Result types live in Core, so the Host never sees an SDK type. This settles the Adapter design's "result types" open item for resolution states only.
- 2026-11-18: Resolution states are cached in the alert area's cache, not on the connection. This settles the design's "duplicate resolution-state cache" open item.
- 2026-11-18: `BaseManagementGroupOperation` is built with one subclass, and `IOperations.ClearCache()` is built with no caller. Both go in the plan's complexity tracking (Principle V). Reason: the Adapter design names the base as the shared base for every operation area, and known upcoming development adds further areas on it. Simpler alternative rejected: putting `Connection` and the cache directly on `AlertOperations` and extracting the base when the second area arrives.
