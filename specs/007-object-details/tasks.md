# Tasks — 007 Explain one object

**Spec** [spec.md](spec.md) · **Plan** [plan.md](plan.md) · **Research** [research.md](research.md) · **Contracts** [tool](contracts/scom_get_object.md), [test scripts](contracts/test-scripts.md) · **Run guide** [quickstart.md](quickstart.md)

**Where to build**: on a Windows machine with the SCOM 2022 Operations console installed (for the SDK), 64-bit Windows PowerShell 5.1 for the SDK probe, network access to the lab management group, PowerShell 7.5 or later, the .NET SDK, and Claude Code signed in. Before starting, confirm three files exist: `.claude/scom-test-lab-mcp.json` (the lab account B profile), `tests/fixtures/local/expected-alert-details.json` (story 005's fixture) and `tests/fixtures/local/maintenance-fixture-targets.json` (story 006's fixture targets). The last two are for the T004 re-runs. All three are git-ignored, and `.worktreeinclude` copies them into a new worktree. If any is missing, stop and ask the owner.

**Prerequisite**: story 006 is proved and merged to `main`, so `src/Cookdown.Scom.Mcp.Core/Maintenance/MaintenanceWindowInfo.cs` and `src/Cookdown.Scom.Mcp.Adapter/Operations/Maintenance/MaintenanceOperations.cs` are already on this branch. Confirm that `dotnet build -c Release` passes before T002.

