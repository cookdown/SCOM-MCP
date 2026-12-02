# Implementation Plan: List recent alerts

**Branch**: `004-recent-alerts` | **Date**: 2026-11-18 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/004-recent-alerts/spec.md`, after one clarify round (2026-11-18). The branch starts from story 003's implementation commit on `origin/003-resolution-states`.

## Summary

A third tool, `scom_list_recent_alerts`, returns the alerts raised since a UTC time, newest raised first, at most `limit` of them, each with its resolution state named from story 003's cached catalogue, and a `truncated` flag. The tool parses and checks its inputs in the Host, then calls `UseManagementGroup(c => c.Alerts.GetManagementGroupAlerts(since, limit))`.

The design turns on one finding ([R1](research.md#r1-both-alert-readers-return-rows-by-last-modified-time-not-time-raised)): SCOM's alert readers return rows newest **last-modified** first, and there is no way to ask for another order. Reading the first `limit + 1` rows, as the handoff suggests, would return the most recently touched alerts, which is the story's trap in a new place. So `AlertOperations` counts the window first. When it holds more than `limit` alerts, it narrows the window with further counts to the latest whole second that still holds at least `limit`, reads only that sub-window through the partial reader, and sorts in memory ([R2](research.md#r2-getting-the-newest-limit-alerts-with-a-bounded-read-narrow-the-window-by-counting)). Two test scripts, built on story 002's harness, prove the tool against a lab fixture whose raised and modified orders differ.

## Technical Context

**Language/Version**: C# (latest). Host and Adapter target .NET Framework 4.8, x64. Core targets `netstandard2.0`. Test scripts use PowerShell 7.

**Primary Dependencies**: unchanged from story 003 (`ModelContextProtocol` 2.2.0, `Microsoft.Extensions.Hosting`, the SCOM SDK from `SCOM_SDK_PATH`). The harness and `Save-McpTestResult.ps1` are used unchanged. No new packages.

**Storage**: none for alerts (state is never cached). The resolution-state catalogue stays in the alert area's cache. Test configuration in the git-ignored `.claude/expected-recent-alerts.json` and story 003's `.claude/expected-resolution-state.json`. Local results in `specs/004-recent-alerts/tests/results/`.

**Testing**: the two scripted lab runs in [quickstart.md](quickstart.md). No unit test project (Principle VI).

**Target Platform**: the story 001 to 003 test machine.

**Project Type**: stdio MCP server (three projects), plus test scripts.

**Performance Goals**: none set. One SDK count and one bounded read when the window is not truncated; about 18 extra counts for a truncated 24-hour window ([R2](research.md#r2-getting-the-newest-limit-alerts-with-a-bounded-read-narrow-the-window-by-counting)).

**Constraints**:
- No SDK type outside the Adapter. Result types live in Core.
- "Recent" is time raised: criteria on `TimeRaised`, the readers' `lastModified` argument always `null`, sort on `TimeRaised` then `Id`.
- The read is bounded: at most 10,000 rows per call, and normally fewer than `limit` plus one second's alerts.
- Criteria times are UTC, snapped up to SQL's datetime grid; SDK times are marked UTC, never converted from local ([R4](research.md#r4-times-utc-in-utc-out-on-sqls-datetime-grid)).
- Criteria are SCOM expression text built from typed values by one private method, because `MonitoringAlertCriteria` has no public XML constructor ([R10](research.md#r10-building-the-criteria-scoms-expression-text-from-a-small-typed-builder)).
- No committed file holds a server, account, alert name, source name, fixture alert ID or the custom state's name.
- **Lab prerequisite**: the owner builds the fixture ([R8](research.md#r8-fixture-and-test-configuration)). If the lab cannot hold it, the verdict is `blocked`.
- **Known blocking risk**: the partial reader may refuse `TimeRaised` or `MonitoringObjectDisplayName`, which the prototype did not prove ([R3](research.md#r3-the-read-the-partial-reader-with-two-columns-the-prototype-did-not-prove)). If it does, record it and stop for a scope decision; the likely decision is the full reader.
- **Risk** (carried from story 001): Defender blocks newly built executables on the development workstation, so the runs need the test machine.

**Scale/Scope**: one new tool method on the existing `AlertTools`, one new method on the existing alert area, three small Core types, two test scripts, one `.gitignore` line.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.* Checked against constitution 1.2.0.

| Rule | Pre-design | Post-design |
|---|---|---|
| I. Lean proof first | Pass. One outcome, three verdicts, half-day timebox. | Pass. Two declared blocking conditions: the lab cannot hold the fixture; the partial reader refuses a needed column (R3). |
| II. Domain handoff | Pass. The spec carries the SDK calls, target, expected output and trap. | Pass, with one correction to the handoff: its suggested `limit + 1` read is last-modified order (R1). The plan keeps the handoff's calls and adds counts to make them answer by time raised (R2). The owner should know this before tasks. |
| III. Narrow spec | Pass. | Pass. |
| IV. One story at a time | Pass. Story 003 has its verdict (`proved`). No later story is specified. | Pass. |
| V. Build only what the story uses | Pass. | Pass. Every new member has a caller in this story: `GetManagementGroupAlerts` (the tool), `RecentAlert`, `ResolutionStateRef`, `RecentAlertList` (the result). No filter options, no paging, no generic `AlertList`, no criteria builder beyond the one `TimeRaised >=` term, no shared helper changes. The narrowing search is not an abstraction; it is the least code that meets FR-009 and FR-016 together (R2). Story 003's two recorded exceptions (base class with one subclass; `ClearCache()` with no caller) carry over unchanged, and this story neither widens nor closes them. |
| VI. Exactly two tests, trap detectable; Claude Code, Sonnet medium, unattended, structured results; scripts and results in the story folder | Pass. | Pass. The fixture defeats filtering on last modified (before-window alert) and sorting on it (trap pair), and the custom-state alert defeats a static state table. The over-limit test checks count, flag and order. Unverified and said so in the spec: whether a truncated list is the newest `limit` (R2 is the protection), and non-UTC criteria (lab is UTC+0). |
| VII. One canonical record | Pass. | Pass. `proof.md` and `docs/004-recent-alerts.md` follow the verdict. `research.md`, both contracts and `quickstart.md` name their readers. `data-model.md` is not generated: the spec's Key Entities, R6 and the tool contract define every shape. |
| Dependency injection | Pass. | Pass. The new method goes on the existing injected `AlertTools`. |
| SDK stays in the Adapter | Pass. | Pass. The Host sees `RecentAlertList` and friends from Core. Severity and priority names come from SDK enums inside the Adapter. |
| Scoped access | Pass. | Pass. The whole read, sort and naming happen inside `GetManagementGroupAlerts`, which returns an immutable Core list inside the callback. The reader is disposed before it returns. |
| Connection hides the SDK group | Pass. | Pass. No change to `ManagementGroupConnection`. |
| Lean with the SDK | Pass. | Pass. The partial reader with ten columns, not full alert objects. Extra round trips are counts only. |
| Caching | Pass. Alerts are state. | Pass. Nothing new is cached. The catalogue is read through story 003's cached method. |
| One identity, no fallback | Pass. | Pass. No connection change. |
| Text from SCOM is data | Pass. | Pass. Alert and source names appear only as `name` and `source` values; the tool description is fixed text. |

**Gate result**: pass. No new exceptions. No unresolved clarifications.

## Project Structure

### Documentation (this feature)

```text
specs/004-recent-alerts/
├── spec.md
├── plan.md                                  # this file
├── research.md                              # decisions and evidence (reader: implementer)
├── quickstart.md                            # the lab runs (reader: whoever runs the proof)
├── contracts/
│   ├── scom_list_recent_alerts.md           # tool listing, inputs, output, read (reader: implementer, tester)
│   └── test-scripts.md                      # what story 004's scripts add to story 002's contract (reader: implementer)
├── checklists/requirements.md
├── tests/                                   # written during implementation
│   ├── test-recent-alerts-happy.ps1
│   ├── test-recent-alerts-over-limit.ps1
│   └── results/                             # local results from passing runs
└── proof.md                                 # written during implementation (Principle VII)
```

### Source Code (repository root)

`+` marks a new file; `~` a changed one.

```text
.gitignore                                   ~ + .claude/expected-recent-alerts.json
src/
├── CookdownCommunity.Scom.Mcp.Core/
│   └── Alerts/
│       ├── RecentAlert.cs                   + immutable alert row
│       ├── ResolutionStateRef.cs            + { Code, Name? }
│       └── RecentAlertList.cs               + { Since, Limit, Truncated, Alerts }
├── CookdownCommunity.Scom.Mcp.Adapter/
│   └── Operations/Alerts/
│       ├── IAlertOperations.cs              ~ + GetManagementGroupAlerts(DateTime sinceUtc, int limit)
│       └── AlertOperations.cs               ~ + count, narrow, partial read, sort, name states; private criteria and UTC helpers
└── CookdownCommunity.Scom.Mcp.Host/
    └── Tools/
        └── AlertTools.cs                    ~ + scom_list_recent_alerts and RecentAlertsResult
