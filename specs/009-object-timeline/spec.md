# Feature Specification — 009 What happened to this object

**Created** 2026-11-19

**Input**: owner's story 009 prompt (2026-11-19). An operator, or the client following up an alert, gives one alert's or monitored object's ID. They get back one time-ordered list of what happened to that object over a window, through a new read-only tool `scom_get_timeline` (working name; the plan confirms it). By default the list also covers the objects it hosts. The design was settled with the owner on 2026-11-19 (see [Decisions](#decisions)). Numbered 009 because 008 is in use in another chat. Builds on stories 003 to 007. Governed by constitution 1.5.0, which allows a story to cache state for at most 10 minutes.

## Goal

An operator gives one alert's or monitored object's GUID and gets back one time-ordered list of what happened over a window: the alerts, collected events, health changes, maintenance windows and task runs on that object and the objects it hosts. The window is 24 hours by default, and the result also gives when SCOM first added the object. **Pass**: for the fixture alert, every recorded fixture entry appears at its recorded time, in time order, and the first-added date matches the record. An ID that is no object returns an error naming that ID. **Fail**: anything else.

## Clarifications

### Session 2026-11-19

- Q: Is a caller-facing way to clear or skip the cache part of this story? → A: No. It gets its own story. Until then, `ClearCache()` and a reconnect clear the cache. (Corrected after review: nothing in the server reconnects yet, so a call that finds the connection down clears the cache first. See FR-008.)
- Q: Which lab object is the fixture, and which sources must the happy path prove? → A: A lab agent computer such as AGENT01, prepared shortly before the run. It gets one alert and one top-level health change, on the computer or an object it hosts, one maintenance window started and ended, one task run and one collected event. The happy path proves all five sources.
- Q: Which shipped limits? → A: 50 entries per source by default, with `limit` from 1 to 200. Event messages are cut at 1,000 characters, and the object set is capped at 500 objects.
- Q: When one source is slow, how long should the timeline wait for it before returning the other sources without it? → A: 30 seconds per source. A source that runs out is reported as `timedOut`, and the rest still return.
- Q: If a call within the 10-minute cache asks for more entries from a source than the cached read holds, should that source be read again? → A: Serve the same or a smaller `limit` from the cache, keeping the entries nearest the anchor. When the call asks for more and the cached read was cut short, read that source again for the same window and replace it in the cache.
- Q: Should the timeline list run oldest first or newest first? → A: Newest first, like story 004's recent-alerts list.
- Q: When one maintenance window covers a computer and the objects it hosts, with the same start, end and comment, should the timeline show it once or once per object? → A: Once, with an `objects` list naming every object the window covered.
- Q: Should a maintenance window that was already running when the timeline window starts appear as an entry at the start of the window? → A: Yes: a `maintenanceOngoing` entry at the window's start, with the maintenance window's real start time.
- Q: How many events should one read scan before it stops, given that SCOM doesn't return events in time order? → A: 2,000 events per read, the prototype's tested default.
- Q: When `containment` reads a distributed application, should it go through the groups inside it (its component groups) to reach their members? → A: Yes. Only the object asked about is checked for being a group, and groups found further down are walked through.
- Q: If a call sends `include` as an empty list, should the timeline read all five sources or return an error? → A: Read all five, as when `include` is left out.
- Q: What is the shortest window a caller may ask for, in hours? → A: 1 hour.

## Domain handoff

- **Expert's starting reference** — The prototype's `scom_get_timeline` (stories F13 and F01, merged), which read alerts, events and performance for one object and never built its state-change source. The owner's design keeps its window idea and replaces its sources. Prototype operations validated against SCOM 2022 on 2026-11-13 to 15, in `prototype/validated-operations`:
  - C04 AlertById: the alert's object and raise time. Story 005 already reads one alert by ID.
  - C08 ObjectRecordMetadata: the object's `TimeAdded`. When an object was removed and re-inserted under the same key, it kept its ID and its original `TimeAdded`.
  - C11 HostedObjects: one recursive `GetRelationshipObjectsWhereSource` call along `System.Hosting` or `System.Containment`, derived relationship types included, then a walk that keeps only objects reachable from the start. From SQL01's computer, hosting reached 19 objects and containment 31. The SQL DB engine was among the extra objects, because the SQL management pack links it to the computer with `Microsoft.SQLServer.Windows.ServerComputerContainsDBEngine`, a containment class.
  - C03 AlertsForObject: alerts by object, `OneLevel` or `Recursive`. `Recursive` follows containment, so a group read that way reaches its members.
  - C34 RecentEvents: `GetMonitoringEventReader`, with the time window in the criteria so that SCOM applies it, and a scan cap. Event messages can be long.
  - C13 StateChangeHistory: `GetStateChangeEvents()` on one monitor's state, with no time or count filter. C08 ObjectStateLastModified gives when an object's health last changed, from the same row as its health.
  - C23 MaintenanceWindowHistory: `GetMaintenanceWindowHistory()` (marked `[Obsolete]`) returns an object's whole stored history. One recursive maintenance gives each object its own identical row. C23 MaintenanceModeLastModified moves on every start, update and stop.
  - C20 TaskRunCandidates: `TaskRuntime.GetTaskResults` with criteria on the target object and the scheduled time, which SCOM applies.

  The builder may investigate these calls, and leaner ones, with `tools/scom/Invoke-ScomPowerShell.ps1`, and record a better call in the plan with the evidence.