**Time record**: write the UTC time when each task starts and ends, and note lab waiting time (fixture reads, Claude Code runs, story 006's fixture setup). T005 copies them into the proof, with the story's wall-clock elapsed time and active time where known (constitution, development workflow).

**Order**: T001 → T002 → T003 → T004 → T005. Each depends on the one before. T003 could run beside T002, but its assertions depend on T002's exact result shape, so keep them in order.

## User Story 1 — Explain one object by its ID

- [X] T001 [US1] Record the lab fixture and run lab checks L1 to L4 before writing any product code. The outputs are `tests/fixtures/local/expected-object-details.json` and the outcomes in `specs/007-object-details/research.md`. Follow [quickstart step 0](quickstart.md#step-0-record-the-fixture-and-run-the-lab-checks-before-any-code):
  1. Set account B's `SCOM_USERNAME` and `SCOM_PASSWORD` from the lab profile in a 64-bit Windows PowerShell 5.1 session. Run the quickstart probe from the repository root with `-ManagementServer` set to the server named in the profile. The probe reads object the current monitor alert’s source object ID.
  2. **Criteria check**: `healthState` is `Warning` or `Critical`, `inMaintenance` is `False`, `hostEdges` is `1`, and `eventCount` is at least 1. If any fails, stop: that is the spec's first blocking condition. Pick another object only by owner decision.
  3. Record each outcome in `research.md`, under a "Lab check outcome (date, account B)" paragraph like story 005's:
     - **L1**, in R5: the root monitor's name and the four aggregate names and states. If the root is not `System.Health.EntityState` or the children are not the four standard aggregates, stop and record `blocked`.
     - **L2**, in R3: the single host edge's source display name.
     - **L3**, in R5: `eventCount` and `newestChange`.
     - **L4**, in R5: `timingMs`.
  4. Create `tests/fixtures/local/` if needed. Write the JSON file in the [Object details format](../../tests/fixtures/README.md#object-details) with values exactly as printed:
     - `objectId`, `displayName` and `path`;
     - `className`: one entry from `classes`, preferring the one whose name contains `DomainController` if there is more than one;
     - `hostDisplayName` and `healthState`;
     - `aggregates`: one `{ name, state }` per aggregate line;
     - `newestChange.timeGenerated`: the time in `newestChange`;
     - `newestChange.newState`: the state after `->`;
     - `alertId`: the current fixture’s `monitorAlert.id`.

  Keep scratch scripts and output local. Commit only `research.md`.

- [X] T002 [US1] Implement `scom_get_object` as in the [tool contract](contracts/scom_get_object.md) and the [plan](plan.md#approach). Then run `dotnet build -c Release`, which must finish with no new warnings:
  1. **Shared helpers** (research R7): create `src/Cookdown.Scom.Mcp.Adapter/Operations/ScomValues.cs` as `internal static class ScomValues` with three `internal static` members:
     - `AsScomUtc(DateTime)` and `NullIfEmpty(string?)`: one shared copy each, replacing the identical private copies in `AlertOperations.cs` and `MaintenanceOperations.cs`. Generalise `AsScomUtc`'s doc comment from alert times to SCOM times read by any area (research R7).
     - `MaintenanceWindowInfo ToWindowInfo(MaintenanceWindow window)`, moved from story 006's per-row window mapping in `src/Cookdown.Scom.Mcp.Adapter/Operations/Maintenance/MaintenanceOperations.cs`, keeping its exact behaviour: null in gives null out; `StartTime`, `ScheduledEndTime` and `LastModified` through `AsScomUtc`; `Reason` as `window.Reason.ToString()`; `Comments` through `NullIfEmpty`; `User` as `window.User ?? string.Empty`. `ReadWindow` keeps its own `ObjectNotFoundException` catch and calls `ToWindowInfo`.

     Then update both existing areas and delete their private copies:
     - In `AlertOperations.cs`, call `ScomValues.AsScomUtc` and `ScomValues.NullIfEmpty`.
     - In `MaintenanceOperations.cs`, call `ScomValues.AsScomUtc`, `ScomValues.NullIfEmpty` (for `Path`, window `Comments` and the class `DisplayName` in `ReadClassName`) and `ScomValues.ToWindowInfo`.

     Neither area's results change. Do not move `ReadClass`, story 006's class lookup or `NameOf`.
  2. **Core**: in `src/Cookdown.Scom.Mcp.Core/Objects/`, add one file per new type in the contract's Types table. `ObjectMaintenance.Window` is story 006's `Cookdown.Scom.Mcp.Core.Maintenance.MaintenanceWindowInfo`, reused and not copied.
     - Types: `ObjectDetail`, `ObjectClassRef`, `ObjectRef`, `ObjectHealth`, `AggregateState`, `ObjectMaintenance`, `ObjectHistory`, `MonitorRef`, `HealthChange`, `UnavailablePart`.
     - Style: immutable sealed classes with constructor-set, get-only properties and XML doc comments, in the style of `src/Cookdown.Scom.Mcp.Core/Alerts/AlertDetail.cs`, with members exactly as the table lists them.
     - **Every member marked `?` is a constructor parameter with a `= null` default.** The MCP SDK's output schema marks a parameter without a default as required; story 005's first run failed on this.
     - Lists are `IReadOnlyList<T>`.
     - `ObjectHistory` holds `public const int DefaultLimit = 10;` and `public const int MaximumLimit = 50;`. Their doc comments say they are the one definition of each value (owner's values, product policy), and that the numbers also appear as literal text in `scom_get_object`'s tool and `historyLimit` descriptions in `ObjectTools.cs`, which must be kept equal.
     - `UnavailablePart` holds `public const string Classes = "classes", Host = "host", MaintenanceWindow = "maintenanceWindow", Aggregates = "aggregates", History = "history";`.
     - Times are UTC with `DateTimeKind.Utc`.
  3. **Adapter interface**: add `src/Cookdown.Scom.Mcp.Adapter/Operations/Objects/IObjectOperations.cs`: `public interface IObjectOperations : IOperations` with `ObjectDetail? GetObject(Guid id, int historyLimit);`. Its doc comment says: "State, never cached. Null when SCOM has no object with this ID. Throws ArgumentOutOfRangeException when historyLimit is outside 1 to ObjectHistory.MaximumLimit."
  4. **Adapter implementation**: add `src/Cookdown.Scom.Mcp.Adapter/Operations/Objects/ObjectOperations.cs` as `internal sealed class ObjectOperations : BaseManagementGroupOperation, IObjectOperations`. `GetObject` does the following:
     - Validate `historyLimit` first.
     - Load with `Connection.Group.EntityObjects.GetObject<PartialMonitoringObject>(id, new ObjectQueryOptions())`, catching only `ObjectNotFoundException` to return null (research R1). Read `DisplayName`, `Name`, `Path`, `FullName` (the last three through `NullIfEmpty`), `HealthState`, `StateLastModified` (through `AsScomUtc` when it has a value), `IsAvailable` and `InMaintenanceMode` from the load.
     - Then run each part in its own `try { ... } catch (Exception ex)`. A catch leaves that part null and adds `new UnavailablePart(<part constant>, ex.Message)` to a list (R6):
       - **classes** (R2): `GetMostDerivedClasses()`, mapped to `ObjectClassRef(Id, Name, NullIfEmpty(DisplayName))`, ordered by `Name` with `StringComparer.Ordinal`.
       - **host** (R3): `var hosting = Connection.Group.EntityTypes.GetRelationshipClass(SystemRelationship.Hosting)`, then `Connection.Group.EntityObjects.GetRelationshipObjectsWhereTarget<EnterpriseManagementObject>(id, hosting, DerivedClassTraversalDepth.Recursive, TraversalDepth.OneLevel, new ObjectQueryOptions())`, keeping rows where `!IsDeleted`. No rows: no host, and this is not a failure. One row: `new ObjectRef(row.SourceObject.Id, row.SourceObject.DisplayName)`. More than one: `throw new InvalidOperationException("SCOM returned " + n + " hosting relationships for this object.")`, which the catch turns into an `unavailable` entry.
       - **maintenanceWindow** (R4): only when `InMaintenanceMode`, call `GetMaintenanceWindow()`. An `ObjectNotFoundException` here is caught before the general catch and means no window. Otherwise the window is `ScomValues.ToWindowInfo(window)`, story 006's `MaintenanceWindowInfo`.
       - **aggregates and history** (R5): one `try` around `GetStateHierarchy()`. A null result or null root `Item` throws `InvalidOperationException("SCOM returned no state tree for this object.")`. When it throws, add both the `Aggregates` and `History` entries with the same reason.
         - Aggregates are the root's `ChildNodes`, each mapped as `AggregateState(Item.MonitorName, NullIfEmpty(Item.MonitorDisplayName), Words(Item.HealthState))` and ordered by name, ordinal.
         - History sits in a nested `try` whose catch adds only `History`. When the root `Item.Id` is null, it is `changes = []` with `truncated = false` and no events call. Otherwise call `Item.GetStateChangeEvents()`, order by `TimeGenerated` descending then `TimeAdded` descending, and take `historyLimit` as `HealthChange(AsScomUtc(TimeGenerated), Words(OldHealthState), Words(NewHealthState))`. `truncated` is `total > historyLimit`.
         - `history.monitor` is `MonitorRef(Item.MonitorName, NullIfEmpty(Item.MonitorDisplayName))`.
     - `Words(HealthState)` is a private static helper (R9): `Uninitialized` → `"Not monitored"`, `Success` → `"Healthy"`, `Warning` → `"Warning"`, `Error` → `"Critical"`, anything else → `((int)value).ToString(CultureInfo.InvariantCulture)`. Use it for `health.state` too.
     - Return `ObjectDetail`, with `unavailable` null when the list is empty.
     - Cache nothing.
  5. **Connection**: in `src/Cookdown.Scom.Mcp.Adapter/Connection/ManagementGroupConnection.cs`, add a private `Lazy<IObjectOperations> _objects`, created in the constructor beside `_alerts` and story 006's `_maintenance` as `new Lazy<IObjectOperations>(() => new ObjectOperations(this))`. Add a public `IObjectOperations Objects => _objects.Value;` documented as "The object operations area for this connection, created on first use."
  6. **Host**: add `src/Cookdown.Scom.Mcp.Host/Tools/ObjectTools.cs`, modelled on `AlertTools.cs`:
     - `ObjectDetailResult` with `object` and `error` members (`JsonPropertyName`, omitted when null).
     - `[McpServerToolType] public sealed class ObjectTools` taking `IAuthorisedScomConnection` by constructor.
     - The tool method, with the contract's listing: `Name = "scom_get_object"`, `Title = "Get one object"`, `ReadOnly = true`, `Idempotent = true`, `OpenWorld = false`, `UseStructuredContent = true`. Its fixed `[Description]` says the contract's points, including "default 10, up to 50" and that an alert's `source.id` is an object ID and the alert's own `id` is not.
     - Parameters: `[Description("Required. The monitored object's GUID, for example an alert's source.id. The alert's own id is not an object ID.")] string objectId` and `[Description("Optional. Most health changes to return, 1 to 50. Default: 10.")] int? historyLimit = null`.
     - Validation (research R8):
       - When `Guid.TryParse` fails, return the R8 malformed-ID error.
       - `var limit = historyLimit ?? ObjectHistory.DefaultLimit;` outside 1 to `ObjectHistory.MaximumLimit` returns `"historyLimit must be from 1 to " + ObjectHistory.MaximumLimit + "."`.
       - Neither failure calls SCOM.
     - Then call `_connection.UseManagementGroup(c => c.Objects.GetObject(guid, limit))`. A null result returns `"No object has ID " + guid.ToString("D") + "."`. Catch the missing-SDK case and other exceptions exactly as `GetAlert` does.
     - The existing `WithToolsFromAssembly()` in `Program.cs` registers the class. Do not change `Program.cs`.

  Commit the helper move, Core, Adapter and Host changes together as one code commit.

- [X] T003 [US1] Write the two test scripts as in the [test-script contract](contracts/test-scripts.md). Model their structure on `specs/005-alert-details/tests/test-alert-details-happy.ps1` and `test-alert-details-not-found.ps1`: the `-Profile` parameter, configuration checks before the harness, the `tests/Invoke-McpTest.ps1` call, one `PASS` or `FAIL` line per assertion, and `tests/Save-McpTestResult.ps1` on success.
  - `specs/007-object-details/tests/test-object-details-happy.ps1` reads `tests/fixtures/local/expected-object-details.json`.
    - It checks every key the README lists is present and of the right form: GUIDs parse, `aggregates` is a non-empty array of `{ name, state }`, and `newestChange.timeGenerated` parses as a UTC time. It exits 1 naming any gap before starting Claude Code.
    - It prompts for one call with `objectId` only.
    - It prints assertions 1 to 15, with one line per recorded aggregate for assertion 10. Assertion 13 compares `timeGenerated` as instants truncated to whole seconds.
    - It puts `notes` as the contract says.
  - `specs/007-object-details/tests/test-object-details-not-found.ps1` reads only `alertId` from the same file, exits 1 if it is missing or not a GUID, prompts for one call with `objectId` set to it, and prints assertions 1 to 5.

  Commit the two scripts in their own commit, separate from the code.

- [X] T004 [US1] Prove both paths against the lab and re-run story 005's and story 006's scripts, following [quickstart steps 1 to 4](quickstart.md#step-1-build):
  1. Confirm the build from T002, and that the two descriptions in `ObjectTools.cs` say 10 and 50, matching `ObjectHistory`.
  2. If more than a day has passed since T001, re-run the step 0 probe and confirm `newestChange` is unchanged. If it changed, refresh the fixture file and note it for the proof.
  3. `pwsh specs/007-object-details/tests/test-object-details-happy.ps1 -Profile test-lab-mcp` exits 0 and writes `specs/007-object-details/tests/results/test-object-details-happy.json`.
  4. `pwsh specs/007-object-details/tests/test-object-details-not-found.ps1 -Profile test-lab-mcp` exits 0 and writes `specs/007-object-details/tests/results/test-object-details-not-found.json`.
  5. Re-run `specs/005-alert-details/tests/test-alert-details-happy.ps1` and `test-alert-details-not-found.ps1` with `-Profile test-lab-mcp`, and note each exit code and any `FAIL` line. Then re-run `specs/003-resolution-states/tests/test-resolution-states-happy.ps1`, `specs/004-recent-alerts/tests/test-recent-alerts-happy.ps1` and `test-recent-alerts-over-limit.ps1` the same way, because the helper move changes `AlertOperations.cs`, which they use. A story 004 failure caused only by its fixture being groomed is recorded, not fixed.
  6. Re-run story 006 as [quickstart step 4](quickstart.md#step-4-story-005s-and-story-006s-scripts) gives it, after steps 3 and 4 above:
     - Set up its maintenance fixture with `Set-MaintenanceFixture.ps1 -AllowLabWrite`. This is a lab write that story 006 already defines; it puts SQL01 and AGENT02 into maintenance.
     - Run `test-maintenance-happy.ps1` and `test-maintenance-over-limit.ps1`, and note each exit code and any `FAIL` line.
     - **Always** end the windows with `Set-MaintenanceFixture.ps1 -AllowLabWrite -End`, even if a script failed.

  How to handle problems:
  - A `FAIL` in a story 007 script is fixed in the code (back to T002) or recorded as `disproved`. Don't weaken an assertion.
  - Exception: a happy-path `FAIL` caused only by the fixture changing (the monitor changed state, or `newestChange` was groomed) is a fixture refresh, as quickstart step 2 says. Re-record the fixture with step 0, check it still meets the criteria, and re-run. Record the refresh in the proof. If no object still qualifies, that is a blocking condition, not `disproved`.
  - An `unavailable` entry in the happy result is recorded with its `reason`. If it shows account B cannot read a part, that is a blocking condition.
  - A story 005 failure caused only by its fixture alert having closed or been groomed is recorded, not fixed.
  - A story 005 or 006 failure caused by the helper move is fixed in `ScomValues` or the area that calls it (back to T002), because the move must not change their results.
  - If a blocking condition from the spec's Stop condition appears, stop and record `blocked`.

  Keep the new result files local.

- [X] T005 [US1] Record the verdict and overview:
  1. Write `specs/007-object-details/proof.md` with the Record items from [quickstart.md](quickstart.md#record), in the style of `specs/005-alert-details/proof.md`:
     - the verdict, with the commands used;
     - the SDK reads used and the L1 to L4 outcomes;
     - how the fixture object was chosen and read, including any T004 refresh;
     - the L4 timings, and `historyCount` and `historyTruncated` from the happy result's `notes`;
     - the exact model and Claude Code version from the result summaries, and the effective identity from the latest `scom_test_connection` result;
     - every SC-003 case marked unverified;
     - the T004 step 5 and step 6 outcomes, including when story 006's windows were ended;
     - the UTC times from every task.

     It links to the spec for the handoff and out-of-scope list rather than repeating them.
  2. Add a terse `docs/007-object-details.md` in the style of `docs/005-alert-details.md`: what the operator can do, the verdict, the fewest steps to run it, the material caveat (the unverified cases, especially the maintenance window and `unavailable`), and links to the proof, spec and contracts.
  3. Search the committed tree for the lab password without printing it, for example in PowerShell: `$s = @((Get-Content .claude/scom-test-lab-mcp.json -Raw | ConvertFrom-Json -AsHashtable)['mcpServers'].Values)[0]; git grep -c -F -e $s['env']['SCOM_PASSWORD']`. If the password is in `args` instead, use that value. Record the date, what was searched and the hit count, which must be 0, in the proof.

  Commit the proof and overview.
