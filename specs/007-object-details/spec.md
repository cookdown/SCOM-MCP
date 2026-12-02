# Feature Specification — 007 Explain one object

**Created** 2026-11-18

**Input**: owner's story 007 prompt (2026-11-18): an operator, or the client following up an alert from `scom_get_alert`, gives one monitored object's ID and gets back what the Operations console shows when that object is selected, through a new read-only tool `scom_get_object`. It adds an objects operation area. Builds on stories 003 to 006; story 006 (what's in maintenance now) is proved and merged, and supplies the maintenance window shape. Governed by constitution 1.4.0.

## Goal

An operator gives one monitored object's GUID and gets back who the object is, its health now, whether it is available, its maintenance state and its recent top-level health changes, as the console's object view shows them. **Pass**: for the fixture object the structured result matches the recorded identity, class, host, health, aggregate health, maintenance flag and newest recorded health change, and an ID that is no object returns an error naming that ID. **Fail**: anything else.

## Clarifications

### Session 2026-11-18

- Q: Should health be reported in the console's words or SCOM's SDK names? → A: The console's words: Healthy, Warning, Critical, Not monitored.
- Q: If grooming leaves the fixture object's top-level history empty at run time, what happens? → A: Keep the check strict: history must be non-empty and its newest change must match the recorded time and state; an empty history means refresh the fixture or record a block.
- Q: If one read after the object load fails unexpectedly, does the whole call fail? → A: No. Return the object without that part and list it in `unavailable` with the reason; only a failure before or of the object read is an `error`.

## Domain handoff

- **Expert's starting reference** — The console's object view: select an object in a state view and read its detail pane (display name, path, class, health, maintenance) and its Health Explorer (the top monitor, `Entity Health`, with its four aggregates Availability, Configuration, Performance and Security, and the state change events of the selected monitor). Prototype operations validated against SCOM 2022 on 2026-11-13/14, in `prototype/validated-operations`:
  - C08 ObjectById, ObjectStateLastModified and C37 AvailabilityLastModified: `EntityObjects.GetObject<PartialMonitoringObject>(id, new ObjectQueryOptions())` gives identity, health, when health last changed, availability and the maintenance flag in one load. An unknown or deleted ID throws `ObjectNotFoundException`.
  - C09 ObjectMostDerivedClasses: `GetMostDerivedClasses()` on that object. The object's own least-derived class can be too general (for a Server 2022 agent it is only Windows Computer).
  - C10 HostingParents: the one-level hosting relationship whose target is the object gives its host.
  - C23 ActiveMaintenanceWindow: `GetMaintenanceWindow()` on that object; it throws `ObjectNotFoundException` when there is no current window. Story 006 found it returns only the first window when several overlap ([006 research R3](../006-maintenance-overview/research.md#r3-the-window-read)).
  - C12 MonitorStateTree: `GetStateHierarchy()` returns the stored tree from `System.Health.EntityState` down, in one call.
  - C13 StateChangeHistory: `GetStateChangeEvents()` on one monitor's state for the object, with no time or count filter.

  The builder may investigate these calls, and leaner ones, with `tools/scom/Invoke-ScomPowerShell.ps1` and record a better call in the plan with the evidence.
- **Fixture** — [Object details](../../tests/fixtures/README.md#object-details) (added by this story's plan): the object story 005's monitor alert was raised on, DC01's *Active Directory Domain Controller Server 2016 and above Computer Role*. Its DNS configuration monitor holds it in Warning, it is not in maintenance, and its identity, class, host, health, aggregate health and newest top-level health change (its time generated and new state) are recorded from SCOM, not from the tool. The operational database grooms state changes (7 days by default), so the owner checks the newest change is still retained just before the run; if it is not, the fixture is refreshed or that is the blocking condition.
- **Expected result** — An object whose `displayName`, `path`, most-derived class, `host.displayName`, `health.state`, each aggregate's state, `maintenance.inMaintenance` and the newest `history` entry's time generated and new state equal the recorded values. For a GUID that is no object, an `error` naming the ID.
- **Likely mistake** — *Alert ID for object ID.* Following up an alert, "what is this thing?" means the object in the alert's `source.id`, not the alert's own `id`; passing the alert's ID finds no object. *Times that are not what they sound like.* The availability record's last-modified time is when SCOM last wrote the record (watchers refresh it every minute), not when availability changed; the object record's added time is not when it was first discovered. Neither is returned. *Health words.* SCOM's SDK calls healthy `Success`, critical `Error` and not monitored `Uninitialized`; the tool returns the console's words instead (FR-002). An object in maintenance reads `Not monitored` after about two and a half minutes, which does not mean it is broken. *Maintenance without a window.* The maintenance flag can be set with no current window; that is reported as in maintenance with no window, not as an error or as not in maintenance.

## User Scenarios & Testing

1. **Happy path** — Given the fixture object, when the happy-path script calls `scom_get_object` once with its ID and no `historyLimit`, then the result has no `error`, the returned `id` is the ID asked for, `displayName`, `path`, `host.displayName`, `health.state`, the four aggregate states and `maintenance.inMaintenance` equal the recorded values, `classes` contains the recorded most-derived class name, `health.stateLastModified` is present, and `history.changes` is non-empty, holds at most 10 entries, and its newest entry's `timeGenerated` and `newState` equal the recorded values. An empty history fails the check, and so does any `unavailable` entry.
2. **Named failure path** — Given the ID of story 005's monitor alert, which is an alert and not an object (the likely mistake above), when the not-found script calls `scom_get_object` with it, then the result has a non-empty `error` that contains that GUID, holds no object, and is not an MCP error.

## Functional Requirements

- **FR-001** — The server exposes `scom_get_object`, read-only, idempotent and not open-world, returning structured content. It takes one required input, `objectId`, the monitored object's GUID, and one optional input, `historyLimit` (FR-003), and no other input. Its description says an alert's `source.id` is an object ID and the alert's own `id` is not.
- **FR-002** — When the object exists the result is `{ "object": { "id", "displayName", "name", "path", "fullName", "classes": [ { "id", "name", "displayName" } ], "host": { "id", "displayName" }, "isAvailable", "health": { "state", "stateLastModified", "aggregates": [ { "name", "displayName", "state" } ] }, "maintenance": { "inMaintenance", "window": { "startTime", "scheduledEndTime", "reason", "comments", "user", "lastModified" } }, "history": { "monitor": { "name", "displayName" }, "changes": [ { "timeGenerated", "oldState", "newState" } ], "truncated" }, "unavailable": [ { "part", "reason" } ] } }` (`unavailable` per FR-005).
  - `classes` is the object's most-derived classes, as SCOM names them.
  - `host` is the object that directly hosts it; it is left out for an object hosted by nothing. `path`, `name` and `fullName` are left out when SCOM has none.
  - Health states use the console's words, not SCOM's SDK names or numbers: `Healthy` (SDK `Success`), `Warning`, `Critical` (SDK `Error`) and `Not monitored` (SDK `Uninitialized`). An SDK value outside these four is returned as its number in invariant text, as story 004 does for an unknown severity. This applies to `health.state`, each aggregate's `state`, and each change's `oldState` and `newState`.
  - `health.state` is the object's rolled-up health and `health.stateLastModified` is when it last changed. `stateLastModified` is left out when SCOM has never recorded a change.
  - `health.aggregates` holds the direct children of the object's top monitor (normally Availability, Configuration, Performance and Security), each with its stored state.
  - `maintenance.window` has exactly the shape of a window in story 006's `scom_list_maintenance`, so the client sees one shape for one thing: `reason` is SCOM's name for it, `comments` is left out when empty, and `user` is as SCOM gives it. It is left out when the object is not in maintenance and when the flag is set but SCOM returns no current window. When several windows overlap, SCOM returns only the first, as in story 006.
  - All times follow story 004: UTC ISO 8601 with `Z`.
- **FR-003** — `history` covers the object's top monitor (`System.Health.EntityState`). `changes` holds that monitor's retained state changes on the object, newest first by time generated, at most `historyLimit` of them. `truncated` is `true` exactly when SCOM holds more than were returned. An object with no retained changes gives an empty list.
  - History cap (owner's values, product policy, not a verified technical limit): when `historyLimit` is omitted, the **default is 10** changes. A caller may pass `historyLimit` from **1 to 50** for one call. The default and the maximum each have one named definition in the owning code, used wherever they are enforced or described (validation, error message and tool description).
  - SCOM returns every retained change in one fetch with no filter, so the cap limits what is returned, not what is fetched.
- **FR-004** — Beyond the object itself, a call reads at most its most-derived classes, its host, its current maintenance window, its stored state tree and its top monitor's state changes. It reads no properties, discovery sources, change history, relationships other than hosting, alerts or data warehouse data. Classes and monitors are configuration and may be cached per connection if the plan records the need; nothing about the object's state is cached.
- **FR-005** — A GUID that is no object returns `{ "error": "No object has ID <id>." }`. An `objectId` that is not a well-formed GUID, or a `historyLimit` outside 1 to 50, returns an `error` that says what is allowed, without reaching SCOM. A failure before the object is read (connection, missing SDK) or of the object read itself returns an `error` as `scom_get_alert` does. None is an MCP error.
  - Once the object is read, an unexpected failure of one later read does not fail the call. The object is returned without that part, and `object.unavailable` lists it as `{ "part", "reason" }`, where `part` is one of `classes`, `host`, `maintenanceWindow`, `aggregates` or `history`, and `reason` is the failure's message (SCOM text, returned as data). `unavailable` is left out when every read succeeded.
  - Expected outcomes are not failures and never appear in `unavailable`: an object hosted by nothing (no `host`), no current maintenance window (no `window`), and no retained changes (an empty `history.changes`).
- **FR-006** — Object names, paths, maintenance comments and monitor names are SCOM data: they appear only as result values, never in the tool's title or description. The tool reaches SCOM only through `UseManagementGroup` and materialises the result inside the callback.
- **FR-007** — The two scripts are committed as `specs/007-object-details/tests/test-object-details-happy.ps1` and `test-object-details-not-found.ps1`, run through `tests/Invoke-McpTest.ps1` unchanged, decide from structured results only, and read fixture values from `tests/fixtures/local/expected-object-details.json`. A passing run writes its redacted summary under `specs/007-object-details/tests/results/`.

## Success Criteria

- **SC-001** — The happy-path script (scenario 1) exits 0 in one unattended run against the lab.
- **SC-002** — The not-found script (scenario 2) exits 0 in one unattended run against the lab.
- **SC-003** — The proof identifies the scripts to regenerate results, states the model, the Claude Code version, the effective identity, the SDK reads chosen and how long the fixture call took, states the outcome of re-running story 005's and story 006's scripts, and marks as unverified: an object in maintenance (with and without a window, and with overlapping windows), an object hosted by nothing, an object with more retained changes than the cap, an object with no retained changes, an explicit `historyLimit`, a `historyLimit` outside 1 to 50, a malformed `objectId`, a later read failing and being listed in `unavailable`, a management server not at UTC+0, and the connection and missing-SDK failures (story 003's verified result covers that path).

## Stop condition

The verdict (`proved`, `disproved` or `blocked`) is recorded once both scripts have run. Timebox: half a day. The first blocking condition stops the work for a scope decision; likely ones are the fixture object no longer being unhealthy or having no retained top-level change, account B being unable to read objects, state or maintenance, the stored state tree not including the four aggregates, or the call taking longer than the client allows.

## Out of scope

- Looking an object up by name, or by anything other than its GUID; listing or searching objects.
- The full health tree below the aggregates, state changes of any monitor other than the top one, and health at a past time.
- Class properties and their values, discovery sources, the object's change history (prototype C48), and record timestamps (added, last modified).
- Relationships other than the direct host: the full hosting chain, groups, containers, children, health service and watcher relationships.
- Alerts on the object, events, performance data, tasks, diagnostics, recoveries and knowledge.
- Maintenance history and schedules; any write, including starting or ending maintenance and resetting health.
- Data warehouse history; the availability record's last-modified time.
- Changes to what `scom_get_alert`, the other alert tools, `scom_list_maintenance` or the test harness return. Only the private helpers they share move (plan).
- Restricted-role identities and clients other than Claude Code.

## Decisions

- 2026-11-18 (owner): the tool is the console's object view in one call (identity, health, availability, maintenance, recent top-level history), not separate tools per console pane.
- 2026-11-18 (owner): lookup is by object GUID only. The input is named `objectId`, so it is not mistaken for an alert's `id`.
- 2026-11-18 (owner): out of scope as listed: full health tree, properties, discovery sources, change history, alerts on the object, parents beyond the host, data warehouse history and lookup by name.
- 2026-11-18 (builder): the not-found check uses story 005's monitor alert ID, so the named failure is the likely mistake rather than a random GUID.
- 2026-11-18 (owner): the history cap ships at 10 changes, with an optional `historyLimit` from 1 to 50 per call.
- 2026-11-18 (owner): the happy path reads one unhealthy object that is not in maintenance. Reading a real maintenance window is left unverified (SC-003).
- 2026-11-18 (owner): story 007 is aligned with story 006. The maintenance window reuses story 006's type and shape. The UTC time rule, which story 006 kept private and deferred extracting, is extracted in this story for the alert, maintenance and object areas, and story 005's and story 006's scripts are re-run.