docs/
└── 004-recent-alerts.md                     # terse overview, after the verdict
```

**Structure Decision**: the three existing projects and the folders story 003 made. No new folders (FR-018). Project files do not change.

**Order of work**, so a fault is easy to place:

1. Core types, then `GetManagementGroupAlerts` in `AlertOperations`, then the tool in `AlertTools`. Build.
2. Owner builds the fixture and `.claude/expected-recent-alerts.json`, and records each fixture alert's raised and last-modified times from the console.
3. Write the happy-path script and run it. A failure that is an `error` naming a property is the R3 blocking condition: stop.
4. Write the over-limit script and run it.
5. Write `proof.md` and `docs/004-recent-alerts.md`, then run the secret search (SC-004).

**Key design points**, each detailed in research:

- The readers' order is last modified, so the newest `limit` by time raised comes from counting, narrowing and sorting, not from the first rows read (R1, R2).
- The window boundary is inclusive and exact: `since` snapped up to the SQL datetime grid, and the echoed `since` is the snapped value (R4).
- SCOM always uses UTC, but the SDK returns times as `Unspecified`. One commented helper in `AlertOperations` forces them to UTC with `SpecifyKind`, never `ToUniversalTime`, as Cookdown's connectors already do (R4).
- The criteria text comes from one private method, `TimeRaisedAtOrAfter(DateTime utc)`, which formats an invariant-culture literal with no `Z` and throws on a non-UTC kind. No caller text reaches it. A full criteria builder, such as `cookdown-scom-mcp`'s `AlertCriteria`, waits for the first story with caller-supplied filters (R10).
- `since` is a string parsed in the Host and must carry `Z` or an offset; `limit` is checked there; bad input never reaches SCOM (R5).
- State names come from one lookup built from the cached catalogue per call; an unknown code gives a `resolutionState` with no `name` (R6).
- `Parameters` is requested so `name` is the formatted alert name, and is not returned (R3).

## Complexity Tracking

No new violations. Story 003's two Principle V exceptions (`BaseManagementGroupOperation` with one subclass, `IOperations.ClearCache()` with no caller) remain as recorded in [story 003's plan](../003-resolution-states/plan.md#complexity-tracking); this story does not change either.