- **Fixture** — [Object timeline](../../tests/fixtures/README.md#object-timeline), added by this story's plan, on a lab agent computer that is not a management server or gateway (AGENT01 in this lab). The fixture alert is raised on the computer or an object it hosts, and that object is the timeline's target. **Route taken (L1, 2026-11-19, owner's choice)**: nothing in the lab raises an alert on AGENT01's computer, and its hosted Checkout API endpoint has no event collection, so the fixture is on the lab pack object `Cookdown.Lab.Fixtures.Computer01` instead. It is not an agent computer, but it carries all five entries itself ([research R15](research.md#r15-fixture)). Shortly before the run, the owner makes these entries on the target or an object it hosts:
  - one alert, which is the fixture alert;
  - one top-level health change;
  - one maintenance window, started and ended;
  - one task run, such as the IPConfig task the prototype ran there;
  - one collected event.

  Every fixture entry, and the target's `TimeAdded`, is recorded from SCOM, not from the tool. The operational database grooms its data (7 days by default), so the entries are made shortly before each run. An entry that cannot be made is the blocking condition.
- **Expected result** — A `target` whose object ID and `firstAdded` equal the recorded values. A 24-hour `window` that ends at the run, because the fixture alert is recent. `entries` in time order, each recorded fixture entry present with its recorded time, source, kind and object. For a GUID that is no object, an `error` naming the ID.
- **Likely mistake**:
  - *A server and what runs on it.* "What happened on SQL01?" means the server and what runs on it, not the groups it belongs to. With the default `hosting`, a SQL Server engine and its databases on that server are left out, because the SQL management pack links the engine to the computer by containment. Asking with `containment`, or for the engine's own timeline, includes them.
  - *First discovered.* `firstAdded` is when SCOM first added the object. An object removed and later rediscovered keeps its first date, and an object inserted by a connector was never discovered at all.
  - *Around an alert.* The window is centred on when the alert was raised, not on its last change, which an owner or resolution-state change also moves.
  - *A group.* Asking about a group gives the group's own timeline, not its members'.

## User Scenarios & Testing

1. **Happy path** — Given the fixture alert, when the happy-path script calls `scom_get_timeline` once with its `alertId` and no other input, then:
   - the result has no `error`, and no source summary has status `failed`;
   - `window` spans 24 hours and ends at the time of the call;
   - `target.object.id` and `target.object.firstAdded` equal the recorded values;
   - `entries` are in time order, newest first, and each recorded fixture entry appears with its recorded time, source, kind and object. For a maintenance window that covered several objects, the object appears in the entry's `objects` list. These are the fixture alert's `alertRaised`, the `healthChange`, the `maintenanceStarted` and `maintenanceEnded`, the `taskRun` and the `event`.
2. **Named failure path** — Given the ID of story 005's monitor alert, passed as `objectId` (the alert-for-object mistake from story 007), when the not-found script calls `scom_get_timeline` with it, then the result has a non-empty `error` that contains that GUID, holds no entries, and is not an MCP error.

## Functional Requirements

- **FR-001** — The server exposes `scom_get_timeline`, read-only, idempotent and not open-world, returning structured content.
  - It takes exactly one of `alertId` or `objectId`, each a GUID. It also takes the optional inputs `hours` (FR-003), `children` (FR-004), `include` (FR-005) and `limit` (FR-006), and no other input.
  - Its description says:
    - an alert's `source.id` is an object ID, and the alert's own `id` is not;
    - when to choose `containment`, for example to include application objects a server contains rather than hosts, such as SQL Server engines and their databases;
    - SCOM keeps operational data for a limited time (7 days by default), so an empty early stretch may have been groomed.
- **FR-002** — A successful result is `{ "target", "window", "sources", "entries" }`.
  - `target` is `{ "alertId", "object": { "id", "displayName", "path", "firstAdded" }, "children", "readAsGroup", "objectCount", "objectsCut" }`.
    - `alertId` is present only when the call gave one.
    - `readAsGroup` is `true` when the target is a group read as itself (FR-004), and is left out otherwise.
    - `objectCount` is how many objects the entries cover, the target included.
    - `objectsCut` is `true` when the object set reached its cap (FR-006), and is left out otherwise.
  - `window` is `{ "from", "to" }` (FR-003).
  - `sources` holds one summary per requested source (FR-007).
  - `entries` are ordered newest first, as story 004's list is, with ties ordered by source, then by ID. Each entry is `{ "time", "source", "kind", "object": { "id", "displayName" } }` plus the fields for its kind:

    | Source | Kind and its time | Extra fields |
    |---|---|---|
    | `alerts` | `alertRaised` when raised, and `alertResolved` when resolved, for each that falls in the window | `alertId`, `name`, `severity`, `priority` and `resolutionState`, in story 004's words |
    | `events` | `event`, when it happened (time generated) | `number`, `publisher`, `level`, `message`, `messageCut`, `timeStored` |
    | `stateChanges` | `healthChange`, when generated, for each object's top monitor (Entity Health) | `oldState` and `newState`, in story 007's console words |
    | `maintenance` | `maintenanceStarted` and `maintenanceEnded`, for each that falls in the window. A window already open at `window.from` gives `maintenanceOngoing` at `window.from`. | `reason`, `comments`, `user`, `start`, `scheduledEnd`, in story 006's shapes. `objects` replaces `object` when one window covers several objects with the same start, end and comments. |
    | `tasks` | `taskRun`, when scheduled | `taskName`, `status` (SCOM's word), `submittedBy`, `started`, `finished` |
- **FR-003** — The window is `hours` long, with `window.from` and `window.to` in UTC.
  - Window size, in hours (owner's values, product policy, not a verified technical limit). When `hours` is omitted, the **default is 24**. A caller may pass `hours` from **1 to 168** (7 days) for one call.
  - For an `objectId`, the window is the last `hours` up to the time of the call.
  - For an `alertId`, the window is centred on when the alert was raised. If centring would run past the time of the call, the window instead ends at the time of the call and starts `hours` earlier.
  - The default and the maximum each have one named definition in the owning code, used wherever they are enforced or described.
- **FR-004** — `children` chooses which objects beneath the target are covered, all the way down. All five sources cover exactly that set of objects.
  - `hosting` is the default. It covers the target and every object reached from it through `System.Hosting` and the relationship types derived from it.
  - `containment` covers the same through `System.Containment`, which includes hosting.
  - `none` covers the target alone.
  - A target that is a group is read as itself whatever the value, and `target.readAsGroup` is `true`.
  - Groups met further down, such as a distributed application's component groups, are walked through. A distributed application follows `children` like any other object.
- **FR-005** — `include` lists the sources to read: any of `alerts`, `events`, `stateChanges`, `maintenance` and `tasks`, each at most once. When it is omitted or empty, all five are read. Otherwise only the listed sources are read, and `sources` and `entries` hold only them.
- **FR-006** — Shipped limits (owner's values, product policy, not verified technical limits):
  - Entries per source: when `limit` is omitted, the **default is 50**. A caller may pass `limit` from **1 to 200** for one call. A source that reaches its limit keeps the entries nearest the anchor. The anchor is when the alert was raised, or the time of the call for an object.
  - Event messages are cut at **1,000 characters**, and `messageCut` is `true` on a message that was cut.
  - An events read stops after scanning **2,000 events**. SCOM does not return events in time order, so a read that stops early is `cutShort` with no `total`, `coveredFrom` or `coveredTo`, and its `reason` asks for a narrower window.
  - The object set is capped at **500 objects**. Beyond that, the entries cover the 500 objects nearest the target in the hosting or containment tree, and `target.objectsCut` is `true`.
  - Each limit has one named definition in the owning code, used wherever it is enforced or described.
- **FR-007** — Each source summary is `{ "name", "status", "returned", "total", "coveredFrom", "coveredTo", "readAt", "reason" }`.
  - `status` is one of:
    - `complete`: every entry in the window was returned.
    - `cutShort`: a limit left entries out. `coveredFrom` and `coveredTo` are the earliest and latest returned times, and no entry after `coveredFrom` and before `coveredTo` was left out. Both are left out when the event scan reached its cap, because the events it did not scan may fall anywhere in the window.
    - `none`: nothing was found in the window.
    - `failed`: the read failed, and `reason` gives the failure's message as data.
    - `timedOut`: the read did not finish within the source time limit.
  - Source time limit (owner's value, product policy, not a verified technical limit): **30 seconds** per source. Callers cannot change it. It has one named definition in the owning code, used wherever it is enforced or described.
  - `total` is present when SCOM's count is known, and is left out otherwise, for example when the event scan reached its cap.
  - `readAt` is when the source's data was read from SCOM (FR-008).
  - A source that fails or times out does not fail the call. The other sources are still returned.
- **FR-008** — Results are cached for at most 600 seconds (10 minutes, the owner's value and the constitution's maximum for state) from when they were read.
  - A call with the same `alertId`, or the same `objectId`, and the same `children` and `hours` within that time reuses the earlier call's window. Two alerts on one object, or an alert and its object, do not share a window.
  - Each requested source comes from the earlier read when it was read then. Otherwise it is read now for that window and added to the cache.
  - A cached source serves a call asking for the same or a smaller `limit`, keeping the entries nearest the anchor. A source that was cut short stays `cutShort` when served again, with its `total` and `reason`. It also serves a larger `limit` when its cached read was complete. When the call asks for more and the cached read was cut short, that source is read again for the same window and replaces its cache entry, with a new `readAt`.
  - `readAt` shows the age of each source's data.
  - `ClearCache()` drops the cache. Connection recovery clears all caches ([story 028](../../docs/028-connection-recovery.md)).
  - Configuration, such as classes, monitors and task names, may be cached per connection for 1800 seconds.
  - This story gives callers no way to clear or skip the cache (see Out of scope).
- **FR-009** — Errors, none of which is an MCP error:
  - A GUID that is no object returns `{ "error": "No object has ID <id>." }`, and a GUID that is no alert returns `{ "error": "No alert has ID <id>." }`.
  - Each of the following returns an `error` that says what is allowed, without reaching SCOM: both `alertId` and `objectId` or neither, an ID that is not a well-formed GUID, `hours` outside 1 to 168, a `children` or `include` value not listed, an `include` value given more than once, and a `limit` outside 1 to 200.
  - A failure before or during the alert or object read (connection, missing SDK) returns an `error`, as `scom_get_object` does.
- **FR-010** — Data and time rules.
  - All times are UTC ISO 8601 with `Z` and use story 007's shared time rule, for events and task runs too. The plan checks in the lab that SCOM returns those times in UTC.
  - `firstAdded` is the object's `TimeAdded`. It is given only in `target`, and no entry is made for it.
  - Alert names, event messages, maintenance comments, task names and account names are SCOM data. They appear only as result values, never in the tool's title or description.
  - The tool reaches SCOM only through `UseManagementGroup` and materialises the result inside the callback.
- **FR-011** — A call reads at most:
  - the anchor alert;
  - the target object;
  - the object set (FR-004);
  - for the requested sources: alerts, collected events, the top monitor's state changes for each object, maintenance history, and task runs.

  It reads no properties, change history, alert history rows, performance data, task output, retention settings or data warehouse data.
- **FR-012** — The two scripts are committed as `specs/009-object-timeline/tests/test-object-timeline-happy.ps1` and `test-object-timeline-not-found.ps1`. They:
  - run through `tests/Invoke-McpTest.ps1` unchanged;
  - decide from structured results only;
  - read fixture values from `tests/fixtures/local/expected-object-timeline.json`.

  A passing run writes its redacted summary under `specs/009-object-timeline/tests/results/`.

## Success Criteria

- **SC-001** — The happy-path script (scenario 1) exits 0 in one unattended run against the lab.
- **SC-002** — The not-found script (scenario 2) exits 0 in one unattended run against the lab.
- **SC-003** — The proof identifies the scripts to regenerate results and states the model, the Claude Code version, the effective identity, the SDK reads chosen, and how long the fixture call took. It states the outcome of re-running any earlier story's scripts whose shared code changed. It marks these as unverified:
  - `containment`, `none`, a group target and a distributed-application target;
  - an `objectId` window, and an alert older than half the window, where centring does not shift;
  - `include` subsets, a cached repeat call, and a call that finds the connection down while state is cached;
  - a source reaching its row limit, an event message being cut, and the object set reaching its cap;
  - one maintenance window covering several objects, and a `maintenanceOngoing` entry;
  - a source failing or timing out while the rest return;
  - malformed inputs, and out-of-range `hours` and `limit`;
  - a 7-day window reaching groomed data;
  - restricted roles;
  - a management server not at UTC+0.

## Stop condition

The verdict (`proved`, `disproved` or `blocked`) is recorded once both scripts have run. Timebox: one working day. The first blocking condition stops the work for a scope decision. Likely ones:
- a fixture entry that cannot be made or is groomed before the run;
- account B being unable to read events, task runs, maintenance history or state changes;
- concurrent SDK reads on one connection failing;
- event or task times not coming back in UTC;
- hosting-only alert or event reads not being expressible within SCOM's criteria limits;
- the call taking longer than the client allows.

## Out of scope

- Performance data: series, samples and counters. They are numbers over time, not things that happened, and they may come back as a separate tool that the timeline links to.
- The object's property, relationship and change history (prototype C48), alert history rows other than resolution, task output and error text, diagnostics and recoveries.
- Health changes of monitors other than each object's top monitor, the health tree, and health at a past time.
- Objects above the target: its host, its hosting chain and the groups it belongs to. Call the tool again with the host's ID. Expanding a group target to its members is also out of scope.
- Telling data SCOM has groomed from data that never existed, and reading retention settings.
- Data warehouse history, and writes of any kind.
- Looking an object up by name, and listing or searching objects.
- A caller-facing way to clear or skip the cache. It gets its own story.
- Changes to what other tools return. Restricted-role identities, and clients other than Claude Code.

## Decisions

- 2026-11-19 (owner): one tool covers alerts, collected events, health changes, maintenance history and task history, plus a one-line first-added date, in place of separate smaller tools.
- 2026-11-19 (owner): performance data is out of scope, for the reason given in the out-of-scope list.
- 2026-11-19 (owner): `children` is `hosting` (the default), `containment` or `none`. It replaced an earlier boolean `includeHosted`. Hosting is the default knowing the SQL gap in the likely mistakes. A group is read as itself whatever the value. Distributed applications get no special treatment for now.
- 2026-11-19 (builder, confirmed by the owner in the third clarify round): groups met inside a subtree are walked through, which is how `containment` reaches a distributed application's components. Only the target is checked for being a group.
- 2026-11-19 (owner): the window is 24 hours by default and can go up to 7 days. An alert's window is centred on its raise time, and shifts back to end at the time of the call when centring would pass it. The owner confirmed the 1-hour minimum in the third clarify round.
- 2026-11-19 (owner): one merged list by default. A caller that wants one source's view calls again with `include` set to that source.
- 2026-11-19 (owner): the constitution was amended to 1.5.0 so that state can be cached for up to 10 minutes. Timeline results are its first use.
- 2026-11-19 (owner): the sources are read in parallel and configuration lookups are cached. The plan decides how, and proves concurrent reads on one connection in the lab.
- 2026-11-19 (builder):
  - a source cut short keeps the entries nearest the anchor;
  - events are placed at when they happened, task runs at when they were scheduled.
- 2026-11-19 (owner, clarify round):
  - the limits ship at 50 entries per source (up to 200), 1,000-character event messages and 500 objects;
  - the fixture is a lab agent computer prepared before each run, and the happy path proves all five sources;
  - a caller-facing cache clear gets its own story.
- 2026-11-19 (owner, second clarify round): this round goes beyond Principle III's one round, at the owner's request, and the plan records it. Each source has 30 seconds before it is reported as `timedOut`. A cached source is read again only when a call asks for more entries than its cut-short cached read holds. Entries run newest first, like story 004's list. One maintenance window covering several objects appears once, with an `objects` list. A window already running when the timeline window starts gives a `maintenanceOngoing` entry there, with its real start.
- 2026-11-19 (owner, third clarify round, after planning): this round also goes beyond Principle III's one round, at the owner's request, and the plan records it. An events read stops after scanning 2,000 events. An empty `include` reads all five sources.
- 2026-11-19 (owner, plan review): every fixture entry is on the fixture alert's object or an object it hosts, because that object is the timeline's target. This tightens the clarify answer's "on the computer or an object it hosts" ([research R15](research.md#r15-fixture)).
