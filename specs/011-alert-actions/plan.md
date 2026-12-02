# Implementation Plan — 011 List the actions for an alert

**Spec** [spec.md](spec.md) · **Date** 2026-11-19 · **Branch** `claude/011-alert-actions-spec` · **Constitution** 1.5.0

## Approach

A new read-only tool, `scom_get_alert_actions`, on the existing `AlertTools` class, calls one new method on the alerts area: `UseManagementGroup(c => c.Alerts.GetAlertActions(id, limit))`.
- **Builds on**:
  - story 005's `GetAlert` and its types;
  - story 007's object read and health words;
  - story 004's `ResolutionStateRef`;
  - story 010's field-name constants and cache-dirty flag;
  - story 009's timed cache entry;
  - story 008's kind mapping;
  - `AsScomUtc`.
- **New SDK calls**:
  - `TaskConfiguration.GetTasks(object, ManagementPackTaskCriteria.Empty)`, with the hidden-category filter;
  - `Monitoring.GetDiagnostics` and `GetRecoveries` with the monitor criteria;
  - `Monitoring.GetUnitMonitorType`.

  All were confirmed offline and by a read-only lab probe on 2026-11-19 ([research](research.md)).

The change, layer by layer:

- **Host** (`src/CookdownCommunity.Scom.Mcp.Host/Tools/AlertTools.cs`): the tool and `AlertActionsResult { Actions?, Error? }`.
  - It checks `alertId`, then `limit`, before reaching SCOM ([R8](research.md#r8-failures-and-unavailable-parts)).
  - Null from the area gives `No alert has ID <id>.`
  - It handles connection failures and a missing SDK as `scom_get_alert` does.
  - The existing `WithToolsFromAssembly()` registers it.
- **Test harness** (`tests/Invoke-McpConversation.ps1`): add `scom_get_alert_actions` to `$allowedTools`. That list holds every read-only tool and is kept by hand, so without the entry conversation runs pass the new tool as `--disallowedTools`, and a case with `expectedTool: scom_get_alert_actions` throws. `docs/002-mcp-test-harness.md` needs no change. Story 002's `tests/Invoke-McpTest.ps1`, which the proof uses, is unchanged.
- **Adapter, alerts area** (`src/CookdownCommunity.Scom.Mcp.Adapter/Operations/Alerts/`):
  - **`IAlertOperations.GetAlertActions(Guid, int)`**: its implementation in `AlertOperations` reads the parts in the [contract's](contracts/scom_get_alert_actions.md#adapter) order and guards each one.
  - **`AlertActionReads.cs`**, new: the three list reads, the hidden-task filter, the order, the cap and the description cut ([R3](research.md#r3-the-object-and-its-tasks), [R6](research.md#r6-diagnostics-and-recoveries), [R7](research.md#r7-caps-order-and-descriptions)).
  - **The monitor cache**, with the new `MonitorFacts.cs` ([R4](research.md#r4-the-monitor-the-monitor-cache-and-the-cache-dirty-flag)):
    - a cached lookup, which story 005's `ReadMonitor` now uses;
    - a fresh read that fills or checks the cache and marks it dirty on a difference, used by this tool and by story 010's `AskMonitorClose`;
    - a cached on-demand flag per unit monitor type.
- **Adapter, shared** (owner, clarify round):
  - **`Operations/Objects/MonitorStateRead.cs`**, new: the one state read, called by story 010's `AskMonitorClose` and by this tool ([R5](research.md#r5-the-state-reset-and-recalculate)).
  - **`Operations/ScomValues.cs`** gains `MonitorKind`, moved from story 008's `WorkflowOperations`, which now calls it.
  - **`Operations/Timed.cs`**, moved from story 009's `TimelineOperations`.
  - **`BaseManagementGroupOperation.ConfigurationCacheSeconds`** (1800) replaces the timeline's private `TaskNameCacheSeconds` (R4).
- **Core** (`src/CookdownCommunity.Scom.Mcp.Core/`): the types in the [tool contract](contracts/scom_get_alert_actions.md#types), including `AlertActionLimits`.
  - `UnavailablePart` gains seven part names.
  - `AlertUpdateRequest` gains `CommentField`, `ClearField` and `ChangeInputs`, the one list behind `update.fields` ([R9](research.md#r9-the-listing-the-description-and-the-console-hints)).
- **Fixture** ([R10](research.md#r10-fixture)):
  - the pack `tests/fixtures/lab/management-packs/Cookdown.Lab.AlertActions.xml`, imported by the unchanged `Install-LabFixturePacks.ps1`;
  - `specs/011-alert-actions/tests/Set-AlertActionsFixture.ps1`, which makes lab writes;
  - the [Alert actions](../../tests/fixtures/README.md#alert-actions) section of `tests/fixtures/README.md`, added in this change;
  - the pack and the story's object in `tests/fixtures/lab/README.md`, added when the build imports and inserts them.
- **The proposal**: `alert-tool-get-alert-actions.md` is deleted in this change. Its remaining evidence is in [research R12](research.md#r12-evidence-carried-from-the-proposal) (owner).

**Limits**: Core's `AlertActionLimits` holds the one definition of each. They are the owner's values and product policy, not verified technical limits.

| Limit | Value | Where it is used |
|---|---|---|
| `DefaultLimit` | 50 rows per list when `limit` is omitted | the Host, the description, the `limit` parameter description |
| `MaximumLimit` | `limit` from 1 to 200 | the Host's check and its error, the description, the `limit` parameter description |
| `MaximumDescriptionLength` | 1,000 characters, with `descriptionCut` | `AlertActionReads`; no input overrides it |

The descriptions repeat 50 and 200 as literal text ([Complexity Tracking](#complexity-tracking)). The 1,000 isn't in any description.

**Order of work**
1. Write the fixture pack, import it, and check L1 (quickstart step 0).
2. Write `Set-AlertActionsFixture.ps1`, and insert the object (step 1, L2). It must be 15 minutes old before its first event, so the code is written meanwhile.
3. The Core types and the shared moves (`Timed`, the expiry constant, `MonitorKind`, `MonitorStateRead`). Then the monitor cache, its use in `ReadMonitor` and `AskMonitorClose`, `AlertActionReads`, `GetAlertActions` and the tool. Build, and run step 2's checks.
4. Raise the fixture alert, then run `-Phase Alert` again, then check that a Recalculate Health changes nothing (step 1, L3 to L5).
5. The two test scripts, then the runs (step 3).
6. The three development checks (step 4).
7. The re-runs of every earlier story, with story 010's development check ([R11](research.md#r11-re-running-earlier-stories-sc-005), step 5). Story 001's connection test there records the effective identity.
8. `proof.md`, `docs/011-alert-actions.md` and the secret search.

## Live proof

- **Fixture**: [Alert actions](../../tests/fixtures/README.md#alert-actions), one open monitor alert on the story's kept object `Cookdown.Lab.011.AlertActions`, from the pack `Cookdown.Lab.AlertActions`.
- **Happy path**: `test-alert-actions-happy.ps1`, one call on the fixture alert that returns every kind. The assertions are in [contracts/test-scripts.md](contracts/test-scripts.md#happy-path).
- **Named failure**: `test-alert-actions-not-found.ps1`, one call with story 007's object ID as `alertId`, expecting the exact not-found error ([contract](contracts/test-scripts.md#not-found)).
- **Development checks** (spec SC-003): DC01's real tasks, the cap with `limit: 1`, and a rule alert. Each runs once by hand through `tests/Invoke-McpTest.ps1` (quickstart step 4), and the proof records the outcomes.
- **Re-runs** (spec SC-005): every earlier story's scripts, and story 010's unconfirmed-close development check. This story changes stories 005, 008, 009 and 010's code and two shared Core types.
- **Timebox and blockers**: one working day for the story's own work. The re-runs, and bringing up earlier stories' fixtures, may take longer (owner). The blocking conditions are the spec's:
  - the fixture pack can't be imported;
  - the object raises no alert within 15 minutes of an event sent once it is 15 minutes old;
  - the fixture monitor's type can't be given an on-demand detection that leaves the alert in place (L1 and L5);
  - `GetTasks` on the fixture object fails for account B;
  - a re-run, or story 010's development check, fails, or its fixture can't be brought up;
  - the call takes longer than the client allows.

## Constitution Check

Checked against 1.5.0, before and after design. **Result: pass, with one deviation (Principle III) and five exceptions (Principles I and V, and Caching) recorded in Complexity Tracking. The Principle IV departure is closed.**

| Rule | Result |
|---|---|
| I. Lean proof first | Pass, with an exception (Complexity Tracking). One outcome, three verdicts, a one-day timebox for the story's own work, and named blocking conditions. The re-runs sit outside the timebox, with a failing re-run or fixture as their checkpoint. |
| II. Domain example | Pass. The spec holds the console's Tasks pane, Health Explorer and Alert Properties, and the prototype's C17, C13 and C06. It also holds the fixture criterion, the expected result and the likely mistakes. A lab probe confirmed the planned reads on 2026-11-19 ([research](research.md)). |
| III. Narrow spec | Deviation, at the owner's request. The spec records two clarification sessions, the proposal's answers and the clarify round with its follow-up 6a, as story 010 recorded its three. One outcome, and FR-006 bounds what a call reads. |
| IV. One story at a time | Pass. The spec was written while story 010 had no verdict. Story 010 has since been proved, so the departure is closed. Stories 012 and 013 have outlines only. |
| V. Build only what the story uses | Pass, with the exceptions below. Every new type and member has a caller in this story. The shared moves are a concrete repeated need, each now with two callers: the state read, the kind mapping, the timed entry and the expiry constant. Each limit has one named definition. |
| VI. Two checks | Pass. A happy path and a real tool failure, through Claude Code and story 002's unchanged `tests/Invoke-McpTest.ps1`, decided from structured results. The three development checks cover the real content, the cap and the rule-alert shape. SC-005 re-runs every earlier story's scripts and story 010's development check. What remains unverified is listed in SC-004. |
| VII. One record | Pass. `proof.md` and `docs/011-alert-actions.md` follow the verdict. `research.md`, both contracts and `quickstart.md` name their readers. `data-model.md` is not generated, because the tool contract's Types section is the one definition of the shapes, as in stories 005 and 007 to 010. |
| Dependency injection | Pass. `AlertTools` already receives `IAuthorisedScomConnection` by injection. |
| Connection hides the SDK group | Pass. `GetAlertActions` sits on our own `IAlertOperations`. |
| SDK stays in the Adapter | Pass. Every read, and its failure, becomes a Core type or an `unavailable` part inside the alerts area. |
| Scoped access | Pass. Every read happens inside one callback. The cache holds plain values, never the connection or an SDK object. |
| Lean with the SDK | Pass. The object is a `PartialMonitoringObject`. The diagnostic and recovery reads are filtered on the server. The state is one `GetMonitoringStates` call for one monitor. `GetTasks` has no partial form, and the filter drops 3 rows. |
| Caching | Pass, with two exceptions (Complexity Tracking). Monitors and monitor types are configuration, cached per connection as plain values for at most 1,800 seconds, the default. A failed read is not cached. No alert or state is cached. `ClearCache()` drops them, and a fresh monitor read that finds an entry out of date marks the area dirty (story 010's convention). The entries are timed entries in the area's dictionary, not `MemoryCache`, and they are not dropped when the connection drops, which nothing detects. |
| One identity, no fallback | Pass. One configured identity. Story 001's re-run records the effective identity. |
| Text from SCOM is data | Pass. Names, descriptions and pack names are result values only. Descriptions are capped. The description and the console hints are fixed text. |

## Complexity Tracking

| Exception | Reason | Simpler alternative rejected |
|---|---|---|
| Story 010's monitor-close question moves behind the monitor cache, changing proved code this story's own call doesn't need (Principle V: no shared change without a need in this story). | The owner chose on 2026-11-19 that every read of an alert's monitor in the alerts area uses the cache (clarify round, question 6a). SC-005 re-runs story 010's development check, the only check that covers the question. | Leaving story 010's question on its own uncached read. |
| The re-runs of stories 001 to 010 and their fixtures are outside the one-day timebox (Principle I: one agreed working session per story). | The owner agreed for story 010 that they may take longer, and this story repeats them for the same reason: story 009's fixture must run within 12 hours before its scripts, and a fresh checkout must make every local fixture file first. A failing re-run, or a fixture that can't be brought up, stops the work for a scope decision, which is the checkpoint. | Fitting the re-runs into the day, which would mean skipping fixtures or splitting SC-005 into a later story. |
| The default and the maximum of `limit` appear as literal text in the description and the `limit` parameter description, as well as in `AlertActionLimits` (Principle V asks for one named definition used wherever a limit is described). | A `[Description]` must be constant text, and C# can't turn an `int` constant into constant text. Each constant's doc comment names the descriptions, and quickstart step 2 checks they agree. Stories 006 to 010 record the same exception. | Registering the tool at runtime with a description built from the constants, a second registration path for one string. |
| Two clarification sessions (Principle III allows one round). | The owner's request: the proposal's answers, then a clarify round once story 010 was proved, taken one question at a time with one follow-up. | One round, which would have left out what story 010 taught. |
| The monitor and monitor-type caches (`Monitor:<id>`, `MonitorType:<id>`) use `Timed<T>` entries in the alerts area's `ConcurrentDictionary`, not `MemoryCache` with `Lazy<T>` values (Caching: single-item lookups use `MemoryCache`). | Story 009's reason, recorded in [its plan](../009-object-timeline/plan.md#complexity-tracking): `ClearCache()` is not virtual and clears only the dictionary, so a `MemoryCache` in the area would survive it. This story moves story 009's `Timed<T>` to be shared, so one mechanism serves both. Expiry is enforced on read, absolute from the read time. A read that fails is not stored, so no failed `Lazy<T>` is ever cached. | Making `ClearCache()` virtual and adding a `MemoryCache` to the alerts area, which changes story 003's base class and adds a second cache mechanism. |

Story 010's exception stands: nothing reads the cache-dirty flag. This story adds one more place that sets it, the fresh monitor read, under the convention the owner asked for. Story 003's two Principle V exceptions stand as recorded in [story 003's plan](../003-resolution-states/plan.md#complexity-tracking): `BaseManagementGroupOperation` and `IOperations.ClearCache()`. This story adds a constant to the first.
