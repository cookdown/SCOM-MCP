---

description: "Task list for listing alert resolution states"
---

# Tasks: List alert resolution states

**Input**: Design documents from `specs/003-resolution-states/`

**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md), [contracts/scom_list_resolution_states.md](contracts/scom_list_resolution_states.md), [contracts/test-scripts.md](contracts/test-scripts.md), [quickstart.md](quickstart.md)

**Tests**: Exactly two, the happy path and the wrong-password path (constitution 1.2.0, Principle VI). They are scripts built on story 002's harness and run against the lab. Re-running story 001's two scripts after the code move is a regression check, not a third test. No other tests.

**Organization**: One user story (US1). The folder and namespace move is foundational: it changes every file the story touches, and it must be shown not to change `scom_test_connection` before the new tool is added.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies on incomplete tasks)
- **[Story]**: Which user story this task belongs to (US1 only)

## Names used throughout

| Item | Value |
|---|---|
| Tool | `scom_list_resolution_states` |
| Core type | `Cookdown.Scom.Mcp.Core.Alerts.ResolutionState` in `src/Cookdown.Scom.Mcp.Core/Alerts/ResolutionState.cs` |
| Operation area | `IAlertOperations` / `AlertOperations` in `src/Cookdown.Scom.Mcp.Adapter/Operations/Alerts/` |
| Base | `IOperations` / `BaseManagementGroupOperation` in `src/Cookdown.Scom.Mcp.Adapter/Operations/` |
| Host tool class | `AlertTools` (with `ResolutionStatesResult`) in `src/Cookdown.Scom.Mcp.Host/Tools/AlertTools.cs` |
| Harness and save helper (unchanged) | `tests/Invoke-McpTest.ps1`, `tests/Save-McpTestResult.ps1` |
| Story 003 test scripts | `specs/003-resolution-states/tests/test-resolution-states-happy.ps1`, `specs/003-resolution-states/tests/test-resolution-states-wrong-password.ps1` |
| Local results | `specs/003-resolution-states/tests/results/<script name without .ps1>.json` |
| Expected custom state (never committed) | `.claude/expected-resolution-state.json` |
| Profiles (never committed, from story 002) | `.claude/scom-test-lab-mcp.json`, `.claude/scom-lab-wrong-password.json` |

## Namespaces after the move

| Folder | Namespace |
|---|---|
| `src/Cookdown.Scom.Mcp.Core/Configuration/` | `Cookdown.Scom.Mcp.Core.Configuration` |
| `src/Cookdown.Scom.Mcp.Core/Alerts/` | `Cookdown.Scom.Mcp.Core.Alerts` |
| `src/Cookdown.Scom.Mcp.Adapter/Connection/` | `Cookdown.Scom.Mcp.Adapter.Connection` |
| `src/Cookdown.Scom.Mcp.Adapter/Operations/` | `Cookdown.Scom.Mcp.Adapter.Operations` |
| `src/Cookdown.Scom.Mcp.Adapter/Operations/Alerts/` | `Cookdown.Scom.Mcp.Adapter.Operations.Alerts` |
| `src/Cookdown.Scom.Mcp.Host/Tools/` | `Cookdown.Scom.Mcp.Host.Tools` |
| `src/Cookdown.Scom.Mcp.Host/Sdk/` | `Cookdown.Scom.Mcp.Host.Sdk` |
| `src/Cookdown.Scom.Mcp.Host/Program.cs` | `Cookdown.Scom.Mcp.Host` (unchanged) |

Use file-scoped namespaces, as the existing files do. Project files do not change: SDK-style projects include files in subfolders.

---

## Phase 1: Setup

**Purpose**: Keep the expected custom state out of git before anyone creates it.

- [X] T001 Add `.claude/expected-resolution-state.json` to `.gitignore` at the repo root, under the existing profile entries, with the comment `# Expected custom resolution state for story 003's tests (lab-specific)`. Change no other entry.

---

## Phase 2: Foundational (folder and namespace move, regression check)

