# Feature Specification — 021 · Get SCOM overview

[Implementation plan](plan.md) · [Rerun instructions](proof.md)

**Input**: the owner's candidate [Get SCOM Overview specification](../../docs/get-scom-overview-spec.md), specified as one story on 2026-11-20 at the owner's request. See [plan and alignment](plan.md) and [tasks](tasks.md). The candidate holds the SCOM performance and reliability evidence; this spec carries forward only what decides the design.

## Goal

An operator who calls `scom_get_overview` gets three counts for the management group, as the server's identity sees it: the alerts currently open, those of them raised in the last `hours` (24 by default), and the open alerts of severity 2, `Error` (the console's Critical), each counted by SCOM, with the management group's name and the cutoff it applied, and with a count SCOM could not read named as unavailable rather than reported as zero. **Pass**: the counts and cutoff checks below agree count for count with an independent read of every retained alert, recorded just before and just after the run, and an `hours` of 169 returns the range error. **Fail**: anything else.

## Clarifications

### Session 2026-11-21 (the owner's answers to the clarify batch for stories 017–023, given 2026-11-20)

- Q: Is every failure in stories 017–023 `{ error }` in the result, or story 016's `isError` result with a `code` (X-Q1)? → A: `{ error }` in the result for every batch tool, as tools 001–013 return it.
- Q: May a story keep a third script for its named failure rather than fold it into check 2 (X-Q2, settles 021-Q8)? → A: Yes. Principle VI is to be amended so that each story keeps the candidate's two acceptance checks and adds its named tool failure as a third script. Here the candidate's checks stay checks 1 and 2, and the out-of-range `hours` call becomes its own script.
- Q: When may a fixture write to the lab (X-Q4, settles 021-Q7)? → A: Where a check needs it, and for the optional writes too. This story keeps its drafted writes: an owner change, a recent alert set to custom state 160, and alerts raised or closed where a role is missing.
- Q: When a batch tool is installed, does its story update the earlier tools' pointers it makes stale (X-Q5)? → A: Yes. The installing story updates the earlier tools' descriptions, hints and help entries it makes stale, names only installed tools, and re-runs those stories' checks.
- Q: What is the severity-2 count called (X-Q7, settles 021-Q6)? → A: Story 004's `Error`: `openError` here, and `openAlerts.error` in story 020.
- Q: Which window input and range does the tool take (X-Q8, settles 021-Q1)? → A: `hours`, default 24, 1 to 168, as story 009's `scom_get_timeline` takes it, not `lookbackHours` up to 720.
- Q: Are the summary numbers named `counts` or `totals` (X-Q12)? → A: `counts`, as here and in story 018; story 019 renames its `totals`.
- Q: Are the batch's names aligned with the shipped conventions (X-Q15)? → A: Yes: this tool is `scom_get_overview`, no longer repeating the `scom` prefix. The story's directory and branch keep their names.
- Q: Does the severity-2 count cover severity 2 only, or High priority too (021-Q2)? → A: Severity 2 only, named `openError` per X-Q7.
- Q: What does the result echo (021-Q3)? → A: `since`, `hours` and the management group's name, as story 016 returns it. The name comes from the connection with no SCOM read; no identity.
- Q: When a count fails after connecting, does the call return what was read or fail as a whole (021-Q4)? → A: It returns what was read, with failed counts in `unavailable`, even when all three fail.
- Q: Three server-side counts, or one read of the open rows counted in memory (021-Q5)? → A: Three server-side counts, described as not a snapshot.
- Q: Does FR-008 name the MCP SDK's binding failure for a non-integer input as an exception (021-R1)? → A: No exception is named, and a fraction stays unverified, here and in stories 018, 019 and 023.
- Q: Are the 2026-11-20 probe figures acceptable as recorded only in the spec (020-R2, for all seven specs)? → A: Yes, as recorded; the build re-records them.

## Dependencies and assumptions

