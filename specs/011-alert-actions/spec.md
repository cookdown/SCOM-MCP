# Feature Specification — 011 List the actions for an alert

**Created** 2026-11-19

**Input**: the owner's request of 2026-11-19 and the proposal `alert-tool-get-alert-actions.md`. The proposal's evidence is now in [research R12](research.md#r12-evidence-carried-from-the-proposal), and the proposal was deleted with the plan.
- A new read-only tool, `scom_get_alert_actions`, lists what an operator can do next about one alert.
- It builds on stories 003, 005, 007, 008 and 010, all proved and merged. Story 010's `scom_update_alert` is the update option, and stories 008 and 010 share code with this story (see [Decisions](#decisions)).
- It replaces the story's outline, whose facts are now here.
- Governed by constitution 1.5.0.
- Specified while story 010 had no verdict, at the owner's request. Story 010 has since been proved, so that departure from Principle IV is closed (see [Decisions](#decisions)).

## Goal

An operator gives one alert's GUID and gets back what they can do about it next, each with how to carry it out:
- update the alert, with `scom_update_alert`;
- run one of the agent tasks for the alert's object;
- for an alert raised by a monitor, run that monitor's diagnostics or recoveries, or reset or recalculate its health.

**Pass**: for the fixture monitor alert, one call returns:
- the fixture task, and none of the three hidden built-in health tasks;
- the fixture diagnostic and both recoveries, with their recorded flags;
- reset and recalculate as available, with the monitor's recorded current state;
- the update option, naming `scom_update_alert`;

with no list cut short. A GUID that is no alert returns an error naming it.

**Fail**: anything else.

## Clarifications

### Session 2026-11-19 (the owner's answers in the proposal)

- Q: Which tasks are listed? → A: Those for the alert's own object only, as the console's Tasks pane shows them. No tasks of the host computer or of other objects.
- Q: How does each action say how to carry it out? → A: Each action kind carries `runWith`: the server tool that does it, or `console` with a fixed `consoleHint` while no tool exists. Today only the update option names a tool, `scom_update_alert`.
- Q: Are the built-in health tasks listed? → A: No. The console hides `System.Health.GetMonitorState`, `System.Health.ResetState` and `System.Health.TriggerState`, so the list hides them too.
- Q: Does the update option give current values? → A: No. It is static: it names `scom_update_alert` and its fields.
- Q: Are disabled tasks listed? → A: Yes, flagged `enabled: false`.
- Q: How long can each list be? → A: 50 rows by default, and up to 200 through `limit`. A list that is cut says `truncated: true` and gives its `total`.
- Q: Are parameters listed? → A: No.
- Q: When is reset available? → A: By the console's rule: SCOM holds a stored state for the monitor on the object, and it isn't Not monitored.
- Q: Are the diagnostics and recoveries that fit the current state marked? → A: No. The client compares `executeOnState` with `reset.currentState`.
- Q: When is recalculate offered? → A: When the monitor is a unit monitor, its type declares on-demand detection, and reset's rule holds.
- Q: What is the fixture? → A: One full fixture alert whose single call proves everything, from this repo's copy of the prototype's Q09 pack, with a harmless task and on-demand detection added.

### Session 2026-11-19 (clarify round, with what story 010 taught)

- Q: Should the fixture alert sit on a new object for each run, or on one story-011 object created once and kept? And does the alert stay open between runs? → A: One story-011 object, kept, with its alert left open. In story 010's lab check L4, an event sent 11 seconds after a new object was inserted raised no alert, while one sent about 16 minutes after the insert did. So the fixture script sends its first error event only once the object is at least 15 minutes old. The tool changes nothing, so the alert stays open with the monitor Critical. Before each run the script finds the open alert and records it. It raises a new one only when the alert was closed or the monitor recovered.
- Q: Where does the copied pack live? → A: In `tests/fixtures/lab/management-packs/`, with the shared lab packs, imported by lab setup's `Install-LabFixturePacks.ps1` with no change to that script. The story's own script only checks that the pack is installed, inserts the object and raises the alert. A second copy of the import code, or a new parameter on the shared importer, is avoided.
- Q: What is the diagnostics' and recoveries' enabled flag called, and what type is it? → A: `enabled`, true or false, the same name and type as on a task. SCOM holds a monitoring-level value on diagnostics and recoveries, and a level counts as true. A read-only lab query on 2026-11-19 found only `true` and `false` on the lab's 20 diagnostics and 24 recoveries. The proposal's `runsOnItsOwn` claimed more than the tool knows, because overrides can change the setting and the tool doesn't read them. The tool description says what `false` means for a diagnostic or recovery.
- Q: Is each description cut, and at what length? → A: At 1,000 characters, story 009's cap on event messages, with `descriptionCut: true` on a description that was cut. A read-only lab query on 2026-11-19 found the longest of the lab's 202 task, 20 diagnostic and 24 recovery descriptions at 417 characters, so the cap cuts nothing there today and guards only against an unusually long one. At the default `limit`, it holds one call's descriptions to 150,000 characters.
- Q: Does this story share story 010's read of a monitor's state on an object, and story 008's mapping of a monitor's kind? → A: Yes, both. Principle V allows shared code for a concrete repeated need. This is the third story to read a monitor's state on an object and the second to map a monitor's kind. Story 009's read, which loops over many objects, stays as it is. The change touches proved code in stories 008 and 010. So the build re-runs every earlier story's scripts with their fixtures brought up. It also re-runs story 010's unconfirmed-close development check, which no script covers.
- Q: Does this story cache anything, and where does it set the cache-dirty flag? → A: It caches the alert's monitor and its monitor type per connection, as configuration, for at most 1,800 seconds. Tasks, diagnostics and recoveries, which are read one object at a time, are not cached, and no state is. Where a read shows that a cached monitor or monitor type is out of date, the call sets the alerts area's cache-dirty flag and doesn't refresh the cache. (Planning found that only the monitor has a fresh read, so only a stale monitor entry can set the flag: FR-006.) The prototype's lab read a monitor in 526 to 606 ms the first time on a connection, and in 7 to 20 ms after that.
- Q: Which reads of an alert's monitor use the cache? → A: All three in the alerts area: story 005's alert read, which `scom_get_alert` and this tool's `alert` block share; story 010's monitor-close question; and this tool's `reset` and `recalculate`. So this tool's `alert` block and its `reset` share one cached lookup. After a pack import, `scom_get_alert` and `scom_update_alert` can then also show a monitor's details up to 30 minutes old, which the constitution accepts for configuration. Story 008's `scom_get_workflow` keeps its own read.

## Domain handoff

- **Expert's starting reference** — The Operations console's alert view:
  - the Tasks pane, which lists the tasks of the selected alert's object;
  - Health Explorer, which offers the monitor's diagnostics and recoveries on a state change, and Reset Health and Recalculate Health on the monitor;
  - Alert Properties, which is the update option.

  Prototype operations validated against SCOM 2022 on 2026-11-13 and 14, in `prototype/validated-operations`:
  - **C17 ApplicableTasks**: `TaskConfiguration.GetTasks(<object>, ManagementPackTaskCriteria.Empty)`. The server includes base-class tasks. Tasks targeting the host computer's class are not included.
  - **C17 ApplicableDiagnostics and ApplicableRecoveries**: `Monitoring.GetDiagnostics(<object>, Empty)` and `GetRecoveries(<object>, Empty)`, keeping the rows whose `Monitor.Id` is the alert's monitor. A recovery chained to a diagnostic comes back in the same call, with `ExecuteOnState` null and `ExecuteOnDiagnostic` set.
  - **C13 MonitorStatesForObjects**: the monitor's stored state on the object. `PartialMonitoringObject.GetMonitoringStates(IEnumerable<ManagementPackMonitor>)` is the leanest route; a read-only lab check on 2026-11-19 read Warning for DC01's DNS monitor with it. Story 010 makes the same read for its confirmation question, and this story shares that read with it (see [Decisions](#decisions)).
  - **C06 MonitorById**: the monitor's kind (unit, aggregate or dependency), which story 008 already maps and this story shares, and `AlertSettings.AutoResolve`. For a unit monitor, `Monitoring.GetUnitMonitorType(monitor.TypeID.Id).OnDemandDetectionCollection` is non-empty when a recalculate can change the state.

  The builder may investigate these calls, and leaner ones, with `tools/scom/Invoke-ScomPowerShell.ps1`, and record a better call in the plan with the evidence.
- **Fixture** — [Alert actions](../../tests/fixtures/README.md#alert-actions), added by this story's plan.
  - **The pack**: this repo's copy of the prototype's `Cookdown.Lab.Q09.392.Recovery`, under this repo's own names, with two changes:
    - one harmless agent task targeted at the fixture class, listed and never run;
    - on-demand detection on the alerting monitor's type, built as the prototype's `Cookdown.Lab.Q32.415.OnDemand.MonitorType` declares it, but with a condition that never matches. Q32's lands on Healthy, which would close the kept alert, so here an on-demand run leaves the state and the alert in place ([research R10](research.md#r10-fixture)).

    It keeps Q09's three disabled elements: a diagnostic on Error, a recovery on Error that resets the monitor, and a recovery chained to that diagnostic.

    The pack file lives in `tests/fixtures/lab/management-packs/`, beside the shared lab packs. Lab setup's `Install-LabFixturePacks.ps1` imports it with no change to that script, so a rebuilt lab gets it at setup. In today's lab, running that script again imports only this pack. The story's fixture script checks that the pack is installed, and when it isn't, stops and names the setup step.
  - **The object**: one story-011 object of the fixture class, inserted once through the fixture connector `Cookdown.Lab.Fixtures.Connector` and kept, as story 010 keeps its own. The fixture script sends the first error event only once the object is at least 15 minutes old. It reads the insert time from SCOM, and when the object is younger it says when to come back (story 010's lab check L4).
  - **The alert**: the pack's error event raises the monitor alert on that object. The tool changes nothing, so the alert stays open, with the monitor Critical, from run to run. Before each run the script finds the open alert and records it, with no lab write. It raises a new alert only when the old one was closed or the monitor recovered.
  - **The lab write**: importing the pack with `Install-LabFixturePacks.ps1`, inserting the object and raising the alert are lab writes under story 006's rules: a hand-run script with an explicit switch, never a build or test script.
  - **The record**: each value is read from SCOM, not from the tool, into `tests/fixtures/local/expected-alert-actions.json`.
  - **Real content**: story 005's DC01 monitor alert, read-only, serves the development checks.
- **Expected result** —
  - the alert's kind, monitor and object;
  - `tasks.items` holding the fixture task by name, and none of the built-in health tasks;
  - `diagnostics.items` and `recoveries.items` holding the fixture elements, each with its recorded state, enabled flag, reset flag and diagnostic chain;
  - `reset` with the monitor's recorded current state, its kind, and whether it auto-resolves;
  - `recalculate.available` true, because the fixture monitor's type declares on-demand detection;
  - every list's `truncated` false;
  - `update.runWith` naming `scom_update_alert`, and every other kind saying `console`;
  - for a GUID that is no alert, an `error` naming it.
- **Likely mistake**:
  - *Listed is not permitted.* SCOM's role, task scope and group scope decide whether an action may run, at run time. Listing proves nothing about permission.
  - *The alert's object is not its computer.* Tasks are listed for the object the alert was raised on. Tasks targeted at the host computer's class are not listed for, say, a disk's alert.
  - *Disabled means "not automatic".* A diagnostic or recovery the pack runs automatically has already run when the monitor entered that state, and its result is in Health Explorer. The ones an operator starts by hand are the others. Overrides can change this, and the tool reports the pack's own setting.
  - *Ping is several things.* "Run a ping" or "remote desktop to it" usually means a console task, which runs on the operator's PC and is not listed. The server-side ping is a task on management servers and network nodes, and a diagnostic on Windows computers.
  - *Running a diagnostic or recovery needs a state change event* of the monitor on the object. A later run tool must pick one.
  - *Reset marks the monitor healthy; it fixes nothing.* The alert then closes only when auto-resolve is on. `autoResolve` is the pack's own setting, and an override can change it, as for `enabled`. If a monitor's alert stays open while the monitor is already Healthy, auto-resolve is probably off. Close the alert with `scom_update_alert`, because a reset won't close it.
  - *A recovery that resets the monitor doesn't clear health at once.* In the prototype's lab, one run on demand left the monitor at Error four minutes later.
  - *Recalculate is not reset.* Recalculate asks the monitor to check again now. Without on-demand detection, SCOM reports `Succeeded` and nothing changes, as the prototype saw.
  - *Display names can lie.* In the Active Directory pack, the task named `...W32Time.Stop` is displayed "Start Windows Time Service", and the reverse. Pick a task by its name or ID, never by display name alone.
  - *Critical is SCOM's `Error`.* Names are look-alikes across packs, and display names can be localised.
  - *"What can I do about this alert?" means this tool. "Why did it fire?" is `scom_get_alert`.*

## User Scenarios & Testing

1. **Happy path** — Given the fixture monitor alert, when the happy-path script calls `scom_get_alert_actions` once with its `alertId` and no `limit`, then the result has no `error` and no `unavailable`, and:
   - `alert.raisedBy.kind` is `monitor`, and `alert.raisedBy.name` is the recorded fixture monitor;
   - `update.runWith` is `scom_update_alert`, and `reset`, `recalculate`, `diagnostics`, `recoveries` and `tasks` each have `runWith` `console`;
   - `reset.available` is true, `reset.currentState` equals the recorded state, `reset.monitor.kind` is `unit`, and `reset.autoResolve` is true;
   - `recalculate.available` is true;
   - `diagnostics.items` holds the fixture diagnostic, with `executeOnState` Critical and its recorded `enabled` value, false in Q09's pack;
   - `recoveries.items` holds the resetting recovery, with `resetsMonitor` true and `executeOnState` Critical, and the chained recovery, with `afterDiagnostic` set to the fixture diagnostic's ID and no `executeOnState`, each with its recorded `enabled` value, false in Q09's pack;
   - `tasks.items` holds the fixture task, and none of `System.Health.GetMonitorState`, `System.Health.ResetState` or `System.Health.TriggerState`;
   - every list's `truncated` is false.
2. **Named failure path** — Given story 007's fixture object ID, which is an object and not an alert (the likely mistake), when the not-found script calls `scom_get_alert_actions` with it as `alertId`, then:
   - the result has a non-empty `error` that contains that GUID;
   - it holds no `actions`;
   - it is not an MCP error.

## Functional Requirements

- **FR-001** — The server exposes `scom_get_alert_actions`, titled "List the actions for an alert": read-only, idempotent and not open-world, returning structured content. Its description is fixed text with no SCOM text in it. It says:
  - it lists what an operator can do about one alert: update it with `scom_update_alert`, run one of the agent tasks for its object, and, for an alert raised by a monitor, run that monitor's diagnostics and recoveries, or reset or recalculate its health;
  - each list holds at most `limit` rows, 50 by default and up to 200, and says when it was cut;
  - the tool runs nothing; SCOM's role decides at run time whether an action may run; console tasks are not listed;
  - `enabled` and `autoResolve` are the management pack's own settings, and overrides are not applied, so the effective setting may differ;
  - on a diagnostic or recovery, `enabled: false` means the pack doesn't run it automatically when the monitor changes state, and an operator can still start it by hand;
  - an alert's own `id` is the input, and an object's ID is not.
- **FR-002** — Inputs:

  | Input | Required | Rule |
  |---|---|---|
  | `alertId` | yes | The alert's GUID. |
  | `limit` | no | The most rows in each of the task, diagnostic and recovery lists, applied to each list on its own. When omitted, the **default is 50**. A caller may pass **1 to 200**. |

  The default and the maximum are the owner's values and product policy, not verified technical limits. Each has one named definition in the owning code, used wherever it is enforced or described.
- **FR-003** — The result holds exactly one of `actions` or `error`. Null members are left out. `actions` holds:
  - `alert`: `{ "id", "name", "resolutionState": { "code", "name" }, "raisedBy": { "kind", "id", "name", "displayName" }, "source": { "id", "displayName", "class": { "id", "displayName" } } }`, in story 005's types. Those types also carry `raisedBy.managementPack`, and `source.path` and `source.computer` when SCOM has them, as `scom_get_alert` returns them.
  - `update`: `{ "runWith": "scom_update_alert", "fields" }`. `fields` lists the inputs `scom_update_alert` can change, as its contract names them: `comment`, `resolutionState`, `owner`, `ticketId`, `customField1` to `customField10`, and `clear`.
  - `reset`, for a monitor's alert only: `{ "runWith": "console", "consoleHint", "monitor": { "id", "name", "displayName", "kind" }, "currentState", "stateLastModified", "available", "autoResolve" }`.
    - `kind` is `unit`, `aggregate` or `dependency`.
    - `currentState` uses story 007's words: Healthy, Warning, Critical or Not monitored.
    - `stateLastModified` is left out when SCOM holds no state row.
    - `autoResolve` is the monitor's own `AlertSettings.AutoResolve` from its pack, false when the monitor has no alert settings. Overrides can change it, and they are not applied.
  - `recalculate`, for a monitor's alert only: `{ "runWith": "console", "consoleHint", "available" }`.
  - `diagnostics` and `recoveries`, for a monitor's alert only, and `tasks`: each `{ "runWith": "console", "consoleHint", "truncated", "total", "items" }`.
    - A diagnostic is `{ "id", "name", "displayName", "description", "managementPack": { "name", "sealed" }, "executeOnState", "enabled" }`. `enabled` is the pack's own setting, true or false as on a task: true unless the pack says `false`, so a monitoring level counts as true. Overrides are not applied.
    - A recovery adds `afterDiagnostic`, the ID of the diagnostic it is chained to, and `resetsMonitor`. Its `executeOnState` is left out when it is chained.
    - A task is `{ "id", "name", "displayName", "description", "managementPack": { "name", "sealed" }, "target": { "id", "displayName" }, "enabled", "timeoutSeconds" }`.
    - Each item adds `descriptionCut: true` when its description was cut (FR-004).
  - `unavailable`: `[ { "part", "reason" } ]`, as in story 007, left out when every part was read.
  - Each `consoleHint` is fixed text written by this server, one definition per kind.
- **FR-004** — Rules:
  - **Rule alerts**: an alert raised by a rule has no `reset`, `recalculate`, `diagnostics` or `recoveries`, and `alert.raisedBy.kind` says `rule`. `update` and `tasks` still apply.
  - **Reset `available`**: true when SCOM holds a stored state row for the monitor on the object and it isn't Not monitored. It is false when SCOM holds no stored state row for the monitor on the object, including when the monitor doesn't apply to the object (a null row, or a row with no `Id`). When SCOM no longer finds the monitor, the fresh monitor read fails: `monitor` goes into `unavailable`, and `reset` and `recalculate` are left out (FR-005).
  - **Recalculate `available`**: true when the monitor is a unit monitor, its type declares on-demand detection, and reset's rule holds. Aggregate and dependency monitors are never offered it.
  - **Tasks**: only the alert's own object's, as SCOM's applicable-task read returns them, base-class tasks included. Tasks in the category `System.Library.HiddenElement` are dropped. Disabled tasks are listed with `enabled: false`.
  - **Diagnostics and recoveries**: only those whose monitor is the alert's monitor.
  - **Caps**: the hidden-task and monitor filters run first. `total` counts the rows left after them. `truncated` is true when `total` exceeds `limit`. SCOM has no paging, so the cap limits what is returned, not what is read.
  - **Order**: each list by display name, then name. The three lists are never merged.
  - **Descriptions**: each task's, diagnostic's and recovery's description is cut at **1,000 characters**, with `descriptionCut: true` on a description that was cut, as story 009 cuts event messages. The cap is the owner's value and product policy, not a verified technical limit. It has one named definition in the owning code, and no input overrides it. The longest description in the lab on 2026-11-19 had 417 characters, so the cap guards only against an unusually long one.
  - **Not listed**: parameters, run-as profiles, run location, console tasks, and anything about whether the account may run the action.
- **FR-005** — Failures:
  - A GUID that is no alert returns `{ "error": "No alert has ID <id>." }`, as story 005 does.
  - A malformed `alertId`, or a `limit` outside 1 to 200, returns an `error` that says what is allowed, without reaching SCOM.
  - A failure before the alert is read, such as the connection or a missing SDK, returns an `error` as `scom_get_alert` does.
  - Once the alert is read, a part that fails (`object`, `tasks`, `monitor`, `monitorType`, `state`, `diagnostics`, `recoveries`) goes into `unavailable` with SCOM's message as data. The kinds that need that part are left out, and the rest is still returned ([contract](contracts/scom_get_alert_actions.md#unavailable-parts)).
  - An empty list is not a failure. A list SCOM refused is never reported as an empty one.
  - When the alert's object no longer exists, `object` goes into `unavailable`. `tasks`, `reset`, `recalculate`, `diagnostics` and `recoveries` are left out, and `alert` and `update` are still returned.
  - None of these is an MCP error.
- **FR-006** — What one call reads:
  - the alert, its object, its monitor and the monitor's type, and the monitor's state on the object;
  - the object's tasks with their categories, and its diagnostics and recoveries.

  It runs, resets or changes nothing. No state is cached: the alert and the monitor's state are read on every call. Tasks, diagnostics and recoveries are read for one object at a time, on every call. The alert's monitor and its monitor type are configuration, and are cached:
  - per connection, in the alerts area's cache, each entry for at most 1,800 seconds, the constitution's default for configuration;
  - dropped by `ClearCache()`, and discarded with the connection object. connection recovery also clears this cache ([story 028](../../docs/028-connection-recovery.md));
  - through one lookup that serves every read of an alert's monitor in the alerts area: story 005's alert read, which `scom_get_alert` and this tool's `alert` block share; story 010's monitor-close question; and this tool's `reset` and `recalculate`. Story 008's `scom_get_workflow` keeps its own read.

  So after a pack import, a cached entry can show the monitor's old names, kind or auto-resolve setting, or its type's old on-demand detection, until the entry expires. That holds in this tool and in `scom_get_alert` and `scom_update_alert`. Only the monitor is read fresh. Where that read shows the cached monitor is out of date (its facts differ, or SCOM no longer finds it), the call sets the alerts area's cache-dirty flag (story 010, FR-010) and doesn't refresh the cache. The monitor type is not read again while its entry is unexpired, so a changed on-demand detection shows only when the entry expires, and sets no flag.
- **FR-007** — Names, descriptions and pack names are SCOM data. They appear only as result values, never in the tool's title or description. The tool reaches SCOM only through `UseManagementGroup` and materialises the result inside the callback.
- **FR-008** — The two scripts are committed as `specs/011-alert-actions/tests/test-alert-actions-happy.ps1` and `test-alert-actions-not-found.ps1`. They:
  - run through `tests/Invoke-McpTest.ps1` unchanged;
  - decide from structured results only;
  - read fixture values from `tests/fixtures/local/expected-alert-actions.json`.

  A passing run writes its redacted summary under `specs/011-alert-actions/tests/results/`.

## Success Criteria

- **SC-001** — The happy-path script (scenario 1) exits 0 in one unattended run against the lab.
- **SC-002** — The not-found script (scenario 2) exits 0 in one unattended run against the lab.
- **SC-003** — Three development checks are run once each, with results kept in ignored local output:
  - **Real content**: story 005's DC01 alert, read-only. Its task total matches an independent SDK count after hidden tasks are excluded; empty `diagnostics.items` and `recoveries.items`, not `unavailable`; reset available at Warning; and `recalculate.available` false, because the DNS monitor's type has no on-demand detection.
  - **The cap**: the same alert with more than one visible task and `limit: 1`. `tasks.items` holds 1 row, `tasks.truncated` is true, and `tasks.total` equals the full visible count.
  - **A rule alert**: story 005's rule alert returns `update` and `tasks` only.
- **SC-004** — The verification guide identifies the scripts, development checks and SDK reads. Store the model, Claude Code version, effective identity, timings and actual outcomes in ignored local output. It marks these as unverified:
  - restricted roles, including a Read-Only Operator's `tasks` in `unavailable`, and task and group scope;
  - aggregate and dependency monitors;
  - an `Enabled` value changed by an override;
  - a monitoring level as a diagnostic's or recovery's `Enabled`, which no lab pack uses;
  - the monitor cache beyond one call: a hit on a later call, an entry's expiry, `ClearCache()`, an entry left out of date by a pack import, and the cache-dirty flag set by a stale monitor entry;
  - a monitor with no alert settings, whose `autoResolve` reads false;
  - an `AutoResolve` value changed by an override;
  - a disabled task, if the fixture object has none;
  - the alert's object being gone, and any other part failing into `unavailable`;
  - a cut description;
  - a malformed `alertId`, and an out-of-range `limit`;
  - the connection and missing-SDK failures, which story 003's verified result covers.
- **SC-005** — This story shares story 010's read of a monitor's state on an object and story 008's mapping of a monitor's kind, and it puts story 005's alert read and story 010's monitor-close question behind the monitor cache (FR-006). So it changes code those stories use. The build re-runs every earlier story's scripts, stories 001 to 010, bringing up each story's fixture first where it needs one, as story 010's SC-005 did. No script covers story 010's monitor-close question, so the build also re-runs story 010's unconfirmed-close development check. The proof states each outcome and identifies the scripts to regenerate results.

## Stop condition

The verdict (`proved`, `disproved` or `blocked`) is recorded once both scripts, the development checks and the re-runs (SC-005) have run. Timebox: one working day for the story's own work. The re-runs, and bringing up earlier stories' fixtures, may take longer, as for story 010 (owner, 2026-11-19). The first blocking condition stops the work for a scope decision. Likely ones:
- the fixture pack can't be imported, or its object raises no alert within 15 minutes of an error event sent once the object is at least 15 minutes old;
- the fixture monitor's type can't be given an on-demand detection that leaves the alert in place: L1 finds no on-demand detection, or L5's Recalculate Health changes the monitor's state or closes the alert;
- `GetTasks` on the fixture object fails for account B;
- an earlier story's script, or story 010's unconfirmed-close check, fails on its re-run, or its fixture can't be brought up;
- the call takes longer than the client allows.

## Out of scope

- Running anything: tasks, diagnostics, recoveries, a reset or a recalculate. Each is its own write story.
- Recalculate for aggregate and dependency monitors.
- Console tasks.
- Tasks on other objects: the host computer, parents or contained objects.
- Parameters and run details: overrideable parameters and their defaults, run-as profiles, run location, and the account an action would run as.
- The effective `enabled` and `autoResolve` settings after overrides.
- Past results: diagnostic and recovery results, task history, and which state change event an action would run against.
- Whether the account may run each action: role and task-scope checks.
- Several alerts at once, and the tasks common to several objects.
- The prototype's reset run-time rules: unit monitors only, agent-hosted objects only, lists of unhealthy leaf monitors.
- Other alert-view actions: maintenance mode, overrides, knowledge, notification subscriptions and connector forwarding.
- Restricted-role identities, and clients other than Claude Code.

## Decisions

- 2026-11-19 (owner): the eleven answers in the proposal's "Decided by the owner" section, recorded under Clarifications.
- 2026-11-19 (owner, before the outline pass): the proposal stays until this story's plan moves its evidence into `research.md`, and is deleted then.
- 2026-11-19 (builder): the input is `alertId`, as in stories 009 and 010.
- 2026-11-19 (builder): `update.fields` follows `scom_update_alert`'s contract rather than keeping its own list, so the two can't drift apart.
- 2026-11-19 (owner): the clarify round waited until story 010 was proved, so it could use what 010's build taught. It ran the same day, one question at a time.
- 2026-11-19 (owner, clarify round):
  - the fixture alert sits on one story-011 object, inserted once and kept, and stays open from run to run. The script sends its first error event only once the object is at least 15 minutes old (story 010's L4);
  - the pack file lives in `tests/fixtures/lab/management-packs/`, imported at lab setup by `Install-LabFixturePacks.ps1`, unchanged. The story's script only checks that it is installed;
  - diagnostics and recoveries carry `enabled`, true or false as on tasks, with a monitoring level counted as true and overrides not applied;
  - each description is cut at 1,000 characters, with `descriptionCut: true` on a cut one, one named definition and no override (Principle V);
  - this story shares story 010's read of a monitor's state on an object and story 008's mapping of a monitor's kind, a concrete repeated need under Principle V. Story 009's read stays as it is. The build re-runs the scripts of stories 001 to 010 with their fixtures, and story 010's unconfirmed-close development check (SC-005);
  - the alert's monitor and its monitor type are cached per connection for at most 1,800 seconds. Tasks, diagnostics, recoveries and all state are read fresh. A fresh monitor read that shows a cached monitor is out of date sets the alerts area's cache-dirty flag without refreshing it (FR-006);
  - every read of an alert's monitor in the alerts area uses that cache: story 005's alert read, story 010's monitor-close question, and this story's `reset` and `recalculate`. Story 008's workflow read stays as it is.

  This round follows the owner's answers in the proposal, so the spec has two clarification sessions where Principle III allows one, at the owner's request, as story 010 recorded its three.
- 2026-11-19 (builder, planning):
  - the proposal was deleted with the plan, which holds its remaining evidence in research R12, as the owner decided before the outline pass;
  - the fixture's on-demand detection never matches, so nothing can close the kept alert (research R10);
  - `monitorType` joins the unavailable parts, because reset can still be given when only the type's read fails (research R8);
  - the `alert` block reuses story 005's types as they are (research R2).
- Left to planning, and settled in [research](research.md):
  - what the monitor cache holds. The area's cache holds only immutable values that aren't SDK objects, while the shared state read needs SCOM's monitor object. The constitution doesn't assume cached SDK objects are thread-safe, and tool calls can run at the same time. If the state read still fetches the monitor, that fetch is where a stale entry shows, and so where the cache-dirty flag is set;
  - where the 1,800-second expiry is defined, since story 009's timeline already defines the same value for its task names;
  - the order of the re-runs and of bringing up their fixtures, as in story 010;
  - confirm in code that the hidden-task filter matches the category `System.Library.HiddenElement`;
  - the criteria for the diagnostic and recovery reads: `Monitor = '<guid>'` was accepted in a lab run;
  - the read of the monitor type's on-demand detection;
  - the fixture pack's XML, its event numbers, and the fixture script;
  - the fixed `consoleHint` texts.
