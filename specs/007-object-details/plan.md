# Implementation Plan — 007 Explain one object

**Spec** [spec.md](spec.md) · **Date** 2026-11-18 · **Branch** `claude/get-alert-tool-d0c4c4` · **Constitution** 1.4.0

## Approach

A new tool, `scom_get_object`, on a new `ObjectTools` class, calling one method on a new objects area: `UseManagementGroup(c => c.Objects.GetObject(id, historyLimit))`. It builds on story 006, which added the maintenance area and `MaintenanceWindowInfo` and is proved and merged.

- **Host** (`src/CookdownCommunity.Scom.Mcp.Host/Tools/ObjectTools.cs`): the tool and `ObjectDetailResult { Object?, Error? }`. Parses `objectId` with `Guid.TryParse` and checks `historyLimit` against the Core limits before reaching SCOM. Not found and failures follow `scom_get_alert` ([R8](research.md#r8-input-and-errors)). Registered by the existing `WithToolsFromAssembly()`.
- **Connection** (`src/CookdownCommunity.Scom.Mcp.Adapter/Connection/ManagementGroupConnection.cs`): adds `Objects : IObjectOperations`, created on first use through a private `Lazy`, beside `Alerts` and story 006's `Maintenance`.
- **Adapter** (`src/CookdownCommunity.Scom.Mcp.Adapter/Operations/Objects/`): `IObjectOperations.GetObject(Guid, int)` and `ObjectOperations : BaseManagementGroupOperation`. In order:
  1. `EntityObjects.GetObject<PartialMonitoringObject>(id, new ObjectQueryOptions())`. `ObjectNotFoundException` returns null. Identity, `HealthState`, `StateLastModified`, `IsAvailable` and `InMaintenanceMode` come from this one load ([R1](research.md#r1-the-object-load)). A failure here is the call's `error`.
  2. Then four guarded parts. An unexpected exception in one is caught, its part is left out, and `{ part, reason }` is added to `unavailable` (FR-005, [R6](research.md#r6-partial-failure)):
     - `classes`: `GetMostDerivedClasses()` on the loaded object ([R2](research.md#r2-classes)).
     - `host`: `EntityTypes.GetRelationshipClass(SystemRelationship.Hosting)`, then `EntityObjects.GetRelationshipObjectsWhereTarget<EnterpriseManagementObject>(id, hosting, DerivedClassTraversalDepth.Recursive, TraversalDepth.OneLevel, new ObjectQueryOptions())`. Non-deleted edges: none means no host, one gives the source object, more than one is a failure ([R3](research.md#r3-host)).
     - `maintenanceWindow`: only when `InMaintenanceMode`, `GetMaintenanceWindow()`, mapped to story 006's `MaintenanceWindowInfo` by the shared mapping. `ObjectNotFoundException` there is the expected "flag set, no window" ([R4](research.md#r4-maintenance-window)).
     - `aggregates` and `history`: one `GetStateHierarchy()`. The root's children are the aggregates. Unless the root state has no state row, `GetStateChangeEvents()` on the root state gives the history, sorted and capped here. If the tree read fails, both parts are unavailable with the same reason ([R5](research.md#r5-aggregates-and-history)).
  3. Health words go through a private helper ([R9](research.md#r9-health-words)). Times and empty strings go through the shared helpers ([R7](research.md#r7-shared-helpers)).
- **Shared** (`src/CookdownCommunity.Scom.Mcp.Adapter/Operations/ScomValues.cs`, new): one home for the rules the three areas repeat ([R7](research.md#r7-shared-helpers)). Story 006 deferred this extraction to the next story that needed it, and the owner chose to do it here.
  - `AsScomUtc` and `NullIfEmpty`: identical private copies exist today in both `AlertOperations` and `MaintenanceOperations`; one shared copy replaces both.
  - `ToWindowInfo(MaintenanceWindow)`, moved from story 006's per-row window mapping in `MaintenanceOperations`.
  - `AlertOperations` and `MaintenanceOperations` call these, and their private copies are deleted. Their behaviour does not change. `ReadClass` and the class lookups do not move.
- **Core** (`src/CookdownCommunity.Scom.Mcp.Core/Objects/`): the types in the [tool contract](contracts/scom_get_object.md#types). The window is story 006's `Core/Maintenance/MaintenanceWindowInfo`, reused. Every nullable member is a constructor parameter with a `null` default (story 005's output-schema lesson).

**Default and maximum**: `ObjectHistory.DefaultLimit = 10` and `ObjectHistory.MaximumLimit = 50` in Core (owner's values, product policy). The Host's validation and error message and the Adapter's argument check use them. The tool and parameter descriptions must state the numbers as literal text, because attribute text must be a compile-time constant. That is recorded under [Complexity Tracking](#complexity-tracking).

**SDK evidence**: every member above was confirmed by offline reflection over the installed SCOM 2022 console SDK on 2026-11-18 ([research](research.md)). None is `[Obsolete]`, and `GetStateHierarchy`, `GetMaintenanceWindow` and the object properties are declared on `PartialMonitoringObject` itself. Four behaviours can only be seen live, so the owner checks them in step 0 of [quickstart.md](quickstart.md) before any code (lab checks L1 to L4).

**Order of work**

1. Owner: record the fixture and run lab checks L1 to L4 (quickstart step 0). Record the outcomes in research.
2. Create `ScomValues` and switch both existing areas to it, then the Core types, `ObjectOperations`, the connection property and the tool. Build.
3. The two test scripts, then the runs (quickstart steps 2 and 3).
4. Re-run story 005's two scripts, then stories 003 and 004's, then story 006's two scripts, because `AlertOperations.cs` and `MaintenanceOperations.cs` change (quickstart step 4). Story 006's re-run sets up and ends its maintenance fixture, last, so its windows are never open while other scripts run.
5. `proof.md`, `docs/007-object-details.md`, the secret search.

## Live proof

- **Fixture**: [Object details](../../tests/fixtures/README.md#object-details), values in `tests/fixtures/local/expected-object-details.json`.
- **Happy path**: `test-object-details-happy.ps1`, one call with the fixture object and no `historyLimit`, with the assertions in [contracts/test-scripts.md](contracts/test-scripts.md#happy-path).
- **Named failure**: `test-object-details-not-found.ps1`, one call with story 005's monitor alert ID, expecting an `error` naming it ([contract](contracts/test-scripts.md#not-found)).
- **Reused evidence**: story 003's verified result covers the connection and missing-SDK failure path. Stories 003 to 006's scripts are re-run because the shared helpers move out of the alert and maintenance areas.
- **Timebox and blockers**: half a day. Blocking: the fixture object is no longer unhealthy or has no retained top-level change; account B cannot read objects, relationships, state or maintenance; the stored tree's root children are not the four aggregates; or the call takes longer than the client allows.

## Constitution Check

Checked against 1.4.0, before and after design. **Result: pass, with one deviation and one exception recorded.**

| Rule | Result |
|---|---|
| I. Lean proof first | Pass. One outcome, three verdicts, half-day timebox, blocking conditions named. |
| II. Domain example | Pass. The console view and the prototype's validated reads (C08, C09, C10, C12, C13, C23, C37), the fixture criterion and the expected result are in the spec. Story 006's window finding (R3: one window when several overlap) is carried over. The likely mistakes are recorded for tuning. |
| III. Narrow spec | Pass, with one owner-requested exception recorded. Principle III allows one clarify round; the owner asked for a second round of three questions, as with story 006's extra rounds. Both rounds are in the spec's Clarifications, and the checklist records the second as the owner's request. One outcome. FR-004 bounds what is read. |
| IV. One story at a time | Pass. Story 006 has its verdict (`proved`). 007 was first planned beside 006 while 006 was unbuilt; that ended when 006 merged, so no deviation remains. 007's proof re-runs 006's checks because 007 changes 006's code. |
| V. Build only what the story uses | Pass. Every new type and member has a caller in this story. `IObjectOperations` has one caller, the tool, as the other areas do. `ScomValues` holds only rules that two or more areas use: the UTC rule, the empty-string rule and the window mapping. The class lookups stay where they are, because objects read classes through `GetMostDerivedClasses()`, not `GetClass`. The window type is reused, not copied. No cache and no options. The history default and maximum each have one named definition, with the description exception below. |
| VI. Two checks | Pass. Happy path and a real tool failure, through Claude Code and the unchanged harness, deciding from structured results. Introduced behaviour the checks do not exercise is listed as unverified in SC-003. Stories 005 and 006 are re-run for the changed shared code. Scratch probing stays local; only L1 to L4 outcomes are kept. |
| VII. One record | Pass. `proof.md` and `docs/007-object-details.md` follow the verdict. `research.md`, both contracts and `quickstart.md` name their readers. `data-model.md` is not generated: the tool contract's Types table is the one definition of the shapes, as in story 005. The fixture section in `tests/fixtures/README.md` is added in this change. |
| Dependency injection | Pass. `ObjectTools` receives `IAuthorisedScomConnection` by injection, as `AlertTools` does. |
| Connection hides the SDK group | Pass. `Objects : IObjectOperations` is our own area; the SDK group stays private. |
| SDK stays in the Adapter | Pass. The object, classes, relationships, window, tree and events are read and dropped inside `GetObject`; `ScomValues` is `internal` to the Adapter; only Core types leave. |
| Scoped access | Pass. Every read and the mapping happen inside the callback. |
| Lean with the SDK | Pass. `PartialMonitoringObject` with fresh default options, not `MonitoringObject`; relationship rows as `EnterpriseManagementObject`, not monitoring objects; one tree call, no per-monitor state reads. |
| Caching | Pass. Nothing is cached. The object's state is never cached, and the one configuration lookup per call (the hosting relationship class) does not justify a cache ([R3](research.md#r3-host)). |
| One identity, no fallback | Pass. No connection change beyond the new area property. |
| Text from SCOM is data | Pass. Names, paths, comments, monitor names and failure reasons are result values only; the tool description is fixed text. |

## Complexity Tracking

| Exception | Reason | Simpler alternative rejected |
|---|---|---|
| The history default (10) and maximum (50) appear as literal text in the tool and `historyLimit` descriptions as well as in `ObjectHistory.DefaultLimit` and `MaximumLimit` (Principle V asks for one named definition used wherever a value is described). | `[Description]` text must be a compile-time constant, and C# cannot turn an `int` constant into constant text. The constants' doc comments name the two descriptions, and quickstart step 1 checks they agree. Story 006 records the same exception for its `limit`. | Registering the tool at runtime with a description built from the constants. That adds a second registration path beside `WithToolsFromAssembly()` for one string. |

Story 003's two Principle V exceptions (`BaseManagementGroupOperation`, `IOperations.ClearCache()` with no caller) remain as recorded in [story 003's plan](../003-resolution-states/plan.md#complexity-tracking). Story 006 already retired the "one subclass" half of the first ([006 plan](../006-maintenance-overview/plan.md#complexity-tracking)); `ObjectOperations` is the base class's third subclass.
