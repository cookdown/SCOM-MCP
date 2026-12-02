# Implementation Plan — 005 Explain one alert

**Spec** [spec.md](spec.md) · **Date** 2026-11-18 · **Branch** `claude/story-5-planning-100494` · **Constitution** 1.4.0

## Approach

A fourth tool, `scom_get_alert`, on the existing `AlertTools`, calling one new method on the existing alert area: `UseManagementGroup(c => c.Alerts.GetAlert(id))`. No new project, folder or connection change.

- **Host** (`src/CookdownCommunity.Scom.Mcp.Host/Tools/AlertTools.cs`): the tool and `AlertDetailResult`. Parses `id` with `Guid.TryParse`; a malformed `id` and not found become `error` results; failures follow `scom_list_recent_alerts` ([R6](research.md#r6-input-and-errors)).
- **Adapter** (`src/CookdownCommunity.Scom.Mcp.Adapter/Operations/Alerts/`): `IAlertOperations.GetAlert(Guid)` and its implementation in `AlertOperations`.
  1. One partial-reader read filtered on `Id`, selecting only the [contract's columns](contracts/scom_get_alert.md#sdk-columns), the same reader and helpers story 004 proved ([R1](research.md#r1-the-read-the-partial-alert-reader-filtered-on-id)). The criteria text comes from one new private method taking a typed `Guid`. No row returns null.
  2. The workflow by kind: `GetMonitor` when `IsMonitorAlert`, else `GetRule`, on the ID field the lab check settles ([R2](research.md#r2-which-field-holds-the-raising-workflows-id)); its `GetManagementPack()`; and `EntityTypes.GetClass` on `ClassId` ([R3](research.md#r3-workflow-management-pack-and-class)). A missing workflow or class leaves those fields out.
  3. The state name from story 003's cached catalogue; severity, priority and times through story 004's existing private helpers.
  4. Context cut to `AlertContext.MaximumLength` ([R5](research.md#r5-the-context-cap)).
- **Core** (`src/CookdownCommunity.Scom.Mcp.Core/Alerts/`): `AlertDetail`, `AlertSource`, `AlertClassRef`, `AlertWorkflow`, `ManagementPackRef`, `AlertContext`, as in the [tool contract](contracts/scom_get_alert.md#types). `ResolutionStateRef` is reused.

**Default and maximum**: the context cap (8,000 characters, owner's value, product policy) has one definition, `AlertContext.MaximumLength` in Core. The Adapter enforces it; the tool description says context is capped and flagged without repeating the number. There is no argument, so nothing to validate.

**SDK evidence**: the members above were confirmed by offline reflection over the installed SCOM 2022 console SDK on 2026-11-18. Two behaviours can only be seen in the lab, so the owner checks them in step 0 of [quickstart.md](quickstart.md) before any code: that the partial read returns the formatted description and whole context (R1), and which ID field holds the monitor's ID on a monitor alert (R2). The handoff's `GetMonitoringAlert(Guid)` is the fallback if R1 fails.

**Order of work**

1. Owner: record the fixture and run the R1 and R2 lab checks (quickstart step 0). Record the outcomes in research.
2. Core types, then `GetAlert`, then the tool. Build.
3. The two test scripts, then the runs (steps 2 and 3).
4. Re-run stories 003 and 004's scripts (step 4).
5. `proof.md`, `docs/005-alert-details.md`, the secret search.

## Live proof

- **Fixture**: [Alert details](../../tests/fixtures/README.md#alert-details), values in `tests/fixtures/local/expected-alert-details.json`.
- **Happy path**: `test-alert-details-happy.ps1`, two calls (the monitor alert and the rule alert, by owner decision) with the assertions in [contracts/test-scripts.md](contracts/test-scripts.md#happy-path).
- **Named failure**: `test-alert-details-not-found.ps1`, one call with a fixed GUID that is no alert, expecting an `error` naming it ([contract](contracts/test-scripts.md#not-found)).
- **Reused evidence**: the connection and missing-SDK failure path for the alert area is story 003's verified result. Stories 003 and 004's scripts are re-run because this story adds code to the same files.
- **Timebox and blockers**: half a day. Blocking: no qualifying open monitor or rule alert in the lab; account B cannot read alerts, monitors, rules, packs or classes; the SDK returns neither a formatted description nor a usable workflow ID through either read.

## Constitution Check

Checked against 1.4.0, before and after design. **Result: pass.**

| Rule | Result |
|---|---|
| I. Lean proof first | Pass. One outcome, three verdicts, half-day timebox, blocking conditions named. |
| II. Domain example | Pass. The expert's reference (C04, C05), target criterion and expected result are in the spec. The plan records a leaner read (R1) with offline evidence and a lab check, keeping the handoff's call as the fallback. The likely mistake is recorded for tuning. |
| III. Narrow spec | Pass. One clarify round; enrichment is bounded by FR-004. |
| IV. One story at a time | Pass. Story 004 has its verdict. |
| V. Build only what the story uses | Pass. Every new type and member has a caller in this story. No cache, no options, no criteria builder beyond one `Id =` term, no reuse of `GetMonitoringObject`. The context cap has one named definition. |
| VI. Two checks | Pass. Happy path and a real tool failure, through Claude Code and the unchanged harness, deciding from structured results. Two happy-path calls are the owner's choice, more than the minimum. Scratch SDK probing stays local; only R1 and R2 outcomes are kept. |
| VII. One record | Pass. `proof.md` and `docs/005-alert-details.md` follow the verdict. `research.md`, both contracts and `quickstart.md` name their readers. `data-model.md` is not generated: the tool contract's Types table is the one definition of the shapes. |
| Dependency injection, connection hides the SDK group | Pass. The method goes on the injected `AlertTools`; `ManagementGroupConnection` does not change. |
| SDK stays in the Adapter | Pass. Monitor, rule, pack and class objects are read and dropped inside `GetAlert`; only Core types leave. |
| Scoped access | Pass. Reads and mapping happen inside the callback; the reader is disposed before return. |
| Lean with the SDK | Pass. The partial reader with 20 columns, not the full alert (R1). |
| Caching | Pass. Nothing new is cached (R4); the alert is never cached. |
| One identity, no fallback | Pass. No connection change. |
| Text from SCOM is data | Pass. Names, description and context are result values only; the tool description is fixed text. |

## Complexity Tracking

No new exceptions. Story 003's two Principle V exceptions (`BaseManagementGroupOperation` with one subclass, `IOperations.ClearCache()` with no caller) remain as recorded in [story 003's plan](../003-resolution-states/plan.md#complexity-tracking).