- **Story 004** (proved): its whole-group count (`OperationalData.GetMonitoringAlertsCount`, called in `AlertOperations.CountRaisedAtOrAfter`), its raised-time criteria text (`TimeRaisedAtOrAfter`: invariant culture, no zone) and its SQL `datetime` snap (`CeilingToSqlDateTime`) are reused, with its rule that recent means time raised ([004 research R1](../004-recent-alerts/research.md#r1-both-alert-readers-return-rows-by-last-modified-time-not-time-raised), [R4](../004-recent-alerts/research.md#r4-times-utc-in-utc-out-on-sqls-datetime-grid)). Its result names severity 2 `Error`, which `openError` follows (decision 2). The code is present in this worktree.
- **Story 003** (proved): its catalogue holds 254 (Resolved) and 255 (Closed) as separate built-in states, and the lab's custom state 160 (`Cookdown.Lab.Fixtures.Investigating`, added by [`Set-LabResolutionStates.ps1`](../../tests/fixtures/lab/scripts/Set-LabResolutionStates.ps1)) gives check 1 its custom open state. This tool reads no catalogue.
- **Story 007** (proved): its `unavailable` `{ part, reason }` pattern is reused ([007 research R6](../007-object-details/research.md#r6-partial-failure)). The code is present.
- **Stories 014 and 015** (proved, merged): an installed tool must ship a bundled help entry ([014 FR-008](../014-offline-tool-help/spec.md)), and its root input schema is closed with unknown keys rejected before the handler ([015](../015-reject-unknown-arguments/spec.md)). The code is present.
- **Story 020** (proved and integrated first): its tool holds management server and agent status, and its open-alert counts use story 004's count call with the same `ResolutionState != 255` and `Severity = <n>` terms ([020 FR-005](../020-get-management-group-status/spec.md#functional-requirements)), with severity 2 keyed `error`, story 004's name, as `openError` is here. This story reuses those terms in `AlertOperations` (FR-003, SC-005).
- Domain errors use `{ error }`. The description directs callers to `scom_find_alerts` and `scom_get_management_group_status` (FR-001).
- **Unverified assumptions**, carried from the candidate:
  - a scoped role: whether a restricted user role's count is filtered to its scope, refused, or the full count (C15 I03). Only the administrator role has counted; the prototype's scoped account found no open alerts where the administrator found 25, with no in-scope comparison;
  - a non-UTC server: the cutoff literal carries no zone, and the lab runs at UTC+0;
  - cost on a large alert table: each count took 5–24 ms on the lab's 68 retained alerts (probe, 2026-11-20); no estate timing exists;
  - a failed count: permission denied, an unreachable service and a slow count are unverified for this call. The connection sets no SDK send/receive timeout, so a slow count waits for the SDK default;
  - a sub-count above `open` follows from three separate reads (inference); it has not been provoked.

## Domain handoff

- **Expert's starting reference** — the prototype's C15 alert count in management group, validated on SCOM 2022 as an administrator, and the Q01 open alerts and F15 shift handover user stories; this tool supersedes F15 in the shortlist. The console's nearest view is the Monitoring workspace's Active Alerts view, counted by severity. The candidate's [SCOM notes](../../docs/get-scom-overview-spec.md#scom-notes-for-performance-and-reliability) settle the count call, the criteria, the cutoff and what open and critical mean. A read-only probe on 2026-11-20 at 20:43 UTC repeated the candidate's three counts with FR-003's criteria, and an in-memory filter of a partial read of all 68 retained alerts gave the same numbers. The owner accepted the probe's figures as recorded, and the build re-records them (decision 12).
- **Fixture** — the candidate's [suggested lab fixture](../../docs/get-scom-overview-spec.md#suggested-lab-fixture), with the drafted lab writes where a role is missing (decision 8):
  - *Roles*, each chosen by its criterion and recorded just before the run, not fixed by ID:
    - an older open alert: open and raised before the 24-hour window (26 in the probe);
    - an older open alert last modified inside the window, story 004's `beforeWindow` role (one in the probe, raised about 138 hours and modified about 18 hours before); if none remains at recording, changing an older open alert's owner builds one (a lab write, as story 004's fixture did);
    - a recent custom-state alert: open, raised inside the window and in a custom state (160 in this lab). None exists (the probe's one state-160 alert was raised on 2026-11-13), so a lab write builds it: a new `-Kind Warning` alert from [`Send-LabFixtureEvent.ps1`](../../tests/fixtures/lab/scripts/Send-LabFixtureEvent.ps1) with a unique `-Message`, set to 160 by a committed script the plan names;
    - an open severity-2 alert (`Error`, the console's Critical). The probe found one, the fixture pack's `Cookdown.Lab.Fixtures monitor unhealthy` alert (Normal priority, raised 2026-11-13); if none is open, `-Kind Critical` raises one;
    - a recently closed alert, Closed and raised inside the window (7 in the probe), and a Closed severity-2 alert of any age (11 raised in the last 7 days, probe). Closed alerts groom after about 7 days; if none remains, one is raised and closed.
  - *The crossing alert* (check 2): an open alert raised *A* hours before the run, with ⌊*A*⌋ at least 1 and ⌈*A*⌉ at most 168, *A* not within 5 minutes of a whole hour, no other open alert raised between ⌊*A*⌋ hours less 5 minutes and ⌈*A*⌉ hours before the run (one just younger than ⌊*A*⌋ hours could age past it during the run), and last modified within the last ⌊*A*⌋ hours. The probe found the `beforeWindow` alert meeting every condition and six more needing only the last, which changing an alert's owner gives (a lab write, as story 004's fixture did). It looked within the earlier draft's maximum of 720 hours: the `beforeWindow` alert, raised about 138 hours before the probe, passes 168 hours about 30 hours after it, and how many of the six are within 168 hours was not recorded, so the crossing alert is chosen at recording. Check 2 also needs a Closed alert raised within the last ⌊*A*⌋ hours: check 1's recently closed alert serves when ⌊*A*⌋ is 24 or more; otherwise one is raised and closed.
  - *The record*: a read-only recorder the plan adds reads every retained alert's ID, resolution state, severity, priority, time raised and last modified with the partial alert reader, a different route from the count, notes the management group's name its own connection reports, and writes `tests/fixtures/local/expected-scom-overview.json` just before the run and a second record just after it. Each script that compares counts computes the expected counts from a record and the `since` the tool echoes. Raise alerts slowly (SCOM suspended a rule after 50 alerts in 60 seconds). The plan adds the definition to `tests/fixtures/README.md`.
- **Expected result** — With no input, the result identifies the recorded management group, defaults to 24 hours and returns the UTC cutoff on the SQL datetime grid. Compute the three expected counts from the independent alert records for that cutoff: all open alerts, open alerts raised since the cutoff and open severity-2 alerts. Verify the custom open state is counted, closed alerts are excluded and no count is unavailable.
  - for the crossing alert, `hours` ⌈*A*⌉ and ⌊*A*⌋ give `openRaisedSince` exactly one apart, with `open` and `openError` the same;
  - `hours: 169` gives an `error` saying 1 to 168 are allowed, with no `scomOverview`.
- **Likely mistake**:
  - *Recent means raised, not modified.* "What has come in since yesterday?" counts alerts raised in the window. An old alert re-owned, noted or re-stated today is not recent; a `LastModified` term, or a reader's `lastModified` argument (a changed-since filter), answers another question.
  - *Open is not New.* Every resolution state but 255 (Closed) is open: custom states such as 160 count, and so does 254, a separate built-in state named Resolved. A list of catalogue states drops an alert left on a deleted custom state's code.
  - *Critical is severity, not priority.* The console's Critical is severity 2, which `scom_list_recent_alerts` and `scom_get_alert` show as `Error` and this tool counts in `openError`. High priority is a separate field and is not counted.
  - *The window narrows one count.* `open` and `openError` cover every open alert, however old; only `openRaisedSince` uses `hours`. Severity-2 alerts raised in the window are not a count this tool gives.
  - *Three reads, not a snapshot.* An alert that opens or closes between reads can leave `openRaisedSince` or `openError` above `open`. No count is derived from another: `open` minus `openRaisedSince` is not an exact count of older alerts.
  - *A missing count is not zero, and zero is not proof.* A count SCOM could not read is left out and named in `unavailable`. A scoped role may see fewer alerts, with no error.
  - *Whole group only.* "How many critical alerts are on SQL01?" cannot be narrowed: the tool's one input is `hours`, and any other argument is rejected. SCOM's own alerts count too, such as management server alerts and rule-suspension notices, so totals move on their own.
  - *Alerts are not infrastructure health.* Management servers and agents are story 020's `scom_get_management_group_status`.

## User Scenarios & Testing

1. **Counts** (the candidate's check 1) — Given the record with every role in place, when the counts script calls `scom_get_overview` with no input, then the result has no `error` and no `unavailable`; `managementGroup` is the record's management group name; `hours` is 24; `since` is on the SQL `datetime` grid, no earlier than 24 hours before the call started and no later than 24 hours before it ended, allowing for the grid's upward rounding (under 4 ms, since grid values ending in 3 and 7 are 4 ms apart); and `counts` `open`, `openRaisedSince` and `openError` each equal the record's count for that `since`: the alerts in any state but 255, those of them raised at or after `since`, and those of them of severity 2. The records taken just before and just after give the same three values.
2. **A cutoff crossed** (the candidate's check 2) — Given the same record and the crossing alert, when the lookback script calls with `hours` ⌈*A*⌉ and then ⌊*A*⌋ in one session, then neither result has an `error` or `unavailable`; each echoes the `hours` passed and a `since` that many hours before its call, on the grid; each count equals the record's for that `since`; `open` and `openError` are the same in both; `openRaisedSince` is exactly one lower with ⌊*A*⌋, the crossing alert; and the record holds at least one Closed alert raised after both `since` values, which neither count includes.

   The candidate's partial failure, one count failing while the others succeed, is one of its open decisions, not one of its checks, and has no read-only route in the lab: the counts use fixed criteria, and the tool has no input that makes one fail. It stays unverified (SC-004) unless the plan finds such a route.
3. **A range error** (this story's named failure, a third script under the Principle VI amendment) — When the range script calls `scom_get_overview` with `hours: 169`, then the call returns an `error` in the structured result that names 1 to 168 as allowed, with no `scomOverview` and no MCP error.

## Functional Requirements

- **FR-001** — The server exposes `scom_get_overview`, titled "Get SCOM overview": read-only, idempotent, not open-world, with structured content. Its description is fixed text with no SCOM text and ends with story 014's help hint. It says:
  - it counts the management group's open alerts as the server's configured identity sees them; open means any resolution state but 255 (Closed), custom states included;
  - `openRaisedSince` counts open alerts raised at or after `since`, which is `hours` before the call (default 24, 1 to 168), by time raised, not last modified;
  - `openError` counts open alerts of severity 2, which the alert tools show as `Error` and the console calls Critical, whatever their priority or age;
  - the three counts are separate reads, not a snapshot, so one may exceed `open` by alerts that changed between them;
  - a count SCOM could not read is named in `unavailable` and left out, never reported as zero;
  - it lists no alerts: `scom_find_alerts` lists the open alerts (its default set, which it calls active), and `scom_list_recent_alerts`, given the returned `since`, lists the alerts raised since then, closed ones included; management servers and agents are in `scom_get_management_group_status`.

  The installed tool description names `scom_find_alerts` and `scom_get_management_group_status`. If this tool makes an earlier tool's description, hint or help entry stale, the same change updates it and re-runs that story's scripts (SC-005, decision 10). It has a bundled help entry, and story 015's closed schema and unknown-argument rejection apply unchanged.
- **FR-002** — Input. No other input exists.

  | Input | Required | Rule |
  |---|---|---|
  | `hours` | no | Whole hours, a JSON integer. When omitted or null, the **default is 24**. A caller may pass **1 to 168** (7 days), as story 009's `hours`. It sets only `openRaisedSince`'s cutoff, and it is checked before SCOM is reached. |

  The default, minimum and maximum are the owner's values (decision 1), product policy, not verified technical limits. Each has one named definition in the owning code, used wherever it is enforced or described: validation, error message, tool description and help entry.
- **FR-003** — The reads, from the candidate's SCOM notes: three `OperationalData.GetMonitoringAlertsCount(MonitoringAlertCriteria)` calls (decision 5) inside one `UseManagementGroup` callback, in this order:
  1. `open`: `ResolutionState != 255`;
  2. `openRaisedSince`: `ResolutionState != 255 AND TimeRaised >= '<since>'`;
  3. `openError`: `ResolutionState != 255 AND Severity = 2`.

  The criteria are built in `AlertOperations` beside story 004's `TimeRaisedAtOrAfter`, from typed values only, with the case-sensitive property names shown, reusing story 020's open and severity terms where it has built them. Each count returns one number and transfers no alert row. No alert reader, resolution-state catalogue read or list of states; no `LastModified` or `Priority` term; and none of the obsolete `ManagementGroup` or `PartialMonitoringObjectBase` count overloads. Nothing is cached by this story: alerts are state and are counted on every call, and with no cache of its own the story has nowhere to set the cache-dirty flag (story 010, FR-010). No SDK timeout is added.
- **FR-004** — The cutoff. `DateTime.UtcNow` is read once per call, before the first count. `since` is that time minus `hours` hours, with `Kind == Utc`, rounded up to the SQL `datetime` grid by story 004's `CeilingToSqlDateTime`, and written by `TimeRaisedAtOrAfter`'s invariant-culture `yyyy-MM-ddTHH:mm:ss.fff` literal with no zone. The comparison is inclusive: an alert raised exactly at `since` is counted. The result echoes this `since` and the applied `hours` (decision 3).
- **FR-005** — The counts (decisions 2 and 5):
  - open is a resolution state other than 255, never a list of catalogue states: custom states and 254 (Resolved) count as open, as does an alert left on a deleted state's code;
  - `openRaisedSince` filters on time raised only; an alert's last-modified time never decides it;
  - `openError` is severity 2 (SDK `ManagementPackAlertSeverity.Error`, story 004's `Error`, the console's Critical), of any priority and any time raised;
  - each count is SCOM's own number. None is derived from, clamped to or checked against another, and a sub-count above `open` is returned as read.
- **FR-006** — The result holds exactly one of `scomOverview` or `error`. Null fields are left out. `scomOverview` is `{ "managementGroup", "hours", "since", "counts", "unavailable" }`:
  - `managementGroup` is the connected management group's name, as `scom_test_connection` and story 016's `scom_find_alerts` return it, taken from the connection with no SCOM read (decision 3). It is SCOM text, returned only as data;
  - `hours` is the value applied, 24 when omitted; `since` is UTC ISO 8601 with `Z`, as story 004 writes times;
  - `counts` is `{ "open", "openRaisedSince", "openError" }`, each a whole number, and 0 when SCOM counted none;
  - the result names no identity or alert (decision 3); `scom_test_connection` reports the identity.
- **FR-007** — A count that fails (decision 4):
  - each count is guarded separately, and the later counts are still read after one throws;
  - a count that throws is left out of `counts`, never returned as zero, and `unavailable` lists `{ "part", "reason" }`, as story 007 lists its parts, with `part` the count's name (`open`, `openRaisedSince` or `openError`) and `reason` the failure's message;
  - `counts` is left out when no count was read, and `unavailable` when every count was. When all three fail after connecting, the result is still `scomOverview`, holding only `managementGroup`, `hours`, `since` and `unavailable`;
  - failure messages are SCOM text, returned only as data.
- **FR-008** — Failures are `{ "error": "<text>" }` in the result, as tools 001–013 return them, and none is an MCP error except story 015's rejection (decision 9):
  - a non-null `hours` must be a JSON integer from 1 to 168. Other tokens, including quoted numbers and decimal or exponent spellings, return an `error` naming the range before SCOM is reached;
  - any other argument returns story 015's unknown-argument rejection, naming it, before SCOM is reached;
  - a connection failure or missing SDK returns an `error` as the other tools do;
  - once connected, a failed count is listed in `unavailable` (FR-007), never reported as an `error` or as zero.
- **FR-009** — The three scripts are `specs/021-get-scom-overview/tests/test-scom-overview-counts.ps1`, `test-scom-overview-lookback.ps1` and `test-scom-overview-range.ps1`. They run through `tests/Invoke-McpTest.ps1` unchanged, decide from structured results only, and save passing summaries under `specs/021-get-scom-overview/tests/results/`. The counts and lookback scripts compute expectations from `tests/fixtures/local/expected-scom-overview.json` and the echoed `since`.

## Success Criteria

- **SC-001** — The counts script (scenario 1) exits 0 in one unattended run against SCOMLAB.
- **SC-002** — The lookback script (scenario 2) exits 0 in one unattended run against SCOMLAB.
- **SC-003** — The range script (scenario 3) exits 0 in one unattended run against SCOMLAB.
- **SC-004** — Record client version, model, effective identity, fixture preparation and first/following call timings in ignored local run output. The retained range script sends `hours = 169`. Use the [supplemental checks](proof.md#supplemental-input-and-zero-count-checks) for the lower bound, fractional input and successful zero counts. Record a zero-count case as unverified when the current fixture has no independently established zero. Other coverage limits include restricted roles, partial or complete count failures, permission denial, an unreachable or slow service, non-UTC servers, larger alert tables, a sub-count above `open`, connection failure and missing SDK.
- **SC-005** — If the build changes code an earlier story uses, such as story 004's count, criteria or cutoff helpers or story 020's open and severity terms in `AlertOperations`, it re-runs every earlier story's scripts with their fixtures brought up, story 020's included (ending story 006's windows after them, as 020's Domain handoff says), as story 011's SC-005 did. If it updates an earlier tool's description, hint or help entry (FR-001), it re-runs that story's scripts. Otherwise the proof says no shared code or earlier description changed.

## Stop condition

Record the verdict once all three scripts have run. Timebox: one working session. The first blocking condition stops the work: the Principle VI amendment has not landed; the lab is unreachable; at recording a role is missing and the fixture cannot build it; no open alert qualifies as the crossing alert, even after an owner change; or the records taken just before and just after the run differ on two runs in a row (SCOM raises alerts on its own). A count that differs from the record's for the echoed `since` fails its check, and the verdict is then `disproved`, not blocked.

## Out of scope

- Flapping alerts, the candidate's [deferred follow-up](../../docs/get-scom-overview-spec.md#overview-flapping-alerts) (Q18).
- Management servers, agents and other infrastructure status (story 020).
- Alert rows, names or IDs; counts by other severities, priority, resolution state, owner, object, class or group; counts scoped to a server or group.
- High priority as critical, and severity-2 alerts raised in the window.
- Closed alerts, and alerts modified or resolved in the window (changed-since counts).
- A `since` timestamp input, fractional hours, a window longer than 168 hours, a window end, local time zones, and the shift-handover summary as a whole (F15).
- The effective identity and a read time in the result.
- A single-snapshot read, an area cache and SDK timeouts.
- Restricted-role proof and data warehouse data.
- An overall health verdict for the management group.

## Decisions

Owner decisions, answered 2026-11-20 in the clarify batch for stories 017–023 and recorded on 2026-11-21 (see [Clarifications](#clarifications)). Decisions 1 to 5 keep the numbers of the provisional builder decisions they replace: the owner confirmed 2, 4 and 5, and changed 1 and 3.

1. **`hours` range** — Owner, 2026-11-20 (X-Q8, settling 021-Q1), changing the provisional `lookbackHours`, 1 to 720: the input is `hours`, whole hours (a JSON integer), default 24, allowed 1 to 168 (7 days), as story 009's `scom_get_timeline` takes it, each with one named definition. Zero stays refused, as drafted, because a window that ends where it starts counts nothing. A longer window adds little: every open alert, whatever its age, is already in `open` (the lab's oldest open alert was raised about 7 days before the probe).
2. **Severity 2** — Owner, 2026-11-20 (021-Q2, with X-Q7 for its name), confirming the provisional pick: severity 2 only (SDK `Error`, the console's Critical); priority is not used, and High priority is not reported. Priority is a separate field, and no open lab alert had High priority (probe). The count is `openError`, story 004's severity name, as story 020 keys its `openAlerts.error`; the drafted `openCritical` is dropped.
3. **Echo** — Owner, 2026-11-20 (021-Q3), changing the provisional `since` and `lookbackHours` only: the result returns the applied `since` (snapped, UTC), `hours` and the management group's name, as story 016 returns it. The name comes from the connection with no SCOM read. The identity is not returned; `scom_test_connection` reports it. The snapped cutoff is the one value a caller cannot reconstruct.
4. **Partial failure** — Owner, 2026-11-20 (021-Q4), confirming the provisional pick: the counts that succeeded are returned; a failed count is left out and named in `unavailable` with its reason, never zero, as story 007 reports parts. When all three fail after connecting, the result is still `scomOverview`, holding only `managementGroup`, `hours`, `since` and `unavailable`, as story 020 treats a failed read once connected. A connection failure is still the `error`.
5. **Count call** — Owner, 2026-11-20 (021-Q5), confirming the provisional pick: SCOM's server-side `GetMonitoringAlertsCount` once per number, with open as `ResolutionState != 255` and the cutoff an invariant-culture UTC literal. It transfers no rows (5–24 ms per count, probe), where one read of the open rows would be consistent but grows with them; so the three counts are not a snapshot, and the description says so.
6. **Tool name** — Owner, 2026-11-20 (X-Q15): the tool is `scom_get_overview`, not the candidate's `scom_get_scom_overview`, which repeated the `scom` prefix. The story's directory and branch keep their names.
7. **Checks** — Owner, 2026-11-20 (X-Q2, settling 021-Q8): the candidate's two checks stay checks 1 and 2, the counts and the crossed cutoff, and this story's named failure, `hours: 169` refused before SCOM is reached, is its own third script (scenario 3). This rests on the Principle VI amendment (Dependencies).
8. **Lab writes** — Owner, 2026-11-20 (X-Q4, settling 021-Q7): the fixture keeps its drafted lab writes where a role is missing at recording: an owner change for the older open alert modified inside the window and for the crossing alert, a new `-Kind Warning` alert set to custom state 160, a `-Kind Critical` alert when no severity-2 alert is open, and an alert raised and closed when no Closed one remains. So a last-modified filter or a missing open term fails a check.
9. **Errors** — Owner, 2026-11-20 (X-Q1): every failure is `{ error }` in the result, as tools 001–013 return it, not story 016's `isError` result with a `code`.
10. **Pointers to other tools** — Owner, 2026-11-20 (X-Q5): the description names only tools installed when the story is built, and if this tool makes an earlier tool's description, hint or help entry stale, the same change updates it and re-runs that story's checks (FR-001, SC-005).
11. **Non-integer input** — Owner, 2026-11-20 (021-R1): FR-008 names no exception for a non-integer `hours`. The original retained checks left the binder's fraction behavior unverified. The review rework verifies structured rejection before binding.
12. **Probe figures** — Owner, 2026-11-20 (020-R2, for all seven specs): the 2026-11-20 probe's timings and lab values are accepted as recorded in this spec, and the build re-records them.

Builder decisions (2026-11-20, specification):

- The counts sit in `counts`, as story 018's do, and as story 019's do after the owner's X-Q12 answer.
- The cutoff is echoed as `since`, story 004's name, so a caller can pass it to `scom_list_recent_alerts` to list the alerts behind `openRaisedSince` (with closed ones too).
- The counts run in a fixed order (open, then the window, then severity 2), so runs are comparable; the order does not make them a snapshot.
- Check 1's record adds two roles the lab already holds, an older open alert last modified inside the window and a Closed severity-2 alert, so a last-modified filter or a severity-2 count without the open term fails check 1.
- The record is a partial read of every retained alert, filtered in memory, not the count call, so each check compares two routes, as the candidate's probe did.
- The open alerts behind `open` are `scom_find_alerts`'s default set, so it is the pointer for listing them; `scom_list_recent_alerts` lists by time raised, closed ones included.

Builder decisions (2026-11-21, recording the clarify answers):

- The management group's name is the member `managementGroup`, as `scom_test_connection` and story 016 name it, read from the connection's `ManagementGroupName`, which is set when the connection is made. Check 1 compares it with the name the recorder's own connection reports.
- The title stays "Get SCOM overview" and the result member `scomOverview`: X-Q15 renamed the tool because its name repeated the `scom` prefix, which neither does.
- The range script makes one call with `hours: 169`, the first value above the maximum, as the drafted check 2 ended with 721.
