# Feature Specification: List recent alerts

**Created**: 2026-11-18

**Status**: Implemented

**Input**: Owner's story 004 specify prompt (2026-11-18): an operator asks what alerts the management group has raised recently and gets them newest first, each with its resolution state named, through a new tool `scom_list_recent_alerts`. Builds on story 003. Governed by constitution 1.2.0.

**Source**: [constitution](../../.specify/memory/constitution.md); prototype design notes (`adapter-components.md`) (Adapter design and caching rules); prototype design notes (`alert-operations-sdk-usage.md`) (validated SDK usage, rows C03 AlertsInManagementGroup, C03 FirstAlertsInManagementGroup and C16 PartialAlertsInManagementGroup); story 003 [spec](../003-resolution-states/spec.md) and [proof](../003-resolution-states/proof.md) (folder layout, `ManagementGroupConnection.Alerts`, `AlertOperations` and its cached resolution-state catalogue); story 002 [spec](../002-mcp-test-harness/spec.md) (test harness `tests/Invoke-McpTest.ps1`).

## Goal

From an MCP client, an operator asks what alerts the management group has raised recently and gets them newest first, each with its resolution state named.

**Pass**: against the lab, `scom_list_recent_alerts` returns the known alerts raised in the window, newest by time raised first, each with the correct resolution-state name (including a custom state). **Fail**: anything else.

## Clarifications

### Session 2026-11-18

- Q: Should "recent" mean the time an alert was raised, so `since` filters on time raised and the list is sorted on it, never on last modified? → A: Yes, time raised.
- Q: Should closed alerts (resolution state 255) be included? → A: Yes, every resolution state, Closed included.
- Q: When `since` is omitted, how far back should the window start, and is there a maximum look-back? → A: 24 hours; no maximum beyond SCOM's alert retention.
- Q: What should the default `limit` and the highest allowed `limit` be? → A: Default 25, from 1 to 200.
- Q: Should the over-limit test also make an untruncated call and check the truncated result is its first two alerts? → A: No, a single call only.

## Domain handoff

| Item | Value |
|---|---|
| Known SDK calls | `new MonitoringAlertCriteria("TimeRaised >= '<utc>'")`, then `GetMonitoringAlertsCount(criteria)` and either `GetMonitoringAlertReader(criteria, null)` (read `limit + 1` rows to detect truncation) or the leaner `GetPartialMonitoringAlertReader(criteria, null, params MonitoringAlertProperty[])`. The plan picks the leanest call that returns the fields the tool needs (constitution: prefer `Partial*`). State names come from story 003's cached catalogue (`GetResolutionStates()`), not from a second SDK call per alert. |
| Known target | The lab management group from stories 001 and 003, with known fixture alerts the owner prepares before the tests run (see "Lab fixture" below). Their IDs and the window start are recorded in local, git-ignored configuration; they appear as they are in the record (constitution 1.3.0, Redaction). |
| Expected output | The known alerts raised since the window start, newest `timeRaised` first, each `resolutionState.name` matching the catalogue entry for its code. |
| Likely trap | **Raised versus last modified.** "Recent" filtered or sorted on `LastModified` returns an old alert that was recently touched (closed, re-owned, noted) and orders by the wrong clock. Secondary: criteria times not in UTC or not snapped to the SQL datetime grid; an unbounded read that silently returns everything; a state shown by code only. |

### Lab fixture

The owner prepares these alerts in the lab before the tests run and records their IDs and the window start (`since`) in local configuration:

| Role | Raised | Last modified | Purpose |
|---|---|---|---|
| **Custom-state alert** | at or after `since` | any | Set to the custom resolution state recorded for story 003. Proves a custom state is named from the catalogue. |
| **Trap older** | at or after `since`, before trap newer | after trap newer was last modified | Raised order and last-modified order differ. Sorting on `LastModified` puts it first, which fails. |
| **Trap newer** | after trap older | before trap older was last modified | The other half of the pair. |
| **Before window** | before `since` | after `since` | Filtering on `LastModified` includes it, which fails. |

