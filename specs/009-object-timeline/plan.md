# Implementation Plan — 009 What happened to this object

**Spec** [spec.md](spec.md) · **Date** 2026-11-19 · **Branch** `claude/spec-007-tools-2c7eb5` · **Constitution** 1.5.0

## Approach

A new tool, `scom_get_timeline`, on a new `TimelineTools` class, calls one method on a new timeline area: `UseManagementGroup(c => c.Timeline.GetTimeline(request))`.
- **Builds on**: story 004's partial alert reader and resolution-state names, story 007's object load, health words and `ObjectRef`, and story 006's maintenance window mapping.
- **New reads**: the prototype's validated reads for object sets (C11), events (C34), state changes (C13), maintenance history (C23) and task runs (C20) ([research](research.md)).

The change, layer by layer:

- **Host** (`src/CookdownCommunity.Scom.Mcp.Host/Tools/TimelineTools.cs`): the tool and `TimelineToolResult { Timeline?, Error? }`. It validates every input before reaching SCOM ([R14](research.md#r14-input-and-errors)), takes `now` once, and builds a `TimelineRequest`. Not found and failures are handled as `scom_get_object` handles them. The existing `WithToolsFromAssembly()` registers it.
- **Connection** (`src/CookdownCommunity.Scom.Mcp.Adapter/Connection/ManagementGroupConnection.cs`): adds `Timeline : ITimelineOperations`, created on first use through a private `Lazy`, beside the other areas, including story 008's `Workflows`.
- **Adapter** (`src/CookdownCommunity.Scom.Mcp.Adapter/Operations/Timeline/`): `ITimelineOperations.GetTimeline(TimelineRequest)` and `TimelineOperations : BaseManagementGroupOperation`, with internal static readers in the same folder: `TimelineObjectSet`, `TimelineAlerts`, `TimelineEvents`, `TimelineStateChanges`, `TimelineMaintenance`, `TimelineTasks` and `TimelineSelection`. `GetTimeline` runs in two phases inside the callback ([R10](research.md#r10-parallel-reads-and-the-time-limit)):
  1. One after another: the anchor and target ([R2](research.md#r2-the-anchor-and-the-target)), the window ([R3](research.md#r3-the-window)), and the group check and object set ([R4](research.md#r4-the-object-set)). A failure here is the call's `error`.
  2. Together: one task per requested source ([R5](research.md#r5-alerts-events-and-task-runs-one-recursive-read-each) to [R9](research.md#r9-task-runs)). They share one 30-second deadline and one cancellation token. Each source's exception becomes `failed`, and each read unfinished at the deadline becomes `timedOut`.

  Then each source keeps the entries nearest the anchor, and they merge newest first ([R12](research.md#r12-choosing-and-ordering-entries)). The cache wraps both phases ([R11](research.md#r11-caching)). `GetMaintenanceWindowHistory()` is read under `#pragma warning disable CS0618`, with a comment naming C23 ([R8](research.md#r8-maintenance)).
- **Earlier stories' code**: story 007's `ObjectOperations.Words` and story 004's `AlertOperations.NameOf` change from `private` to `internal`. Neither body changes ([R1](research.md#r1-shape-of-the-change)). Story 003's `IOperations.ClearCache` doc comment changes to say the timeline area calls it on its own cache when the connection is down. No code in `IOperations.cs` changes.
- **Adapter project** (`src/CookdownCommunity.Scom.Mcp.Adapter/CookdownCommunity.Scom.Mcp.Adapter.csproj`): adds a `Private=false` reference to `$(ScomSdkPath)\Microsoft.EnterpriseManagement.Runtime.dll`, in the same form as Core and OperationsManager. The task read needs it, because `ManagementGroup.TaskRuntime` returns a type from that assembly ([R9](research.md#r9-task-runs), Evidence). `ScomSdkResolver` and the Host's output check already cover it.
- **Core** (`src/CookdownCommunity.Scom.Mcp.Core/Timeline/`): the new types in the [tool contract](contracts/scom_get_timeline.md#types). Story 007's `ObjectRef` and story 004's `ResolutionStateRef` are reused. Every nullable member is a constructor parameter with a `null` default.
- **Fixture**: the read-only script `specs/009-object-timeline/tests/Get-TimelineFixture.ps1` ([R15](research.md#r15-fixture)), and the [Object timeline](../../tests/fixtures/README.md#object-timeline) section of `tests/fixtures/README.md`, added in this change.

**Defaults and maxima**: `TimelineLimits` in Core holds the one definition of each value. All are owner's values and product policy:

| Value | Setting | Per-call override |
|---|---|---|
| Window (`hours`) | default 24 | 1 to 168 |
| Entries per source (`limit`) | default 50 | 1 to 200 |
| Event message length | 1,000 characters | none |
| Events scanned per read | 2,000 | none |
| Object set | 500 objects | none |
| Source time limit | 30 seconds | none |
| Cache | 600 seconds | none |

Validation, error messages and the tool's description use these values. The description repeats them as literal text ([Complexity Tracking](#complexity-tracking)).

**SDK evidence**: every member above was confirmed by offline reflection over the installed SCOM 2022 console SDK on 2026-11-19 ([research](research.md)). The reads are the prototype's validated operations, except the task-results overload with an instance and a traversal depth. That overload, the alert and event criteria, the maintenance stamp on expiry and the times' zone can only be seen live, so the owner checks them before the readers are written (lab checks L1 to L5). L6 comes from the happy path.

**Order of work**

1. Owner: quickstart step 0, the read-only lab checks L2 and L3. Record them in [research R16](research.md#r16-lab-check-outcomes).
2. Write `Get-TimelineFixture.ps1`. The owner makes the fixture and runs the script (quickstart step 1: L1, L4 and L5).
3. The Core types, the two visibility changes, the Runtime reference, the readers, `TimelineOperations`, the connection property and the tool. Build.
4. The two test scripts, then the runs (quickstart steps 3 and 4). If more than 12 hours have passed since the fixture was made, repeat step 1 first. The happy-path script refuses to run otherwise.
5. Story 001's connection test, for the effective identity (quickstart step 5).
6. `proof.md`, `docs/009-object-timeline.md` and the secret search.

## Live proof

- **Fixture**: [Object timeline](../../tests/fixtures/README.md#object-timeline). The owner makes five entries by hand, on `Cookdown.Lab.Fixtures.Computer01` after L1 found no AGENT01 route ([research R15](research.md#r15-fixture)), and `Get-TimelineFixture.ps1` records them from SCOM in `tests/fixtures/local/expected-object-timeline.json`.
- **Happy path**: `test-object-timeline-happy.ps1`, one call with the fixture alert's ID and defaults, with the assertions in [contracts/test-scripts.md](contracts/test-scripts.md#happy-path).
- **Named failure**: `test-object-timeline-not-found.ps1`, one call with story 005's monitor alert ID as `objectId`, expecting an `error` naming it ([contract](contracts/test-scripts.md#not-found)).
- **Reused evidence**: story 003's verified result covers the connection and missing-SDK failure path. No earlier story's code path changes:
  - two private members become `internal`, with their bodies unchanged;
  - `ManagementGroupConnection` gains only a property;
  - `IOperations.cs` changes only a doc comment;
  - the Adapter project gains only the Runtime reference, which no earlier story's code uses and the Host's output check still guards;
  - `tests/fixtures/README.md` gains only a section.

  So the scripts of stories 003 to 008 are not re-run.
- **Timebox and blockers**: one working day. Blocking:
  - no route that puts all five fixture entries on the alert's object or objects it hosts, with the target's 24-hour event read under the 2,000-event scan cap (L1);
  - a fixture entry that cannot be made, or is groomed before the run;
  - a recursive read refused with no working fallback (L3);
  - account B unable to read events, task runs, maintenance history or state changes;
  - event or task times not coming back in UTC (L5);
  - concurrent reads on one connection failing (L6);
  - the call taking longer than the client allows.

## Constitution Check

Checked against 1.5.0, before and after design. **Result: pass, with one deviation (Principle III), one finding the owner agreed (Principle II) and five exceptions recorded in Complexity Tracking, the deviation among them. A Principle IV departure while story 008 was open is now closed.**

| Rule | Result |
|---|---|
| I. Lean proof first | Pass. One outcome, three verdicts, a one-day timebox and named blocking conditions. |
| II. Domain example | Pass, with one finding. The spec holds the prototype's validated reads, the fixture criterion and the expected result, and the likely mistakes are recorded for tuning. **Finding** ([R15](research.md#r15-fixture)): the fixture alert's object is the timeline's target, so every other fixture entry must be on that object or one it hosts. The spec's Fixture bullet says "on the computer or an object it hosts", which holds only when the alert is on the computer itself. The owner agreed on 2026-11-19, and the spec's Fixture bullet and the fixture guide now both say it. |
| III. Narrow spec | Deviation, at the owner's request. Principle III allows one clarify round. The owner asked for a second round before planning (five questions), as with stories 006 to 008. After planning, the owner asked for a third (four questions: the event scan, groups inside a subtree, an empty `include` and the shortest window). All three rounds are in the spec's Clarifications and Decisions, and the deviation is recorded in Complexity Tracking. One outcome, and FR-011 bounds what is read. |
| IV. One story at a time | Pass. The owner asked for 009 to be specified, clarified and planned while story 008 had no verdict, a departure from this principle. Story 008 has since been proved and merged, so the departure is closed, as story 007's was once story 006 was proved. |
| V. Build only what the story uses | Pass, with the exceptions below. Every new type and member has a caller in this story. There is no source interface: the readers are internal static classes with one caller each. Two earlier members are reused by changing their visibility, not copied. The two whole-second helpers repeat `AlertOperations`' one-line methods rather than moving them ([R3](research.md#r3-the-window)). The cache is the owner's requirement (FR-008), and constitution 1.5.0 allows it when the plan records the need ([R11](research.md#r11-caching)). Each limit has one named definition, with the description exception below. |
| VI. Two checks | Pass. A happy path (one call that proves all five sources and the merge) and a real tool failure, through Claude Code and the unchanged harness, deciding from structured results. Introduced behaviour the checks do not exercise is listed as unverified in SC-003. Scratch probing stays local, and only the L1 to L6 outcomes are kept. |
| VII. One record | Pass. `proof.md` and `docs/009-object-timeline.md` follow the verdict. `research.md`, both contracts and `quickstart.md` name their readers. `data-model.md` is not generated: the tool contract's Types table is the one definition of the shapes, as in stories 005, 007 and 008. The fixture section in `tests/fixtures/README.md` is added in this change. |
| Dependency injection | Pass. `TimelineTools` receives `IAuthorisedScomConnection` by injection, as `ObjectTools` does. |
| Connection hides the SDK group | Pass. `Timeline : ITimelineOperations` is our own area, and the SDK group stays private. |
| SDK stays in the Adapter | Pass. Every SDK object is read and dropped inside the area. The object set hands each source plain IDs and stamps, and only Core types leave. |
| Scoped access | Pass, with one exception. Every read, selection and mapping that returns data happens inside the callback. A read still running at its 30-second limit cannot be interrupted, so it finishes on its own thread after the callback returns, and its result is dropped. See Complexity Tracking. |
| Lean with the SDK | Pass. Partial objects and the partial alert reader. One recursive read per source rather than one per object. Last-modified stamps skip objects with nothing in the window. Batch object loads ([R7](research.md#r7-health-changes)). One top-monitor state per object rather than the whole state tree. |
| Caching | Pass under 1.5.0, with two exceptions. State is cached for at most 600 seconds, and this plan records the need: SCOM reads are slow, and the owner's design expects a call again with fewer sources ([R11](research.md#r11-caching)). `ClearCache()` drops it. Connection recovery clears all caches ([story 028](../../docs/028-connection-recovery.md)). Task names are cached for 1,800 seconds. Other configuration lookups go through the SDK's own configuration cache. Cached values are plain IDs, names and Core entries, never SDK objects. The exceptions are the cache's mechanism and the drop check (below). |
| One identity, no fallback | Pass. No connection change beyond the new area property. The fixture script reads as story 008's does: as the Windows user, or with `SCOM_USERNAME` and `SCOM_PASSWORD`. |
| Text from SCOM is data | Pass. Names, messages, comments, task names, account names and failure reasons are result values only. The tool description is fixed text. |

## Complexity Tracking

| Exception | Reason | Simpler alternative rejected |
|---|---|---|
| Three clarify rounds, where Principle III allows one. | The owner asked for both extra rounds. They settled choices that change the answer, and two of them are shipped limits that Principle V leaves to the owner: the 30-second source time limit and the 2,000-event scan. The others were cache reuse with a larger `limit`, newest-first order, merged maintenance windows, `maintenanceOngoing`, groups inside a subtree, an empty `include` and the 1-hour minimum window. | One round, with the other questions left as builder assumptions. Principle V does not let the builder choose a shipped limit. |
| The limits (24, 168, 50, 200, 1,000, 2,000, 500, 30 seconds and 10 minutes) appear as literal text in the tool description as well as in `TimelineLimits` (Principle V asks for one named definition used wherever a value is described). | `[Description]` text must be a compile-time constant, and C# cannot turn an `int` constant into constant text. Each constant's doc comment names the description, and quickstart step 2 checks they agree. Stories 006 to 008 record the same exception. | Registering the tool at runtime with a description built from the constants. That adds a second registration path beside `WithToolsFromAssembly()` for one string. |
| A timed-out read outlives the `UseManagementGroup` callback (Scoped access: results materialised inside the callback, no reference kept). | The owner's 30-second source limit (spec FR-007) needs the call to return while a slow source is still reading. A single SDK call cannot be cancelled. The event reader stops within one batch through the cancellation token. The other reads are single calls, and their result is dropped when they finish. Nothing from them reaches the result or the cache. | Waiting for every source, which is what the owner's limit replaces. Reading on a second connection that the area could close, which breaks "one connection per identity" for one timeout. |
| The cache uses timed entries in the area's `ConcurrentDictionary` rather than `MemoryCache` (Caching: single-item lookups use `MemoryCache`). | Constitution 1.5.0 requires `ClearCache()` to drop cached state. `ClearCache()` is not virtual and clears only the dictionary, so a `MemoryCache` in the area would survive it. Story 003 also used the dictionary, but for another reason: it had no single-item lookup ([story 003 research](../003-resolution-states/research.md)). Here the task-name cache is a single-item lookup, so this row is the exception for it. Expiry is enforced on read (absolute, from the read time), and each call first sweeps out expired timeline entries. | Making `ClearCache()` virtual and adding a `MemoryCache`. That changes story 003's base class and adds a second cache mechanism for no gain. |

Story 003's two Principle V exceptions (`BaseManagementGroupOperation`, and `IOperations.ClearCache()` with no caller) remain as recorded in [story 003's plan](../003-resolution-states/plan.md#complexity-tracking). `TimelineOperations` is another subclass of that base class, and the first whose cache holds state. It calls its own `ClearCache()` when the connection is down. Nothing calls `ClearCache()` through `IOperations` yet, so story 003's exception stands.