**Purpose**: Move every existing C# file into the folders FR-013 names, with no change in behaviour, and prove that with story 001's scripts before the new tool exists ([research R6](research.md#r6-folder-and-namespace-move)).

**⚠️ CRITICAL**: US1's code goes into these folders and namespaces. Do not start T007 until T006 passes.

- [X] T002 Move Core: `git mv src/Cookdown.Scom.Mcp.Core/ScomConnectionOptions.cs src/Cookdown.Scom.Mcp.Core/Configuration/ScomConnectionOptions.cs` and change its namespace to `Cookdown.Scom.Mcp.Core.Configuration`. No other change.
- [X] T003 Move Adapter: `git mv` each of `IAuthorisedScomConnectionFactory.cs`, `AuthorisedScomConnectionFactory.cs`, `IAuthorisedScomConnection.cs`, `AuthorisedScomConnection.cs` and `ManagementGroupConnection.cs` from `src/Cookdown.Scom.Mcp.Adapter/` into `src/Cookdown.Scom.Mcp.Adapter/Connection/`. Set each namespace to `Cookdown.Scom.Mcp.Adapter.Connection`, and change `using Cookdown.Scom.Mcp.Core;` to `using Cookdown.Scom.Mcp.Core.Configuration;` where it appears. No other change. Depends on T002.
- [X] T004 Move Host: `git mv src/Cookdown.Scom.Mcp.Host/ConnectionTools.cs src/Cookdown.Scom.Mcp.Host/Tools/ConnectionTools.cs` and `git mv src/Cookdown.Scom.Mcp.Host/ScomSdkResolver.cs src/Cookdown.Scom.Mcp.Host/Sdk/ScomSdkResolver.cs`, with namespaces `Cookdown.Scom.Mcp.Host.Tools` and `Cookdown.Scom.Mcp.Host.Sdk`. Then ([research R5](research.md#r5-errors-and-a-missing-sdk)):
  - Move the private `IsMissingScomSdk(Exception ex)` method from `ConnectionTools` to `ScomSdkResolver` as `internal static bool IsMissingSdk(Exception ex)`, with the body unchanged.
  - In `ConnectionTools`, change the `catch (Exception ex) when (IsMissingScomSdk(ex))` filter to `ScomSdkResolver.IsMissingSdk(ex)`. Update its `using` lines (`Cookdown.Scom.Mcp.Adapter.Connection`, `Cookdown.Scom.Mcp.Host.Sdk`). Leave `ConnectionTestResult`, the attributes and the description text exactly as they are.
  - In `Program.cs`, which stays at the project root in `Cookdown.Scom.Mcp.Host`, replace `using Cookdown.Scom.Mcp.Adapter;` and `using Cookdown.Scom.Mcp.Core;` with `Cookdown.Scom.Mcp.Adapter.Connection`, `Cookdown.Scom.Mcp.Core.Configuration` and `Cookdown.Scom.Mcp.Host.Sdk`. No other change.

  Depends on T003.
- [X] T005 Build with `dotnet build -c Release` (`SCOM_SDK_PATH` set). The build treats warnings as errors and must pass with no new warnings. Confirm with `git status` that every move shows as a rename. Depends on T004.
- [X] T006 **Regression check (SC-003)**, on the test machine, run [quickstart.md, step 1](quickstart.md#step-1-build-and-regression-check-after-the-code-move):
  - `pwsh specs/001-mcp-studio-base/tests/test-connection-happy.ps1 -Profile test-lab-mcp`
  - `pwsh specs/001-mcp-studio-base/tests/test-connection-wrong-password.ps1 -Profile lab-wrong-password`

  Pass: both exit 0. Their local results under `specs/001-mcp-studio-base/tests/results/` are refreshed, which is expected. Keep the happy-path run's sanitised identity note for the proof. If either fails, fix the move (not the scripts) before going on. Depends on T005.

**Checkpoint**: the code is in its new folders, `scom_test_connection` is shown unchanged, and no new behaviour exists yet.

---

## Phase 3: User Story 1 - List every resolution state (Priority: P1) 🎯 MVP

**Goal**: An operator calls `scom_list_resolution_states` and gets every resolution state in the management group, built-in and custom, as `{ code, name, isSystem }` in code order.

**Independent Test**: With the server built, the lab profiles present and the owner's custom state created and recorded, run [quickstart.md](quickstart.md) steps 2 and 3.

### Implementation for User Story 1

- [X] T007 [P] [US1] Create `src/Cookdown.Scom.Mcp.Core/Alerts/ResolutionState.cs`, namespace `Cookdown.Scom.Mcp.Core.Alerts` ([research R2](research.md#r2-where-the-result-type-lives-and-how-it-serialises)):
  - `public sealed class ResolutionState` with a constructor `ResolutionState(int code, string name, bool isSystem)` and get-only properties `int Code`, `string Name`, `bool IsSystem`.
  - No JSON attributes: the MCP SDK's defaults give `code`, `name`, `isSystem`. No SDK types, no package references. Add an XML summary saying it is one entry from the management group's catalogue, and that `Name` is text from SCOM.
- [X] T008 [P] [US1] Create the operations base, both in namespace `Cookdown.Scom.Mcp.Adapter.Operations` ([research R3](research.md#r3-the-areas-cache)):
  - `src/Cookdown.Scom.Mcp.Adapter/Operations/IOperations.cs`: `public interface IOperations { void ClearCache(); }`. Document that it clears whatever the area caches, and that nothing calls it yet (see the plan's complexity tracking).
  - `src/Cookdown.Scom.Mcp.Adapter/Operations/BaseManagementGroupOperation.cs`: `internal abstract class BaseManagementGroupOperation : IOperations`.
    - A `protected BaseManagementGroupOperation(ManagementGroupConnection connection)` constructor that stores its argument.
    - `protected ManagementGroupConnection Connection { get; }`.
    - `protected ConcurrentDictionary<string, object> Cache { get; } = new ConcurrentDictionary<string, object>();`.
    - `public void ClearCache() => Cache.Clear();`.
    - Use `using Cookdown.Scom.Mcp.Adapter.Connection;` and refer to the type as `ManagementGroupConnection`, never `Connection.ManagementGroupConnection`. The property `Connection` shares its name with the namespace; inside the class, the property wins.
- [X] T009 [US1] Create the alert area, both in namespace `Cookdown.Scom.Mcp.Adapter.Operations.Alerts` ([research R1](research.md#r1-the-sdk-call-and-what-it-returns), [R3](research.md#r3-the-areas-cache)). Depends on T007, T008.
  - `src/Cookdown.Scom.Mcp.Adapter/Operations/Alerts/IAlertOperations.cs`: `public interface IAlertOperations : IOperations { IReadOnlyList<ResolutionState> GetResolutionStates(); }`, and nothing else. Document that the list is every state in the management group, ordered by code, and is cached for the life of the connection.
  - `src/Cookdown.Scom.Mcp.Adapter/Operations/Alerts/AlertOperations.cs`: `internal sealed class AlertOperations : BaseManagementGroupOperation, IAlertOperations`, with constructor `AlertOperations(ManagementGroupConnection connection) : base(connection)` that does nothing else.
    - `GetResolutionStates()` returns `(IReadOnlyList<ResolutionState>)Cache.GetOrAdd(ResolutionStatesKey, _ => LoadResolutionStates())`, where `ResolutionStatesKey` is a private const `"ResolutionStates"`.
    - `LoadResolutionStates()` calls `Connection.Group.OperationalData.GetMonitoringAlertResolutionStates()`. If the result is `null`, it returns an empty list. Otherwise it orders by `ResolutionState`, maps each item to `new ResolutionState(item.ResolutionState, item.Name, item.IsSystem)`, and returns `new ReadOnlyCollection<ResolutionState>(array)`.
    - It must not use `SystemMonitoringAlertResolutionState` or any other static table, and must not derive `IsSystem` from the code (FR-002, FR-003).
    - Document on the class that what is cached is an immutable Core list, so it is safe to share, and that a failed read is not cached.
- [X] T010 [US1] Edit `src/Cookdown.Scom.Mcp.Adapter/Connection/ManagementGroupConnection.cs` ([research R4](research.md#r4-how-an-area-reaches-the-sdk-group)). Depends on T009.
  - Add `private readonly Lazy<IAlertOperations> _alerts;`, set in the existing constructor as `_alerts = new Lazy<IAlertOperations>(() => new AlertOperations(this));`.
  - Add `public IAlertOperations Alerts => _alerts.Value;`, documented as "The alert operations area for this connection, created on first use."
  - Add `internal ManagementGroup Group => _managementGroup;`, documented as "For operation areas inside the Adapter only. Never make this public."
  - Change nothing else. Update the class summary to say it exposes operation areas and still never exposes the SDK group publicly. Confirm the Adapter project has no `InternalsVisibleTo`.
- [X] T011 [US1] Create `src/Cookdown.Scom.Mcp.Host/Tools/AlertTools.cs`, namespace `Cookdown.Scom.Mcp.Host.Tools`, per [the tool contract](contracts/scom_list_resolution_states.md). Model it on `ConnectionTools`. Depends on T010.
  - `public sealed class ResolutionStatesResult` with `[JsonPropertyName("resolutionStates")]` `IReadOnlyList<ResolutionState>? ResolutionStates` and `[JsonPropertyName("error")]` `string? Error`, each with `[JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]`.
  - `[McpServerToolType] public sealed class AlertTools`, taking `IAuthorisedScomConnection` by constructor injection.
  - `ListResolutionStates()`:
    - Attributes: `[McpServerTool(Name = "scom_list_resolution_states", Title = "List alert resolution states", ReadOnly = true, Idempotent = true, OpenWorld = false, UseStructuredContent = true)]`, and `[Description]` with the contract's exact description text (no state names, FR-006).
    - Body: `try { return new ResolutionStatesResult { ResolutionStates = _connection.UseManagementGroup(c => c.Alerts.GetResolutionStates()) }; }`, then `catch (Exception ex) when (ScomSdkResolver.IsMissingSdk(ex))`, returning `Error = ScomSdkResolver.NotFoundMessage`, then `catch (Exception ex)`, returning `Error = ex.Message`.
  - No SDK `using` in this file.
- [X] T012 [US1] Build with `dotnet build -c Release`, passing with warnings as errors. Then search the Host project for `Microsoft.EnterpriseManagement` and confirm it appears only in `Sdk/ScomSdkResolver.cs` (assembly names, no types). Depends on T011.
- [X] T013 [P] [US1] Create `specs/003-resolution-states/tests/test-resolution-states-happy.ps1` per [contracts/test-scripts.md](contracts/test-scripts.md), structured like `specs/001-mcp-studio-base/tests/test-connection-happy.ps1`:
  - `#Requires -Version 7`; one mandatory `-Profile` parameter; repo root three levels up from `$PSScriptRoot`.
  - **Expected state**: read `<root>/.claude/expected-resolution-state.json`. Check that the file exists, that `code` is an integer from 1 to 254 that is not one of 0, 247, 248, 249, 250, 254 or 255, and that `name` is a non-empty string. On any problem, print `FAIL expected state: <what is missing or wrong>` (never the name) and `exit 1` before calling the harness.
  - **Run**: `& "<root>/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool scom_list_resolution_states -Prompt 'Call the scom_list_resolution_states tool once, then report its result.'`. Capture stdout, keep `$LASTEXITCODE`, and parse with `ConvertFrom-Json -Depth 50`.
  - Print the summary with its lab values, as returned by the harness.
  - If the harness exit code is non-zero: print `FAIL harness: <failure>` and `exit 1`.
  - **Assertions**, one line each, in the contract's order (`PASS <name>` or `FAIL <name>: <actual>`). Lines name the custom state by code only. Handle a missing or `$null` first result without throwing (it is a `FAIL`).
    1. `exactly 1 call`
    2. `no MCP errors`
    3. `no error in the result`
    4. One line per built-in state: `built-in <code> <name> present with isSystem true`. Check the exact name (`-ceq`) and `isSystem -eq $true` for 0 New, 247 Awaiting Evidence, 248 Assigned To Engineering, 249 Acknowledged, 250 Scheduled, 254 Resolved, 255 Closed.
    5. `custom <code> present with the configured name and isSystem false` (`-ceq` on the name; on failure, say whether the row was missing, the name differed, or `isSystem` was not false, but never print either name).
    6. `every non-built-in row has isSystem false`
    7. `codes strictly ascending`
  - If any line is `FAIL`, `exit 1`.
  - **Save**: call `tests/Save-McpTestResult.ps1` with `-Summary` set to the parsed summary, the profile path, `-ResultPath "<root>/specs/003-resolution-states/tests/results/test-resolution-states-happy.json"`, `-Test test-resolution-states-happy`, the assertion lines, and `-Notes @{ customCode = <code>; rowCount = <row count> }`. Exit with its exit code.
  - No server, group, account, password or custom state name anywhere in the script.
- [X] T014 [P] [US1] Create `specs/003-resolution-states/tests/test-resolution-states-wrong-password.ps1`, structured like `specs/001-mcp-studio-base/tests/test-connection-wrong-password.ps1`:
  - Prompt: `'Call the scom_list_resolution_states tool twice, one call after the other (not in parallel), then report both results.'`
  - Print the summary as it is; failed calls carry no names.
  - On a non-zero harness exit, print `FAIL harness: <failure>` and `exit 1`.
  - Assertions in order:
    1. `exactly 2 calls`
    2. `call 1 has an error and no resolutionStates`
    3. `call 2 has an error and no resolutionStates`

     For 2 and 3: `error` non-empty, and the `resolutionStates` property absent or `$null`. A `$null` result means an MCP error, so it fails.
    4. `no MCP errors` (`mcpErrors -eq 0`)
  - On pass, save through `tests/Save-McpTestResult.ps1` to `specs/003-resolution-states/tests/results/test-resolution-states-wrong-password.json` with `-Test test-resolution-states-wrong-password` and `-Notes @{}`.
- [X] T015 [US1] **Owner, by hand** (an agent must not do this). In the lab's SCOM console (Administration, Settings, Alerts, Alert Resolution States):
  - Add one custom resolution state, with a free code from 1 to 254 that is not a built-in code.
  - Write `.claude/expected-resolution-state.json` as `{ "code": <code>, "name": "<name>" }`, and confirm with `git status` that it does not appear.
  - Write down how many states the console lists, for SC-004.

  If the state cannot be created, record `blocked` with that condition in T018 and stop.
- [X] T016 [US1] **Happy path** ([quickstart step 2](quickstart.md#step-2-happy-path)), on the test machine with the T012 build: `pwsh specs/003-resolution-states/tests/test-resolution-states-happy.ps1 -Profile test-lab-mcp`. Pass: exit 0, every line `PASS`, and `results/test-resolution-states-happy.json` written with every custom name as `<custom>`. Compare `notes.rowCount` with the console's count from T015. Depends on T012, T013, T015.
- [X] T017 [US1] **Wrong password** ([quickstart step 3](quickstart.md#step-3-wrong-password)): `pwsh specs/003-resolution-states/tests/test-resolution-states-wrong-password.ps1 -Profile lab-wrong-password`. Pass: exit 0, `toolCalls: 2`, `mcpErrors: 0`, and `results/test-resolution-states-wrong-password.json` written. This makes two failed logons for account B. Depends on T012, T014.

If a run is blocked (the exe cannot run, the lab cannot be reached, or account B is refused the read), record `blocked` with the first blocking condition in T018 and stop. Do not work around it.

**Checkpoint**: both tests have run against the lab; two local results exist if both passed.

---

## Phase 4: Polish & Cross-Cutting Concerns

- [X] T018 Write `specs/003-resolution-states/proof.md`, the story's canonical record (constitution Principle VII), in the shape of `specs/002-mcp-test-harness/proof.md`. Depends on T016, T017.
  - What the operator can now do, linking to the spec and the tool contract.
  - Setup: creating the custom state and the expected-state file, with placeholders only, linking to [contracts/test-scripts.md](contracts/test-scripts.md#expected-custom-state).
  - How to run the regression check and the two tests (link to the quickstart).
  - **Proof record**:
    - The verdict (`proved`, `disproved` or `blocked`, with the first blocking condition if blocked).
    - Commands to regenerate both local results.
    - The row count against the console's count (SC-004).
    - Whether the custom code fell where a code-range `isSystem` rule would have called it built-in; if not, that secondary trap is **unverified**.
    - The exact model and Claude Code version, from the summaries.
    - The effective identity, sanitised, from T006's happy-path run.
    - The regression-check result (T006).
    - Every spec edge case, listed as **unverified**.
    - Wall-clock, active and lab waiting time.
    - The agent's judgement, if an agent ran the build, as a note (not the verdict).
  - Use placeholders for every server, group, account and custom state name.
- [X] T019 Leak search (SC-005): for each real value (the server name, group name, domain and account parts of `SCOM_USERNAME`, both passwords, and the custom state's name), run `git grep -i -F -- "<value>"` on the tree and on the staged changes (`git diff --cached`). Confirm no hits. Do it by hand, or have the agent run it without printing the values. Depends on T018.
- [X] T020 After the verdict, add `docs/003-resolution-states.md`, a terse overview in the style of `docs/001-scom-connection-test.md`. Cover:
  - what the tool does, in one sentence;
  - the verdict;
  - the fewest steps to run it (build, then call `scom_list_resolution_states`, or run the two test scripts);
  - links to the proof, the spec and both contracts.

  Depends on T018.

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: none.
- **Foundational (Phase 2)**: T002 → T003 → T004 → T005 → T006, in order. T006 needs the test machine and the lab.
- **User Story 1 (Phase 3)**:
  - T007 and T008 after T006, in parallel.
  - Then T009, T010, T011 and T012, in order.
  - T013 and T014 need only the contracts and can be written any time after T001.
  - T015 is the owner's and can happen any time.
  - T016 needs T012, T013 and T015. T017 needs T012 and T014.
- **Polish (Phase 4)**: T018 after T016 and T017; T019 and T020 after T018.

### Parallel Opportunities

- T007 and T008 (separate files in separate projects).
- T013 and T014 (separate scripts), alongside any Phase 2 or Phase 3 code task.
- T015 (owner) alongside anything.

---

## Parallel Example: User Story 1

```text
Task: "Create ResolutionState in src/Cookdown.Scom.Mcp.Core/Alerts/ResolutionState.cs"
Task: "Create IOperations and BaseManagementGroupOperation in src/Cookdown.Scom.Mcp.Adapter/Operations/"
Task: "Create specs/003-resolution-states/tests/test-resolution-states-happy.ps1"
Task: "Create specs/003-resolution-states/tests/test-resolution-states-wrong-password.ps1"
```

---

## Implementation Strategy

The story is the MVP; nothing follows it until its verdict (Principle IV). Story 004 is not specified until then.

1. T001–T005: the ignore rule and the move. Can be done on any machine with `SCOM_SDK_PATH`.
2. T006: the regression check on the test machine. **Stop if it fails**, and fix the move.
3. T007–T014: the new code and the two scripts.
4. T015: the owner creates the custom state.
5. T016–T017: the two lab runs. **Stop if blocked** and record the first blocking condition.
6. T018–T020: proof, leak search, then the `docs/` overview.

Timebox: half a day, with a checkpoint at any block.

---

## Notes

- Out of scope, do not add:
  - alerts or `GetManagementGroupAlerts`;
  - creating, renaming or deleting states from code;
  - `InvalidateCaches()`, reconnect, a health check, or any call to `ClearCache()`;
  - a resolution-state cache on the connection, or `MemoryCache`;
  - lookup by code or name;
  - a `ResolutionStateList` wrapper type;
  - changes to `tests/Invoke-McpTest.ps1` or `tests/Save-McpTestResult.ps1`;
  - folders for areas this story does not build.
- Pass or fail is never decided from the model's text.
- Commit the move (T002–T006) separately from the new tool (T007–T012), so a regression is easy to bisect.
