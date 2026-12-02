# Feature Specification — 010 Update one alert

**Created** 2026-11-19

**Input**: the owner's request of 2026-11-19 and the proposal `alert-tool-update-alert.md`. The proposal's evidence is now in [research R13](research.md#r13-evidence-carried-from-the-proposal), and the proposal was deleted with the plan. A new tool, `scom_update_alert`, changes the properties held on one alert: a comment, the resolution state (closing included), the owner, the ticket ID and custom fields 1 to 10. It is the server's first tool that changes SCOM. It builds on stories 003, 005 and 007, all proved and merged. Governed by constitution 1.5.0. Specified while story 009 had no verdict, at the owner's request. Story 009 has since been proved, so that departure from Principle IV is closed (see [Decisions](#decisions)).

## Goal

An operator gives one alert's GUID and any of a comment, a resolution state (Closed included), an owner, a ticket ID and custom fields 1 to 10. SCOM stores exactly those changes under the connection's identity, and the tool reports what SCOM now holds. **Pass**: the fixture rule alert, closed in one call with a comment, an owner, a ticket ID and a custom field, comes back with those values as stored and with that comment as its newest history entry, written by the connection's identity; and a resolution state code that is not in the catalogue returns an error naming the code, with nothing written. **Fail**: anything else.

## Clarifications

### Session 2026-11-19 (the owner's answers in the proposal)

- Q: Is `owner` included, and how is it emptied? → A: Yes, as free text, emptied through `clear`.
- Q: How is a field emptied? → A: Through an explicit `clear` list. An empty string is refused.
- Q: What happens before closing an alert raised by a monitor? → A: The tool always asks first and shows the monitor's current health. With confirmation given, SCOM decides.
- Q: How is a write confirmed in general? → A: Through Claude Code's normal per-tool permission prompt, with a description that says the tool changes SCOM.
- Q: Do alerts a connector owns get special handling? → A: No.
- Q: What does a refused close return when the call also changed other fields? → A: The error only, telling the user to check the alert with `scom_get_alert`.
- Q: Is a comment required? → A: No, but it is recommended. The description asks the client to include one with every change. No default text is written.
- Q: How is the resolution state given? → A: As a code only, looked up with `scom_list_resolution_states`.
- Q: What does a call return when every value already matches? → A: `changed: []`, with nothing written, when there is also no comment. A call with no inputs to change is an error.
- Q: Which failure check is kept? → A: An unknown resolution state code. SCOM's refusal and the confirmation question each get one development run.

### Session 2026-11-19 (the owner's answers to the three questions the spec raised)

- Q: When a resolution state code isn't in the cached catalogue, does the tool refuse straight away or read the catalogue again first? → A: It reads the catalogue once more, and refuses if the code is still missing. The catalogue is cached for the life of the connection, so otherwise a state added after the first read would be refused until a reconnect.
- Q: The happy path writes `ticketId`, though no ticket write has ever run live. Does it stay? → A: Yes. The ticket ID not being stored as sent is a blocking condition.
- Q: Which object carries the fixture alerts? → A: A new object for each run, inserted through the fixture connector under a story name with a random suffix, and removed at the end, which removes its alerts. The shared `Cookdown.Lab.Fixtures.*` objects are left alone. (Replaced in the clarify round below.)

### Session 2026-11-19 (clarify round, with what story 009 taught)

- Q: Should the fixture alerts sit on a new object for each run, or on one story-010 object created once and kept? → A: One story-010 object, kept. Story 009's alerts on an object that already existed appeared about 24 seconds after their events, while the proposal notes that a first alert on a newly inserted object took 4 to 11 minutes. Each run raises fresh alerts and ends with event 9100.
- Q: When SCOM rejects the write because the alert changed in between, should the tool reload and retry once, as the console does? → A: Yes, once. A second rejection returns the error.
- Q: When the second catalogue read finds a state the cached copy lacks, should it replace the shared cached copy? → A: No. The fresh read serves this check only. The operations base class gains a cache-dirty flag, which this check sets, and which any other code sets when it finds a cache may be out of date but doesn't refresh it.
- Q: Should the description tell the client to show the user the exact comment text before sending it? → A: Yes. A comment can't be edited or removed once it is in the alert's history.
- Q: Besides story 010's own check, which existing code that finds a state missing from the cached catalogue sets the cache-dirty flag in this story? → A: All three places: story 004's and story 005's lookups in `AlertOperations`, and story 009's in `TimelineAlerts`. The build re-runs every earlier story's scripts, bringing up their fixtures first, story 009's included.
- Q: Does anything read the cache-dirty flag in this story? → A: No. A later cache story acts on it, and the plan records the unread flag as a Principle V exception at the owner's request.

## Domain handoff

- **Expert's starting reference** — The Operations console's Alert Properties dialog:
  - General holds the owner, resolution state and ticket ID, Custom Fields holds fields 1 to 10, and History has a comment box.
  - The Actions pane has Set Resolution State and Close Alert.
  - PowerShell has `Set-SCOMAlert`.

  Prototype operations validated against SCOM 2022 on 2026-11-13 to 15, in `prototype/validated-operations`:
  - **C21 UpdateAlert**: a fresh full read with `OperationalData.GetMonitoringAlerts(new MonitoringAlertCriteria("Id = '<guid>'"), null)`, using story 005's `IdEquals` criterion. Then set only the properties that change, call `MonitoringAlert.Update(comment)` once, and read the alert and its history again.
    - `Update` sends the whole alert and copies back only `LastModified`, so the tool reads again rather than trusting its local copy.
    - The connector overload `Update(string, MonitoringConnector)` is never used.
  - **C30 AlertHistory**: `GetMonitoringAlertHistory()`. Each row carries `TimeModified`, `ModifiedBy` and `Comments`, and the fields as they stood after that change. Take the row IDs before writing and find the new row by ID afterwards. Sort the rows, because their order is not guaranteed.
  - **C02 ResolutionStateCatalogue**: story 003's catalogue, through `IAlertOperations.GetResolutionStates()`.
  - **D07 AlertMonitorResetSetting**: the management group's reset-on-close setting, `AlertMonitorReset`. It read `false` in a read-only lab check on 2026-11-19.
  - `GetMonitoringAlert(Guid)` and `MonitoringAlert.Refresh()` go through an SDK cache keyed on the alert ID, and `Refresh()` also discards unsaved changes. Neither is used.

  The builder may investigate these calls, and leaner ones, with `tools/scom/Invoke-ScomPowerShell.ps1`, and record a better call in the plan with the evidence.
- **Fixture** — [Alert update](../../tests/fixtures/README.md#alert-update), added by this story's plan.
  - **The alerts**: the story's own alerts, raised fresh for each run.
    - A **rule alert**, from SDK event 9001, with a new message each run, because rule alerts are suppressed by message.
    - A **monitor alert**, from SDK event 9101, which makes `Cookdown.Lab.Fixtures.Monitor.SdkEventHealth` Critical. The monitor stays Critical for the development checks. Event 9100 makes it Healthy again, which auto-resolves the alert.
    - On an object that already exists, story 009 saw a rule alert about 24 seconds after its event, and a health change about 23 seconds after its event (story 009 research R16, check L5).
  - **The lab write**: inserting the object and raising the alerts are lab writes under story 006's rules. They are done by a hand-run script with an explicit switch allowing them, never by a build or test script. `tests/fixtures/lab/scripts/Send-LabFixtureEvent.ps1` already sends events 9001, 9100 and 9101.
  - **The object**: one story-010 object of the `Cookdown.Lab.Fixtures` workbench class, inserted once through the fixture connector and kept.
    - Each run raises fresh alerts on it, and ends by sending event 9100 so the monitor is Healthy again.
    - Closed alerts and their history rows groom away after about 7 days.
    - The plan's fixture script inserts the object when it is missing, because `Add-LabFixtureObjects.ps1` inserts only the shared objects. The plan also adds the object to `tests/fixtures/lab/README.md`.
    - The shared `Cookdown.Lab.Fixtures.*` objects are left alone.
  - **The record**: the script records both alert IDs, and a resolution state code that is absent from the catalogue, in `tests/fixtures/local/expected-update-alert.json`. Each value is read from SCOM, not from the tool.
  - **Rules**: no other story's scripts run while the fixture is up. Nothing writes to the shared fixture alerts, or to the alerts stories 004, 005, 007 and 009 use. Story 009's are on `Cookdown.Lab.Fixtures.Computer01`.
- **Expected result** —
  - **Happy path**:
    - the stored values of what was set;
    - the resolution state with its catalogue name (255, Closed);
    - `lastModifiedBy` and `resolvedBy` equal to the connection's identity;
    - `timeResolved` present;
    - `changed` naming the four fields;
    - `historyEntry` carrying the comment, written by the identity.
  - **Failure**: an `error` naming the unknown code and pointing to `scom_list_resolution_states`, with nothing written.
- **Likely mistake**:
  - *Acknowledge is not close.* "Acknowledge it" means state 249, Acknowledged. It is not 255, Closed, and it is not the connector call `AcknowledgeMonitoringAlerts`.
  - *Resolve is ambiguous.* "Resolve it" may mean 254, Resolved, or 255, Closed. The SDK's own enum calls 255 "Resolved", so words are mapped through the catalogue, never the enum.
  - *Closing doesn't fix the monitor.* For a monitor's alert, "close it, it's been dealt with" usually means "make it go away until the problem comes back".
    - Since SCOM 2019, the close is refused while the monitor is unhealthy. On SCOM 2016, it leaves the monitor stuck without alerting.
    - Resetting the monitor's health usually closes the alert by itself.
    - So the tool asks before it closes a monitor's alert.
  - *Assign it to me.* The server doesn't know who "me" is. The client asks for the user's name, or already knows it, and passes it as `owner`. The connection's account would wrongly name the server as the owner. SCOM never checks the field.
  - *An empty value is not a clear.* "Clear the ticket" means `clear: ["ticketId"]`. Leaving `ticketId` out, or sending it empty, doesn't clear it. "Unassign it" means `clear: ["owner"]`.
  - *Custom fields are numbered.* "Set custom field 3" means `customField3`.
  - *One call, one row.* "Add a note and close it" is one call with `comment` and `resolutionState: 255`, and it writes one history row.
  - *The request is not the result.* "Did the close go through?" is answered from the read-back, not from what was asked.
  - *Some things SCOM won't change.* Editing an earlier note, or the description, priority or severity, is declined, because SCOM doesn't allow it.
  - *Any change moves the last-modified time*, so the alert jumps to the top of anything ordered by last change.

## User Scenarios & Testing

1. **Happy path** — Given the fixture rule alert, raised fresh for the run, when the happy-path script calls `scom_update_alert` once with:
   - its `alertId`;
   - `resolutionState` 255;
   - `comment` "Cookdown update-alert test <run id>";
   - `owner` "Cookdown test <run id>";
   - `ticketId` "UA-<run id>";
   - `customField1` "<run id>";

   then the result has no `error` and no `confirmationNeeded`, and:
   - `changed` holds exactly `resolutionState`, `owner`, `ticketId` and `customField1`;
   - `alert.resolutionState` has code 255 and the catalogue's name for it, Closed in the lab;
   - `alert.owner`, `alert.ticketId` and `alert.customField1` equal the request;
   - `alert.timeResolved` is present;
   - `historyEntry.comments` equals the comment;
   - `alert.lastModifiedBy`, `alert.resolvedBy` and `historyEntry.modifiedBy` equal the test profile's `SCOM_USERNAME`, compared without regard to case, as story 001's connection test compares it.
2. **Named failure path** — Given the fixture rule alert and the recorded resolution state code that is not in the lab's catalogue, checked absent when the fixture is set up, when the failure script calls `scom_update_alert` with that `resolutionState`, then:
   - the result has a non-empty `error` that contains the code and names `scom_list_resolution_states`;
   - it holds no `alert`;
   - it is not an MCP error.

## Functional Requirements

- **FR-001** — The server exposes `scom_update_alert`, titled "Update an alert", returning structured content.
  - Its annotations are `ReadOnly = false`, `Destructive = true` (it overwrites values and can close), `Idempotent = false` (each comment adds a history row) and `OpenWorld = false`.
  - Its description is fixed text with no SCOM text in it. It says:
    - the tool changes SCOM, and a `comment` is recommended with every change, so the alert's history explains it;
    - a comment is permanent once it is in the alert's history, so the client shows the user the exact comment text and gets their approval before sending it;
    - omitted inputs are unchanged, and `clear` empties a field;
    - `owner` is free text that SCOM doesn't check, so "assign to me" needs the user's own name;
    - resolution state codes come from `scom_list_resolution_states`, with 255 closing and 0 reopening;
    - closing an alert raised by a monitor needs `confirmMonitorClose: true`, set only after the user confirms they want a close rather than a health reset;
    - SCOM refuses that close while the monitor is unhealthy (since SCOM 2019);
    - SCOM records the change under the server's SCOM account.
- **FR-002** — Inputs:

  | Input | Required | Rule |
  |---|---|---|
  | `alertId` | yes | The alert's GUID. |
  | `comment` | no | 1 to 2,000 characters (UTF-16 units), with at least one that isn't whitespace. When omitted, no comment and no default text is written. |
  | `resolutionState` | no | An integer from 0 to 255 that is in the resolution-state catalogue (FR-004). |
  | `owner` | no | 1 to 255 characters of free text. |
  | `ticketId` | no | 1 to 150 characters. |
  | `customField1` to `customField10` | no | 1 to 255 characters each. |
  | `clear` | no | A list of the fields to empty, from `owner`, `ticketId` and `customField1` to `customField10`. |
  | `confirmMonitorClose` | no | `true` only after the user has confirmed they want to close an alert raised by a monitor, rather than reset the monitor's health. Default `false`. Ignored for rule alerts, and for anything other than a close. |

  - An omitted input is unchanged.
  - A field can't be both set and cleared in one call.
  - An empty string in a value input is refused with an error that points to `clear`.
  - The text limits are SCOM's, not product policy.
    - Only the comment limit has run live: 2,001 characters made `Update` throw before sending.
    - The owner, ticket and custom-field limits come from the SDK's setters. The plan re-checks them on the 2022 SDK.
    - Each limit has one named definition in the owning code, used wherever it is enforced or described.
    - Text over a limit is refused, never truncated.
- **FR-003** — The result holds exactly one of `alert`, `confirmationNeeded` or `error`. Null members are left out.
  - `alert` is `{ "id", "name", "resolutionState": { "code", "name" }, "owner", "ticketId", "customField1" … "customField10", "lastModified", "lastModifiedBy", "timeResolved", "resolvedBy" }`, read back from SCOM after the write (FR-006).
    - `resolutionState.name` is left out when the code is not in the catalogue.
    - Empty fields are left out.
    - `timeResolved` and `resolvedBy` appear on closed alerts only.
  - Beside `alert`:
    - `changed` lists the fields this call changed, and is `[]` when every value already matched.
    - `historyEntry` is `{ "timeModified", "modifiedBy", "comments" }`, the history row this call wrote, found by row ID. `comments` is left out when the call had no comment. `historyEntry` is left out when the call wrote nothing.
  - `confirmationNeeded` is `{ "reason": "monitorAlertClose", "alertId", "monitor": { "id", "displayName" }, "monitorState", "message" }` (FR-005).
- **FR-004** — Order of work. A step that refuses writes nothing.
  1. **Check the inputs, without reaching SCOM**:
     - `alertId` is a GUID;
     - at least one change is given, and a comment alone counts; otherwise the error says there is nothing to update;
     - each text is within its limit and not empty;
     - no field is both set and cleared.
  2. **Check `resolutionState` against story 003's catalogue.** A code that isn't there returns an error naming it and pointing to `scom_list_resolution_states`.
     - SCOM itself stores an unknown code without complaint (the prototype stored 37), so this check is the only guard.
     - The catalogue is cached for the life of the connection. On a miss, the tool reads it once more before refusing, so a state added after the first read is accepted.
     - That fresh read serves this call only, and the cached copy is unchanged. When the fresh read holds a code the cached copy lacks, the tool marks the alerts area's cache dirty (FR-010).
  3. **Load the alert fresh.** When none is found, return "No alert has ID <guid>."
  4. **Compare each requested value with the stored one.** When nothing differs and there is no comment, return the stored values with `changed: []` and don't call `Update`. SCOM writes a history row and moves `LastModified` on every `Update`, even an empty one.
  5. **Confirm a monitor close** (FR-005).
  6. **Take the history row IDs.**
  7. **Write.** Set only the values that differ, then call `Update(comment)` once, with `null` when there is no comment. Clearing a field writes `""`. If SCOM rejects the write because the alert changed after step 3, go back to step 3 once (FR-007).
  8. **Read back** the stored values and the new history row, and return them.
- **FR-005** — Closing an alert raised by a monitor:
  - When the change includes closing (255) an alert raised by a monitor, and `confirmMonitorClose` is not `true`, the tool writes nothing and returns `confirmationNeeded`. It asks on every such close, whatever the monitor's health.
  - `monitor` names the monitor from story 005's read.
  - `monitorState` is the monitor's stored health on the alert's object, in story 007's words: Healthy, Warning, Critical or Not monitored.
    - It is read only when the question is about to be asked.
    - If that read fails, the tool still asks and leaves `monitorState` out.
  - `message` is fixed text written by this server. It says:
    - closing doesn't change the monitor's health;
    - SCOM 2019 and later refuse the close while the monitor is unhealthy, unless the 2022 or 2025 reset-on-close setting is on;
    - resetting the monitor's health usually closes the alert by itself, when the monitor auto-resolves;
    - this server has no reset tool, so a reset is done in the Operations console (Health Explorer, Reset Health) or on the web console's Alert Closure Failure dashboard;
    - to close the alert anyway, call again with `confirmMonitorClose: true`.
  - Closing an alert that is already closed is no change, so it never asks.
  - Rule alerts, reopening, and requests that don't change the state are never gated.
  - With confirmation, the tool sends the close and SCOM decides.
- **FR-006** — The read-back:
  - The stored values come from a fresh read after the write, never from the tool's local copy.
  - Times go through story 007's time rule (`AsScomUtc`) and are returned as UTC ISO 8601 with `Z`. Story 009's lab check L5 confirmed that SCOM returns its times as UTC ticks with `Kind` `Unspecified`.
  - Identities are returned as SCOM wrote them, including the domain casing supplied by SCOM.
- **FR-007** — Errors. None is an MCP error.

  | Condition | SCOM signal | The `error` says |
  |---|---|---|
  | A malformed `alertId`, another bad input, or nothing to update | none: checked first | what is allowed |
  | An unknown resolution state code | none: checked first | the code, and to use `scom_list_resolution_states` |
  | No such alert, or the alert groomed between the load and the write | no row; `ObjectNotFoundException` | "No alert has ID <guid>." |
  | A close refused because the monitor is unhealthy | `AlertMonitorUnhealthyException` | SCOM refused to close the alert because the monitor that raised it is still unhealthy. Reset its health or fix the problem. SCOM recorded the attempt, and the comment was not stored. Check the alert with `scom_get_alert` |
  | Someone changed the alert between the load and the write, on the retry too | `ConcurrentUpdateException`, twice | the alert changed while it was being updated, and nothing from this call was stored. Read it again and retry |
  | The account may not update alerts | `UnauthorizedAccessEnterpriseManagementException` | the server's SCOM account isn't allowed to update alerts, and needs the Operator role or higher |
  | A timeout or any other failure during `Update` | any exception | the exception's message, as today's tools do |

  - After a first `ConcurrentUpdateException`, the tool reloads the alert and runs steps 3 to 8 once more, as the console does. SCOM stores nothing from a rejected write, so this can't write twice. The retry repeats the comparison and the monitor-close confirmation.
  - The tool retries nothing else, because any other failed write may have landed.
  - A refused close returns the error only, even when the call also changed other fields. Whether SCOM kept those changes is unknown.
  - A failure before the alert is read, such as the connection or a missing SDK, returns an `error` as `scom_get_alert` does.
- **FR-008** — What one call touches:
  - It makes at most two `Update` calls, both on one alert, and the second only after SCOM rejected the first as a concurrent change.
  - It reads the catalogue, the alert and its history, and, for an unconfirmed monitor close, the monitor's state.
  - It never sets `TfsWorkItemId`, `TfsWorkItemOwner` or `ConnectorId`. It treats an alert a connector owns like any other.
  - Nothing about the alert or its state is cached.
  - Text the client passes is written as given. SCOM text read back is returned as data only.
  - The tool reaches SCOM only through `UseManagementGroup` and materialises the result inside the callback.
- **FR-009** — The two scripts are committed as `specs/010-update-alert/tests/test-update-alert-happy.ps1` and `test-update-alert-unknown-state.ps1`. They:
  - run through `tests/Invoke-McpTest.ps1` unchanged, which allows only the named tool and runs without permission prompts;
  - decide from structured results only;
  - read fixture values from `tests/fixtures/local/expected-update-alert.json`;
  - take the expected identity from the test profile's `SCOM_USERNAME`, as story 001's connection test does.

  A passing run writes its redacted summary under `specs/010-update-alert/tests/results/`.
- **FR-010** — A cache-dirty flag on the operations base class, `BaseManagementGroupOperation` (owner, 2026-11-19):
  - Each operations area's cache gets a flag saying it may be out of date.
  - Code that finds a cached copy may be out of date, but doesn't refresh it, sets the flag on the area that owns the cache.
  - `ClearCache()` clears the flag along with the cache.
  - In this story, the resolution-state check (FR-004 step 2) sets the flag on the alerts area when its fresh read holds a code the cached copy lacks.
  - The three existing places that find a resolution state code missing from the cached catalogue set the flag on the alerts area too:
    - story 004's recent alerts and story 005's alert read, in `AlertOperations`;
    - story 009's alerts source, in `TimelineAlerts`.

    None of them changes what its tool returns.
  - Nothing reads the flag in this story. A later cache story acts on it. The plan records the unread flag as a Principle V exception, at the owner's request.

## Success Criteria

- **SC-001** — The happy-path script (scenario 1) exits 0 in one unattended run against the lab.
- **SC-002** — The unknown-state script (scenario 2) exits 0 in one unattended run against the lab.
- **SC-003** — Two development checks are run once each on the fixture monitor alert, with its monitor kept Critical, and their results go in the proof:
  - **Unconfirmed close**: `resolutionState` 255 without `confirmMonitorClose` returns `confirmationNeeded`, naming the monitor with `monitorState` Critical, and adds no history row.
  - **Confirmed close**: the same call with `confirmMonitorClose: true` returns the error saying SCOM refused because the monitor is still unhealthy. The proof notes SCOM's own history row as an expected side effect.
- **SC-004** — The proof identifies the scripts to regenerate results and the two development-check outcomes. It states the model, the Claude Code version, the effective identity, the SDK calls chosen and how long each call took. It marks these as unverified:
  - custom fields 2 to 10, and the limits, clearing and Unicode of the ticket and custom fields;
  - `clear`;
  - reopening, and any state other than 0 and 255;
  - a comment-only call, and the all-match `changed: []` path;
  - closing a monitor's alert after the monitor recovers, with the reset-on-close setting on, or together with other changes;
  - a concurrent change, and the one retry after it;
  - restricted roles, and an alert a connector owns;
  - a management server not at UTC+0, the SDK cache switched on, and histories over 1,000 rows;
  - a resolution state added after the first catalogue read, which the second read should accept, marking the alerts area's cache dirty, and the same flag set by stories 004, 005 and 009's lookups when they meet such a state;
  - malformed and over-limit inputs;
  - the connection failure, which story 003's verified result covers;
  - the missing-SDK failure, which story 003's proof also leaves unverified.
- **SC-005** — This story changes the operations base class and the catalogue lookups of stories 004, 005 and 009. So the build re-runs every earlier story's scripts, stories 001 to 009, bringing up each story's fixture first where it needs one, story 009's included. The proof states each re-run's outcome and identifies the scripts to regenerate results.

## Stop condition

The verdict (`proved`, `disproved` or `blocked`) is recorded once both scripts, both development checks and the re-runs of earlier stories' scripts have run. Timebox: one working day for the story's own work. The re-runs, and bringing up earlier stories' fixtures, may take longer (owner, 2026-11-19). The first blocking condition stops the work for a scope decision. Likely ones:
- the lab can't produce both fixture alerts (the monitor alert is needed for the development checks);
- in the confirmed-close check, SCOM accepts the close of the unhealthy monitor's alert, which means the reset-on-close setting or the version differs from what is recorded;
- the server's account isn't allowed to update alerts;
- the ticket ID is not stored as sent. No ticket write has run live, and the happy path writes one;
- Claude Code refuses to run the write tool unattended through the harness's `--allowedTools` route;
- an earlier story's script fails on its re-run, or its fixture can't be brought up;
- the call takes longer than the client allows.

## Out of scope

- Resolving "me" to the person in chat. `owner` is whatever name the client passes.
- TFS fields and connector forwarding (`ConnectorId`), and any special handling of alerts a connector owns.
- Fields callers can't set: severity, priority, name, description and context.
- Monitor health: resetting or recalculating it, including a reset made to let a close succeed.
- Several alerts in one call (`UpdateMonitoringAlerts`).
- A guard against changes since the operator last read the alert, such as an `expectedLastModified` input.
- Reading older history rows, and editing or removing a comment.
- Creating, renaming or deleting resolution states.
- Undo, and retrying after an unknown outcome.
- A forced prompt on every call (`requiresUserInteraction`), MCP elicitation, or a preview-then-apply step.
- Restricted-role identities, and clients other than Claude Code.

## Decisions

- 2026-11-19 (owner): one story covers comments, resolution state (closing included), owner, ticket ID and custom fields, on one alert per call.
- 2026-11-19 (owner): before closing a monitor's alert, the tool asks every time and shows the monitor's health. With confirmation, SCOM decides. The tool never resets health.
- 2026-11-19 (owner): writes are confirmed through Claude Code's per-tool permission prompt. The tests' `--allowedTools` route keeps working.
- 2026-11-19 (owner): the ten answers in the proposal's "Decided by the owner" section, recorded under Clarifications.
- 2026-11-19 (builder): the ID input is `alertId`, as in story 009, rather than story 005's `id`, so it reads plainly beside the other inputs.
- 2026-11-19 (owner, answering the three questions the spec raised):
  - on a resolution state code missing from the cached catalogue, the tool reads the catalogue once more before refusing;
  - the happy path keeps `ticketId`, and the ticket ID not being stored as sent is a blocking condition;
  - the fixture alerts sit on a new object for each run, removed at the end. The clarify round replaced this with one kept story-010 object.
- 2026-11-19 (owner): the spec's clarify round waited until story 009 was proved, so it could use what 009's build taught. It ran the same day.
- 2026-11-19 (owner, clarify round):
  - the fixture alerts sit on one story-010 object, inserted once and kept;
  - after a rejection for a concurrent change, the tool reloads and retries once;
  - the catalogue's fresh read serves the check only, and a cache-dirty flag on the operations base class records that the cached copy is out of date (FR-010);
  - the existing catalogue lookups of stories 004, 005 and 009 set the flag too, and nothing reads it yet, which is a Principle V exception at the owner's request;
  - the build re-runs every earlier story's scripts, bringing up their fixtures first;
  - the description asks the client to get the user's approval of the exact comment text.

  This round comes after the three questions the draft raised, so it goes beyond Principle III's one round, at the owner's request, as stories 008 and 009 recorded theirs.
- 2026-11-19 (owner, before the outline pass): each root proposal is deleted once its story's plan holds its evidence. This story's plan moved it into research R13 and deleted `alert-tool-update-alert.md`.
- 2026-11-19 (builder, from story 009):
  - the happy path takes the expected identity from the profile's `SCOM_USERNAME`, as story 001's test does;
  - story 009's fixture alerts join those this story never writes to;
  - a stop condition covers Claude Code refusing to run the write tool unattended;
  - a comment alone counts as a change.
- Left to planning:
  - the cache-dirty flag's members, and how code outside an area marks that area's cache;
  - the order of the re-runs and of bringing up their fixtures. Story 006's maintenance windows and story 009's fixture are lab writes, and no other story's scripts run while they are up;
  - re-check the owner, ticket and custom-field limits on the 2022 SDK;
  - choose the monitor-state read: prototype C13 `GetStateForObjects`, `PartialMonitoringObject.GetMonitoringStates`, or story 007's `GetStateHierarchy`;
  - pick and record the absent resolution state code;
  - write the fixture script and the fixed `message` text;
  - keep a single `Update` call site, as the prototype's IL test did.
