# Implementation Plan — 012 List an object's performance counters

**Spec** [spec.md](spec.md) · **Date** 2026-11-20 · **Branch** `claude/012-list-performance-counters-spec` · **Constitution** 1.5.0

## Approach

A new read-only tool, `scom_list_performance_counters`, on a new `PerformanceTools` class, calls one method on a new operation area: `UseManagementGroup(c => c.Performance.ListPerformanceCounters(objectId, scope, nameFilter, limit))`.
- **Builds on**:
  - story 007's object read and its error texts;
  - story 009's subtree walk, moved to be shared;
  - Core's `ObjectClassRef` and `UnavailablePart`;
  - `AsScomUtc` and `NullIfEmpty`.
- **New SDK calls**:
  - C32's series reader, given one `IN` criteria for the whole object set;
  - C33's sample reader;
  - C39's `GetRules` with `CategoryOld`;
  - C10's one-level parent reads, over hosting and over containment;
  - `System.Computer` by name.

  All were confirmed offline and by read-only lab probes on 2026-11-19 and 2026-11-20 ([research](research.md)).
- **What planning changed in the spec**: the series are read in one `IN` read for the whole set ([R4](research.md#r4-the-series-read)), not in one read per object. Spec FR-004 now says so. The owner chose the 200-object cap because each object cost one read; with one read for the set, that cost is gone. Told this, the owner kept the cap at 200 on 2026-11-20.

The change, layer by layer:

- **Host** (`src/CookdownCommunity.Scom.Mcp.Host/Tools/PerformanceTools.cs`): the tool and `PerformanceCountersResult { Counters?, Error? }`.
  - It checks `objectId`, `scope`, `nameFilter` and `limit`, in that order, before reaching SCOM ([R10](research.md#r10-failures-and-unavailable-parts)).
  - Null from the area gives `No object has ID <id>.`
  - It handles connection failures and a missing SDK as `scom_get_object` does.
  - The existing `WithToolsFromAssembly()` registers it.
- **Test harness** (`tests/Invoke-McpConversation.ps1`): add `scom_list_performance_counters` to `$allowedTools`, as story 011 did for its tool. Story 002's `tests/Invoke-McpTest.ps1`, which the proof uses, is unchanged.
- **Adapter, new area** (`src/CookdownCommunity.Scom.Mcp.Adapter/Operations/Performance/`):
  - **`IPerformanceOperations.ListPerformanceCounters(Guid, string, string?, int)`**: its implementation in `PerformanceOperations` reads the parts in the [contract's](contracts/scom_list_performance_counters.md#adapter) order. It holds the computer walk, the set, the empty explanation and the fixed texts ([R2](research.md#r2-the-object-and-its-computer), [R3](research.md#r3-the-object-set), [R7](research.md#r7-the-empty-explanation)).
  - **`PerformanceReads.cs`**, new: the series read; the filter, the order and the limit; and the freshness read ([R4 to R6](research.md#r4-the-series-read)).
  - **`ManagementGroupConnection`** gains `Performance`.
- **Adapter, shared**: **`Operations/Objects/ObjectSubtree.cs`**, new, holds story 009's subtree walk. Story 009's `TimelineObjectSet` now calls it and keeps its own cap and mapping ([R3](research.md#r3-the-object-set)).
- **Core** (`src/CookdownCommunity.Scom.Mcp.Core/Performance/`): the types in the [tool contract](contracts/scom_list_performance_counters.md#types), including `PerformanceCounterLimits`. `UnavailablePart` gains an optional object ID and five part names.
- **Fixture** ([R12](research.md#r12-fixture-and-its-recorder)):
  - the [Performance counters](../../tests/fixtures/README.md#performance-counters) section of `tests/fixtures/README.md`, added in this change;
  - SQL01's SQL Server role and the SQL Server packs in `tests/fixtures/lab/README.md`, added in this change;
  - the read-only recorder `specs/012-list-performance-counters/tests/Get-PerformanceCountersFixture.ps1`, written in the build.
- **The proposal**: `perf-tool-list-performance-counters.md` is deleted in this change, as the owner decided before the outline pass. Its remaining evidence is in [research R14](research.md#r14-evidence-carried-from-the-proposal). Story 013's proposal now links to this story's spec and research.

**Limits**: Core's `PerformanceCounterLimits` holds the one definition of each. They are the owner's values and product policy. The two 9,999 caps fit one SDK batch, which can be at most 10,000 rows, with one row left over to show a cut. The 256 is C32's validated filter rule.

| Limit | Value | Where it is used |
|---|---|---|
| `DefaultLimit` | 50 rows when `limit` is omitted | the Host, the description, the `limit` parameter description |
| `MaximumLimit` | `limit` from 1 to 200 | the Host's check and its error, the description, the `limit` parameter description |
| `MaximumNameFilterLength` | 256 characters | the Host's check and its error, the `nameFilter` parameter description |
| `MaximumObjects` | 200 objects in a computer's set, with `objectsCut` | `PerformanceOperations`, the description; no input overrides it |
| `FreshnessHours` | 24 hours | `PerformanceReads`, the description; no input overrides it |
| `MaximumSeriesRead` | 9,999 rows in the series read, with `seriesCut` | `PerformanceReads`; no input overrides it |
| `MaximumSamplesRead` | 9,999 samples in one freshness read, with `samplesCut` | `PerformanceReads`; no input overrides it |

The descriptions repeat 24, 50, 200 and 256 as literal text ([Complexity Tracking](#complexity-tracking)).

**Order of work**
1. Write `Get-PerformanceCountersFixture.ps1`, run it, and check L1 and L2 (quickstart step 1).
2. The Core types and `UnavailablePart`. Then the shared walk and `TimelineObjectSet`'s call to it, the Performance area, the tool and the harness entry. Build, and run step 2's checks.
3. The two test scripts, then the runs (step 3).
4. The three development checks (step 4).
5. The re-runs of every earlier story ([R13](research.md#r13-re-running-earlier-stories-sc-005), step 5), after this story's own runs, because story 006's re-run puts SQL01 into maintenance. Story 001's connection test there records the effective identity.
6. `proof.md`, `docs/012-list-performance-counters.md` and the secret search.

## Live proof

- **Fixture**: [Performance counters](../../tests/fixtures/README.md#performance-counters): SQL01\SSRS, SQL01's operating system and computer, and SQL01's `master` database. The fixture is read-only lab content, recorded by the recorder.
- **Happy path**: `test-performance-counters-happy.ps1`, one `scope: computer` call on SQL01\SSRS filtered on `memory`. It must find both fixture series under their owners, with freshness. The assertions are in [contracts/test-scripts.md](contracts/test-scripts.md#happy-path).
- **Named failure**: `test-performance-counters-not-found.ps1`, one call with story 005's monitor alert ID as `objectId`, expecting the exact not-found error ([contract](contracts/test-scripts.md#not-found)).
- **Development checks** (spec SC-003):
  - the empty result on SQL01's computer object;
  - the cap with `limit: 1`;
  - the engine step from `master`.

  Each runs once by hand through `tests/Invoke-McpTest.ps1` (quickstart step 4), and the proof records the outcomes.
- **Re-runs** (spec SC-005): every earlier story's scripts. This story moves story 009's subtree walk and changes `UnavailablePart` and `ManagementGroupConnection`.
- **Timebox and blockers**: one working day for the story's own work. The re-runs, and bringing up earlier stories' fixtures, may take longer, as the owner agreed for stories 010 and 011. The blocking conditions are the spec's:
  - either fixture series has no sample in the last 24 hours (L1);
  - no computer is found for SQL01\SSRS;
  - the fixture objects or series no longer exist;
  - the call takes longer than the client allows.

  A re-run that fails, or whose fixture can't be brought up, is one too.

## Constitution Check

Checked against 1.5.0, before and after design. **Result: pass, with one deviation (Principle III) and two exceptions (Principles I and V) recorded in Complexity Tracking. The Principle IV departure is closed.**

| Rule | Result |
|---|---|
| I. Lean proof first | Pass, with an exception (Complexity Tracking). One outcome, three verdicts, a one-day timebox for the story's own work, and named blocking conditions. The re-runs sit outside the timebox, with a failing re-run or fixture as their checkpoint. |
| II. Domain example | Pass. The spec holds the console's Performance view, the prototype's C08, C10, C11, C14, C32, C33 and C39, the fixture criterion, the expected result and the likely mistakes. Read-only probes on 2026-11-19 and 2026-11-20 confirmed the planned reads, and found a better series read, recorded with its evidence ([R4](research.md#r4-the-series-read)). |
| III. Narrow spec | Deviation, at the owner's request. The spec records two clarification sessions, the owner's answers before the outline pass and the clarify round, as stories 010 and 011 recorded theirs. One outcome, and FR-006 bounds what a call reads. |
| IV. One story at a time | Pass. The spec was written while story 011 had no verdict. Story 011 has since been proved, so the departure is closed. Story 013 has an outline only. |
| V. Build only what the story uses | Pass, with the exception below. Every new type and member has a caller in this story. The shared subtree walk has two callers, stories 009 and 012, a concrete repeated need. `UnavailablePart`'s new object ID is set only by this tool. Story 007's one-level host read is not shared ([R2](research.md#r2-the-object-and-its-computer)). Each limit has one named definition. |
| VI. Two checks | Pass. A happy path and a real tool failure, through Claude Code and story 002's unchanged `tests/Invoke-McpTest.ps1`, decided from structured results. The three development checks cover the empty explanation, the cap and the engine step. SC-005 re-runs every earlier story's scripts. What remains unverified is listed in SC-004. |
| VII. One record | Pass. `proof.md` and `docs/012-list-performance-counters.md` follow the verdict. `research.md`, both contracts and `quickstart.md` name their readers. `data-model.md` is not generated, because the tool contract's Types section is the one definition of the shapes, as in stories 005 and 007 to 011. |
| Dependency injection | Pass. `PerformanceTools` receives `IAuthorisedScomConnection` by injection, as the other tool classes do. |
| Connection hides the SDK group | Pass. `ListPerformanceCounters` sits on our own `IPerformanceOperations`, exposed as `ManagementGroupConnection.Performance`. |
| SDK stays in the Adapter | Pass. Every read, and its failure, becomes a Core type or an `unavailable` part inside the Performance area. |
| Scoped access | Pass. Every read happens inside one callback, and nothing is kept after it. |
| Lean with the SDK | Pass. The object and the set are `PartialMonitoringObject`s. The set's series come in one read, filtered on the server to the set. The subtree is one recursive read. Samples are read only for returned rows, and the rule read is filtered on the server by category. The series and sample readers have no partial form. |
| Caching | Pass. This story caches nothing (owner, clarify round). Class and relationship lookups go through the SDK's own configuration cache, as stories 007 and 009 rely on. No state is cached. |
| One identity, no fallback | Pass. One configured identity. Story 001's re-run records the effective identity. |
| Text from SCOM is data | Pass. Names, labels and rule names are result values only. The description, the empty notes and the computer reasons are fixed text. `nameFilter` never reaches SCOM, and the criteria is built from GUIDs only. |

## Complexity Tracking

| Exception | Reason | Simpler alternative rejected |
|---|---|---|
| The re-runs of stories 001 and 003 to 011, and their fixtures, are outside the one-day timebox (Principle I: one agreed working session per story). | The owner agreed for stories 010 and 011 that they may take longer, and this story repeats them for the same reason. Story 009's fixture needs its 5-minute window to end before its scripts, and a fresh checkout must make every local fixture file first. A failing re-run, or a fixture that can't be brought up, stops the work for a scope decision, which is the checkpoint. | Fitting the re-runs into the day, which would mean skipping fixtures or splitting SC-005 into a later story. |
| The default and the maximum of `limit`, the object cap, the freshness window and the filter length appear as literal text in the description and the parameter descriptions, as well as in `PerformanceCounterLimits` (Principle V asks for one named definition used wherever a limit is described). | A `[Description]` must be constant text, and C# can't turn an `int` constant into constant text. Each constant's doc comment names the descriptions, and quickstart step 2 checks that they agree. Stories 006 to 011 record the same exception. | Registering the tool at runtime with a description built from the constants, a second registration path for one string. |
| Two clarification sessions (Principle III allows one round). | The owner's request: the answers given before the outline pass, then a clarify round once story 011 was proved, taken one question at a time. | One round, which would have left out what story 011 taught. |

Story 010's exception stands: nothing reads the cache-dirty flag. This story adds no place that sets it, since it caches nothing. Story 003's two Principle V exceptions stand as recorded in [story 003's plan](../003-resolution-states/plan.md#complexity-tracking): `BaseManagementGroupOperation` and `IOperations.ClearCache()`. This story's area derives from the first, as every area does.
