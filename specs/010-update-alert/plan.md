# Implementation Plan — 010 Update one alert

**Spec** [spec.md](spec.md) · **Date** 2026-11-19 · **Branch** `claude/tool-specs-questions-4e438a` · **Constitution** 1.5.0

## Approach

A new tool, `scom_update_alert`, on the existing `AlertTools` class, calls one new method on the alerts area: `UseManagementGroup(c => c.Alerts.UpdateAlert(request))`.
- **Builds on**: story 003's catalogue, story 005's `IdEquals` criterion and partial-reader helpers, story 004's `ResolutionStateRef`, story 007's health words, and `AsScomUtc`.
- **New SDK calls**: the prototype's validated C21 and C30. A full-alert load, one `MonitoringAlert.Update(comment)`, and the history read before and after it ([research](research.md)).

The change, layer by layer:

- **Host** (`src/CookdownCommunity.Scom.Mcp.Host/Tools/AlertTools.cs`): the tool and `UpdateAlertResult { Alert?, Changed?, HistoryEntry?, ConfirmationNeeded?, Error? }`.
  - It validates every input before reaching SCOM ([R8](research.md#r8-input-validation)).
  - It builds an `AlertUpdateRequest` and turns the outcome into the result and the fixed error texts.
  - It handles connection failures and a missing SDK as `scom_get_alert` does.
  - The existing `WithToolsFromAssembly()` registers it.
- **Adapter, alerts area** (`src/CookdownCommunity.Scom.Mcp.Adapter/Operations/Alerts/`): `IAlertOperations.UpdateAlert(AlertUpdateRequest)` and its implementation in `AlertOperations` run the spec's FR-004 steps inside the callback:
  - the catalogue check, with one fresh read on a miss ([R3](research.md#r3-the-resolution-state-check-the-fresh-read-and-the-cache-dirty-flag));
  - the full-alert load and the comparison ([R2](research.md#r2-loading-the-alert-and-the-comparison));
  - the monitor-close confirmation ([R6](research.md#r6-the-monitor-close-confirmation-and-the-monitors-state));
  - the history snapshot, the write with its one retry, and the read-back ([R5](research.md#r5-the-write-the-history-snapshot-and-the-read-back), [R7](research.md#r7-errors-and-the-one-retry)).

  SDK exceptions become outcomes inside the area. There is one `Update` call site.
- **Adapter, base class** (`Operations/BaseManagementGroupOperation.cs`, `Operations/IOperations.cs`): the cache-dirty flag. `IsCacheDirty` and `MarkCacheDirty()` are new, and `ClearCache()` also clears the flag (R3).
- **Earlier stories' lookups**: when a code is missing from the cached catalogue, these call `MarkCacheDirty()` on the alerts area (R3). Nothing else in them changes.
  - story 004's recent-alerts mapping and story 005's `GetAlert`, in `AlertOperations`;
  - story 009's `Timeline/TimelineAlerts.cs`, through `Connection.Alerts`.
- **Core** (`src/CookdownCommunity.Scom.Mcp.Core/Alerts/`): the types in the [tool contract](contracts/scom_update_alert.md#types), including `AlertUpdateLimits`. Story 004's `ResolutionStateRef` is reused.
- **Fixture**:
  - `specs/010-update-alert/tests/Set-UpdateAlertFixture.ps1`, which makes lab writes ([R11](research.md#r11-fixture)).
  - The [Alert update](../../tests/fixtures/README.md#alert-update) section of `tests/fixtures/README.md`, added in this change.
  - The story's object in `tests/fixtures/lab/README.md`, added when the build inserts it.

**Limits**: Core's `AlertUpdateLimits` holds the one definition of each. They are SCOM's limits, not product policy.

| Input | Allowed | Evidence |
|---|---|---|
| `comment` | 1 to 2,000 characters | Verified live (prototype) |
| `owner` | 1 to 255 characters | The SDK setter; lab check L1 |
| `ticketId` | 1 to 150 characters | The SDK setter; lab check L1 |
| `customField1` to `customField10` | 1 to 255 characters each | The SDK setter; lab check L1 |

- Validation, error messages and the parameter descriptions use these limits. The descriptions repeat them as literal text ([Complexity Tracking](#complexity-tracking)).
- There is no owner-chosen default or maximum. An omitted input is unchanged, and `confirmMonitorClose` defaults to `false`.

**SDK evidence**: offline reflection over the installed SCOM 2022 console SDK on 2026-11-19 confirmed every member above ([research](research.md)). Live behaviour comes from the prototype's C21 and C30, and from lab checks L1 to L4 before the write path is coded. L5 comes from the happy path.

**Order of work**
1. Read-only lab checks L2 and L3 (quickstart step 0).
2. Write `Set-UpdateAlertFixture.ps1`. Insert the story's object and raise a rule alert (quickstart step 1, L4). Then run lab check L1 on that alert (step 2).
3. The Core types, the cache-dirty flag, `UpdateAlert`, the three flag sets in earlier stories' lookups, and the tool. Build.
4. The two test scripts, then the runs (quickstart step 4), each happy run on a fresh rule alert.
5. The two development checks on the monitor alert, then `-Phase End` (step 5).
6. The re-runs of every earlier story's scripts, with their fixtures brought up first ([R12](research.md#r12-re-running-earlier-stories-sc-005), step 6). Story 001's connection test there records the effective identity.
7. `proof.md`, `docs/010-update-alert.md` and the secret search.

## Live proof

- **Fixture**: [Alert update](../../tests/fixtures/README.md#alert-update), on the story's own kept object, `Cookdown.Lab.010.UpdateAlert`.
- **Happy path**: `test-update-alert-happy.ps1`, one call that closes a fresh fixture rule alert with a comment, an owner, a ticket ID and a custom field. The assertions are in [contracts/test-scripts.md](contracts/test-scripts.md#happy-path).
- **Named failure**: `test-update-alert-unknown-state.ps1`, one call with a resolution state code that is absent from the catalogue, expecting the exact error ([contract](contracts/test-scripts.md#unknown-state)).
- **Development checks** (spec SC-003): the unconfirmed and the confirmed close of the fixture monitor alert. Each runs once by hand through `tests/Invoke-McpTest.ps1` (quickstart step 5), and the proof records the outcomes.
- **Re-runs** (spec SC-005): every earlier story's scripts, because this story changes the shared base class and stories 004, 005 and 009's lookups.
- **Timebox and blockers**: one working day for the story's own work. The re-runs, and bringing up earlier stories' fixtures, may take longer (owner). The blocking conditions are the spec's:
  - the fixture alerts can't be produced;
  - SCOM accepts the unhealthy monitor's close;
  - account B may not update alerts;
  - the ticket isn't stored as sent;
  - Claude Code refuses the write tool unattended;
  - a re-run fails, or its fixture can't be brought up;
  - the call takes longer than the client allows.

## Constitution Check

Checked against 1.5.0, before and after design. **Result: pass, with one deviation (Principle III) and four exceptions recorded. The Principle IV departure is closed.**

| Rule | Result |
|---|---|
| I. Lean proof first | Pass, with an exception (Complexity Tracking). One outcome, three verdicts, a one-day timebox for the story's own work, and named blocking conditions. The re-runs of stories 001 to 009 sit outside the timebox, with a failing re-run or fixture as their checkpoint. |
| II. Domain example | Pass. The spec holds the console's Alert Properties dialog and `Set-SCOMAlert`, the prototype's C21, C30, C02 and D07, the fixture criterion, the expected result and the likely mistakes. |
| III. Narrow spec | Deviation, at the owner's request. The spec records three clarification sessions: the proposal's answers, the three questions the draft raised, and the clarify round with its two follow-ups. That is more than one round, as stories 008 and 009 also recorded. One outcome, and FR-008 bounds what a call touches. |
| IV. One story at a time | Pass. The spec was written while story 009 had no verdict. Story 009 has since been proved, so the departure is closed. Stories 011 to 013 have outlines only. |
| V. Build only what the story uses | Pass, with the exceptions below. Every new type and member has a caller in this story except the cache-dirty flag's getter, which the owner asked for. Each limit has one named definition. |
| VI. Two checks | Pass. A happy path and a real tool failure, through Claude Code and the unchanged harness, decided from structured results. The two development checks cover the behaviour the story introduces at the monitor close. SC-005 re-runs every earlier story's scripts. What remains unverified is listed in SC-004. |
| VII. One record | Pass. `proof.md` and `docs/010-update-alert.md` follow the verdict. `research.md`, both contracts and `quickstart.md` name their readers. `data-model.md` is not generated, because the tool contract's Types section is the one definition of the shapes, as in stories 005 and 007 to 009. |
| Dependency injection | Pass. `AlertTools` already receives `IAuthorisedScomConnection` by injection. |
| Connection hides the SDK group | Pass. `UpdateAlert` sits on our own `IAlertOperations`. |
| SDK stays in the Adapter | Pass. SDK exceptions become outcomes inside the alerts area, and only Core types leave it. |
| Scoped access | Pass. The catalogue check, load, write and read-back all happen inside one callback, and nothing keeps an SDK object. |
| Lean with the SDK | Pass. The write needs the full `MonitoringAlert`, because only it has the setters and `Update`. The read-back uses the partial reader, and the monitor's state is one `GetMonitoringStates` call for one monitor. |
| Caching | Pass. The catalogue is configuration and stays cached. The fresh read on a miss is not stored. No alert or state is cached. `ClearCache()` clears the new flag. |
| One identity, no fallback | Pass. SCOM records writes under account B, and the happy path checks that against `SCOM_USERNAME`. |
| Text from SCOM is data | Pass. Comments and names read back are result values only. The description and the confirmation message are fixed text, and the client's comment is written as given. |

## Complexity Tracking

| Exception | Reason | Simpler alternative rejected |
|---|---|---|
| The cache-dirty flag is set in this story but read by nothing (Principle V: an interface needs a caller in the current story). | The owner asked for it on 2026-11-19, to record known staleness now and decide on refreshing in a later cache story. | No flag. The later story would add the flag and find every place to set it. |
| The flag is also set in stories 004, 005 and 009's lookups, changing their code (Principle V: no shared change without a need in this story). | The owner asked for it to be set "anywhere else we find the cache might be off". SC-005 re-runs every earlier story's scripts to show nothing else changed. | Setting it only in this story's check. |
| The text limits appear as literal text in the parameter descriptions as well as in `AlertUpdateLimits` (Principle V asks for one named definition used wherever a limit is described). | A `[Description]` must be constant text, and C# can't turn an `int` constant into constant text. Each constant's doc comment names the descriptions, and quickstart step 3 checks they agree. Stories 006 to 009 record the same exception. | Registering the tool at runtime with a description built from the constants, a second registration path for one string. |
| The re-runs of stories 001 to 009 and their fixtures are outside the one-day timebox (Principle I: one agreed working session per story). | The owner agreed on 2026-11-19 that they may take longer: story 009's fixture must run within 12 hours before its scripts. A failing re-run, or a fixture that can't be brought up, stops the work for a scope decision, which is the checkpoint. | Fitting the re-runs into the day, which would mean skipping story 009's fixture or splitting SC-005 into a later story. |
| Three clarification sessions (Principle III allows one round). | The owner's request: the proposal's answers, the draft's three questions, and a clarify round once story 009 was proved. | One round, which would have left out what story 009 taught. |

Story 003's two Principle V exceptions stand as recorded in [story 003's plan](../003-resolution-states/plan.md#complexity-tracking): `BaseManagementGroupOperation`, and `IOperations.ClearCache()`, which story 009's timeline now calls. This story adds a member to each.