One alert may hold more than one role (for example, trap older may also be the custom-state alert) as long as every row's conditions hold. The window holds at least three alerts, so the failure-path test can truncate it.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - List the alerts raised recently (Priority: P1)

As an operator using an MCP client, I ask what alerts the management group has raised recently and get them newest first by the time each was raised, with each alert's resolution state named as this management group names it, including custom states. When there are more alerts than I asked for, I get the newest ones and am told the list was cut short.

**Why this priority**: it is the only story. "What has fired recently?" is the first question in most alert investigations, and both of its common mistakes (the wrong clock, and a state shown only as a number) mislead the operator without looking wrong.

**Independent Test**: with the server built, the lab profile present, the story 003 custom state configuration present and the lab fixture prepared, run the happy-path test script, then the over-limit test script.

**Acceptance Scenarios**:

1. **Happy path (the acceptance example, against the lab)**. **Given** the built server, the lab profile for account B, the story 003 custom state configuration, and the fixture configuration (window start and fixture alert IDs), **When** the happy-path test script calls `scom_list_recent_alerts` once with the configured `since` and `limit` 200, **Then** the result has no `error`; `truncated` is `false`; every fixture alert raised in the window is present and the before-window alert is absent; every row's `timeRaised` is at or after `since`; rows are ordered by `timeRaised` descending; trap newer comes before trap older; trap older's `lastModified` is later than trap newer's (the fixture is armed); every row whose code is built-in carries the built-in name; and the custom-state alert carries the custom code and its configured name. The script exits 0.
2. **Named failure path: more alerts than the limit (against the lab)**. **Given** the same profile and fixture configuration, **When** the over-limit test script calls `scom_list_recent_alerts` once with the configured `since` and `limit` 2, **Then** the result has no `error`, holds exactly 2 alerts with `truncated: true`, and its 2 alerts are ordered by `timeRaised` descending. The script exits 0.

**Trap detection in the acceptance example**: an implementation that filters on `LastModified` returns the before-window alert, which fails scenario 1. One that sorts on `LastModified` puts trap older before trap newer, which fails scenario 1. One that names states from a static table, or shows only the code, fails the custom-state check. One that reads everything fails scenario 2 (more than 2 rows, or `truncated: false`). One that reads an arbitrary `limit + 1` rows and then sorts them passes scenario 2 while returning alerts that may not be the newest 2; the tests do not catch that, so the proof reports FR-009's "newest `limit`" as unverified. Criteria times that are not UTC are caught only if the server's time zone is not UTC; the lab runs at UTC+0, so the proof reports that secondary trap as unverified.

### Edge Cases

These behaviours are required but neither test exercises them. The proof record reports each as unverified.

- `since` is omitted: the window starts 24 hours before the call (FR-003). Both tests pass `since`.
- `limit` is omitted: 25 alerts at most (FR-004). Both tests pass `limit`.
- More alerts match than `limit`: the alerts returned are the newest `limit` of the whole window, not any `limit` alerts sorted (FR-009). The over-limit test checks count, flag and order only.
- `limit` is outside 1 to 200, or `since` cannot be read as a timestamp or carries no UTC designator or offset: the tool returns an `error` and no alerts, and makes no SDK call (FR-005).
- `since` is in the future: the tool returns no alerts, `truncated: false`, and no error.
- `since` falls between two values on the SQL datetime grid: the window boundary is the snapped value, and the `since` the result echoes is that value (FR-006).
- Two alerts have the same `timeRaised`: they are ordered by `id` ascending (FR-008). The fixture does not require a tie.
- An alert's resolution state is not in the catalogue (for example, a state created after the catalogue was cached on this connection): the alert is returned with its code and no `name`, never a guessed name (FR-011).
- The connection cannot be made or the SDK is missing: the tool returns an `error` and no alerts (FR-012), as `scom_list_resolution_states` does. Story 003 proved that path for the alert area; this story does not test it again.
- Alerts are raised or modified between the count and the read: the result is still at most `limit` rows, newest first. No consistency between count and read is promised.

## Stop condition

The story stops when both tests have run and one verdict is recorded: `proved`, `disproved` or `blocked`. If something blocks the story (for example the lab lacks the trap pair, the partial reader cannot return a needed field, or the SDK cannot return the newest `limit` alerts without reading the whole window), the first blocking condition is recorded and work stops for a scope decision. The timebox is half a day, with a checkpoint at any block.

## Out of scope

- Filters other than `since` and `limit` (severity, priority, state, owner, object, class, group, title), and alert counts as a separate tool.
- Filtering or ordering on last-modified time, or offering a choice of clock.
- Paging beyond the first `limit` rows, and refusing on over-limit (the tool truncates and flags instead). A total count of matching alerts in the result.
- Alert detail, description, context, parameters, history and knowledge, and any field not in FR-007.
- Any write: updating alerts, adding notes, changing resolution states.
- Refreshing the resolution-state catalogue when an alert carries an unknown code; calling `ClearCache()` or adding `InvalidateCaches()`, reconnect or the interval health check.
- Restricted-role identities. The proof runs as lab account B, as in stories 001 and 003.
- Any client other than Claude Code.
- A wrong-password or missing-SDK test for this tool (story 003 proved the area's failure path).
- Changing `scom_list_resolution_states`, `scom_test_connection` or the harness `tests/Invoke-McpTest.ps1`.
- New folders, unless this story puts a file in them.

## Requirements *(mandatory)*

### Functional Requirements

**Tool**

- **FR-001**: The server MUST expose a tool named `scom_list_recent_alerts`, marked read-only, idempotent and not open-world, returning structured content.
- **FR-002**: The tool MUST take two optional inputs: `since`, an ISO 8601 timestamp, and `limit`, an integer.
- **FR-003**: When `since` is omitted, the window MUST start 24 hours before the call, in UTC. There is no maximum look-back beyond SCOM's own alert retention.
- **FR-004**: When `limit` is omitted it MUST be 25. A given `limit` MUST be from 1 to 200.
- **FR-005**: A `limit` outside 1 to 200, or a `since` that cannot be read or has no UTC designator or offset, MUST return a result with a non-empty `error` and no `alerts`, without reaching SCOM. A `since` with a non-zero offset MUST be converted to UTC, never read as local time.
- **FR-006**: On success the tool MUST return `{ "since": "<utc>", "limit": <n>, "truncated": <bool>, "alerts": [ ... ] }`, where `since` is the window start actually applied (after any snapping to SCOM's time precision) and `limit` is the limit applied. All times MUST be UTC ISO 8601 with a `Z` designator.
- **FR-007**: Each alert MUST be `{ "id", "name", "severity", "priority", "resolutionState": { "code", "name" }, "timeRaised", "lastModified", "source", "isMonitorAlert" }`: `id` is the alert's ID; `name` is the alert's name; `severity` and `priority` are SCOM's names for them (for example `Error`, `High`), not numbers; `resolutionState.code` is the alert's state code; `timeRaised` and `lastModified` are the alert's raised and last-modified times; `source` is the display name of the monitoring object that raised it; `isMonitorAlert` says whether a monitor raised it.
- **FR-008**: "Recent" means time raised. `alerts` MUST hold only alerts whose time raised is at or after `since`, MUST be ordered by `timeRaised` descending with ties ordered by `id` ascending, and MUST NOT be filtered or ordered on last-modified time.
- **FR-009**: When more alerts match than `limit`, `alerts` MUST hold exactly `limit` alerts, and they MUST be the first `limit` alerts of the full matching set in FR-008's order. `truncated` MUST be `true` exactly when more alerts match than were returned.
- **FR-010**: Alerts of every resolution state, including Closed (255), MUST be included.
- **FR-011**: `resolutionState.name` MUST come from story 003's cached catalogue for the alert's code. A code not in the catalogue MUST give a `resolutionState` with its `code` and no `name` (the MCP SDK's JSON settings leave out null members). The tool MUST NOT read the catalogue once per alert or name a state from a static table.
- **FR-012**: Any failure (the connection cannot be made, the SDK is missing, or the read throws) MUST be returned as a result with a non-empty `error` and no `alerts`, never as an MCP error. A missing SDK MUST give the same `error` text as `scom_test_connection`.
- **FR-013**: Alert names and source names are SCOM text. They MUST appear only as `name` and `source` values in the result, never in the tool's title or description.
- **FR-014**: The tool MUST reach SCOM only through `IAuthorisedScomConnection.UseManagementGroup<T>(...)`, and the result MUST be fully materialised inside that callback.

**Adapter**

- **FR-015**: `IAlertOperations` MUST gain `GetManagementGroupAlerts(since, limit)`. `AlertOperations` MUST implement it on the base class's `Connection`.
- **FR-016**: The read MUST be bounded: it MUST NOT bring more alert rows into memory than it needs to return the newest `limit` and decide `truncated`. It MUST use the leanest SDK read that returns FR-007's fields, preferring a partial read.
- **FR-017**: Alerts are state and MUST NOT be cached. The resolution-state catalogue stays cached in the alert area as story 003 built it.
- **FR-018**: The alert result type MUST live in Core under `Alerts/` and contain no SDK type. The tool MUST live in Host `Tools/AlertTools`. No new folders unless this story puts a file in them.

**Tests**

- **FR-019**: This story's two tests MUST be committed as `specs/004-recent-alerts/tests/test-recent-alerts-happy.ps1` and `specs/004-recent-alerts/tests/test-recent-alerts-over-limit.ps1`. Each takes `-Profile` as a required parameter, calls `tests/Invoke-McpTest.ps1` unchanged with the one tool `scom_list_recent_alerts`, decides only from the harness summary's structured results, prints the summary followed by one pass or fail line per assertion, and exits 0 only when every assertion holds. A non-zero exit from the harness is a test failure.
- **FR-020**: The happy-path script MUST assert: exactly one tool call; no MCP error; no `error`; `truncated: false`; the echoed `since` is within one SQL datetime tick of the configured `since`; the custom-state, trap older and trap newer alerts are present; the before-window alert is absent; every row's `timeRaised` is at or after the echoed `since`; `timeRaised` is non-increasing down the list; trap newer comes before trap older; trap older's `lastModified` is later than trap newer's; every row with a built-in code carries that code's built-in name; and the custom-state alert carries story 003's configured custom code and name.
- **FR-021**: The over-limit script MUST call once with the configured `since` and `limit` 2, and assert: exactly one tool call; no MCP error; no `error`; the echoed `limit` is 2; exactly 2 alerts; `truncated: true`; and the 2 alerts' `timeRaised` values are non-increasing.
- **FR-022**: The window start and the fixture alert IDs MUST come from local, git-ignored configuration or the environment, never from a committed file; the custom state's code and name come from story 003's local configuration. If any is missing, a script MUST exit non-zero, saying what is missing, without starting Claude Code.
- **FR-023**: When every assertion holds, a test script MUST write the run's summary, with secrets redacted as story 002 requires, to `specs/004-recent-alerts/tests/results/<test>.json`, overwriting the previous file; a failing run MUST NOT write or change it. Alert names, sources, IDs and state names are kept as they are.

### Key Entities

| Entity | What it is |
|---|---|
| Recent alert | One alert raised in the window: its ID, name, severity, priority, resolution state (code and name), time raised, last modified, source object's display name and whether a monitor raised it. |
| Recent-alert list | The tool's result: the window start and limit applied, whether it was truncated, and the alerts, newest raised first. Its type lives in Core and holds no SDK type. |
| Window start (`since`) | The UTC time from which alerts count as recent, compared with each alert's time raised. |
| Lab fixture | The owner's known alerts in the lab: a custom-state alert, the trap pair and a before-window alert. |
| Fixture configuration | The owner's local, git-ignored record of the window start and the fixture alert IDs by role. Not committed, because it differs per lab. |
| Local result | The summary of a test's last passing run, under `specs/004-recent-alerts/tests/results/`, with lab values as they are and only secrets redacted. |

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Against the lab, the happy-path script exits 0 in a single unattended run.
- **SC-002**: Against the lab, the over-limit script exits 0 in a single unattended run.
- **SC-003**: The proof records, from the SCOM console, each fixture alert's time raised and last modified, showing that the trap pair and the before-window alert met their conditions when the tests ran.
- **SC-004**: No committed file contains the lab password or any other secret key (checked by searching the committed tree for the profile's password). Lab names, alert names, sources and IDs may appear.
- **SC-005**: The story closes with one verdict and one proof record that identifies the scripts to regenerate results and states the exact model, the Claude Code version, the effective identity, the elapsed time, the SDK read chosen, and every case left unverified.

## Documentation

Per constitution 1.2.0, Principle VII:

- **Proof record**: `specs/004-recent-alerts/proof.md`. It covers what the operator can now do, how to prepare the lab fixture and record it in local configuration, how to run the two test scripts, and the proof itself. It identifies the scripts to regenerate results rather than repeating them.
- **Overview**: `docs/004-recent-alerts.md`, terse, added once the verdict is in.

## Assumptions

- **Story 003 is the base**: this story's branch starts from story 003's implementation (`origin/003-resolution-states`), which holds the folder layout, `ManagementGroupConnection.Alerts`, `AlertOperations`, the resolution-state cache, and story 003's local custom state configuration (`.claude/expected-resolution-state.json`).
- **The owner prepares the fixture**: the owner raises and modifies the fixture alerts in the lab (for example by setting trap older's state or owner after trap newer was last modified, and touching the before-window alert after `since`). Fixture alerts must still be within the lab's retention when the tests run; closed alerts in the lab groom after about 7 days.
- **The lab is quiet enough**: fewer than 200 alerts are raised in the fixture window, so the happy path is not truncated. If it is, the owner moves `since` later or that is the first blocking condition.
- **Built-in names are English**, as in story 003.
- **Profiles**: the lab profile for account B from story 003 is reused unchanged. Neither test needs the wrong-password profile.
- **Account B may read alerts** across the management group. If it cannot, that is the first blocking condition.
- **SCOM stores alert times in UTC**, and the SDK returns them as UTC.
- **The newest `limit` alerts can be read without reading the whole window**. The plan confirms which SDK read returns rows newest first, or how to get them bounded. If none can, that is a blocking condition (FR-016 against FR-009).
- **Lab values are not redacted** (constitution 1.3.0, Redaction): the labs are isolated and synthetic, so server, account, alert and source names, IDs and the custom state name appear as they are in local results, screenshots and the proof. Only passwords and secret keys are redacted.
- **Timebox**: half a day.

## Decisions

- 2026-11-18: Redaction narrowed to passwords and secret keys only (constitution 1.3.0). FR-023, SC-004 and the test-script contract no longer replace alert names, sources, IDs or custom state names.

- 2026-11-18: "Recent" means time raised. `since` filters on time raised and the list is ordered by time raised. The owner confirmed this in the clarify round; it settles the Adapter design's "meaning of `since`" open item.
- 2026-11-18: Ties on `timeRaised` are ordered by `id` ascending, so the order is the same on every call.
- 2026-11-18: The over-limit test makes one call and checks count, flag and order. It does not check that a truncated list is the newest `limit` of the window (owner's choice in the clarify round); the proof reports that as unverified.
