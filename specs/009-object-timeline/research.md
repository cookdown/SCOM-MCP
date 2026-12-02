# Research — 009 What happened to this object

**Reader**: the implementer of `scom_get_timeline` and its fixture script. Each item gives the decision, the evidence and what was rejected. Items marked **lab check** (L1 to L5) are confirmed in [quickstart](quickstart.md) steps 0 and 1, under account B, before the readers are written. L6 comes from the happy path in step 3. Scratch output stays local. Only the outcome is recorded here, in [R16](#r16-lab-check-outcomes).

**Offline evidence (2026-11-19)**: reflection over the installed SCOM 2022 console SDK through `tools/scom/Invoke-ScomSdkProbe.ps1`, with no connection. It confirmed every member named below, with these properties:

| Type | Members | Notes |
|---|---|---|
| `PartialMonitoringObject` | `TimeAdded`, `HealthState`, `StateLastModified`, `InMaintenanceMode`, `MaintenanceModeLastModified` | — |
| `PartialMonitoringObject` | `IsInstanceOf(ManagementPackClass)`, `GetMonitoringStates(IEnumerable<ManagementPackMonitor>)` | The `GetMonitoringStates(ICollection<ManagementPackMonitor>)` overload is `[Obsolete]` |
| `PartialMonitoringObject` | `GetMaintenanceWindowHistory()` | `[Obsolete]` |
| `MaintenanceWindow` | `MonitoringObjectId`, `StartTime`, `ScheduledEndTime`, `EndTime` (nullable), `Reason`, `Comments`, `User`, `LastModified` | — |
| `Runtime.TaskResult` | `Id`, `TaskId`, `BatchId`, `SubmittedBy`, `TargetObjectId`, `Status`, `TimeScheduled`, `TimeStarted?`, `TimeFinished?` | `Runtime.TaskStatus` is `Scheduled`, `Started`, `Succeeded`, `Failed`, `Canceled`, `CancelPending`, `CompletedWithInfo`, `ResumePending`, `Suspended`, `SuspendPending` or `SuspendedWithInfo`. The four-value `Monitoring.TaskStatus` belongs to Core's `Monitoring.TaskResult`, which this read does not return. |
| `MonitoringEvent` | `Id`, `MonitoringObjectId`, `MonitoringObjectDisplayName`, `PublisherName`, `Number`, `Level` (text), `Description`, `TimeGenerated`, `TimeAdded` | — |
| `MonitoringStateChangeEvent` | `Id`, `MonitoringObjectId`, `OldHealthState`, `NewHealthState`, `TimeGenerated` | — |
| `MonitoringAlertProperty` | `MonitoringObjectId`, `TimeRaised`, `TimeResolved` | — |
| `SystemClass` | `Group` | — |
| `SystemRelationship` | `Hosting`, `Containment` | — |

These overloads exist and are not obsolete:
- `GetPartialMonitoringAlertReader(Guid, MonitoringAlertCriteria, TraversalDepth, DateTime?, MonitoringAlertProperty[])`
- `GetMonitoringEventReader(Guid, MonitoringEventCriteria, TraversalDepth)`
- `ManagementGroup.TaskRuntime.GetTaskResults(Guid, Runtime.TaskResultCriteria, TraversalDepth)`, which returns `IList<Runtime.TaskResult>`. `ManagementGroup.TaskRuntime` is `Runtime.ITaskRuntimeManagement`, so the Adapter references `Microsoft.EnterpriseManagement.Runtime.dll` as well as Core and OperationsManager. The base class's `TaskRuntime`, which `ManagementGroup.TaskRuntime` hides, is `[Obsolete]`.
- `TaskConfiguration.GetTask(Guid)`
- `EntityObjects.GetRelationshipObjectsWhereSource<T>(Guid, ManagementPackRelationship, DerivedClassTraversalDepth, TraversalDepth, ObjectQueryOptions)`

No batch read of monitor states across objects was found.

`Runtime` means the `Microsoft.EnterpriseManagement.Runtime` namespace, in `Microsoft.EnterpriseManagement.Runtime.dll`, which sits beside Core and OperationsManager in the console's `SDK Binaries` folder. The task-run types were checked again on 2026-11-19 by reflection over that assembly.

**Compile check (2026-11-19)**: a throwaway net48 project with `TreatWarningsAsErrors`, built against all three SDK assemblies with `Private=false`, compiled every call in R2 to R9. Three shapes needed care:
- `GetMonitoringStates(new[] { entityState })` binds to the `[Obsolete]` `ICollection<ManagementPackMonitor>` overload and fails with CS0618. An argument typed `IEnumerable<ManagementPackMonitor>` binds to the current overload.
- `ManagementGroup.TaskRuntime` returns a type from `Microsoft.EnterpriseManagement.Runtime.dll`. The Adapter does not reference that assembly yet, so the build fails until it does.
- `Microsoft.EnterpriseManagement.Monitoring` and `Microsoft.EnterpriseManagement.Runtime` both have a `TaskResultCriteria`, so `using` both namespaces fails with CS0104. The overload takes the Runtime one.

`GetMaintenanceWindowHistory()` is the only `[Obsolete]` member the tool uses.

**Prior validation**: the prototype's validated operations in `prototype/validated-operations`, proven against SCOM 2022 (10.22.10118.0) on 2026-11-13 to 15 as an Operations Manager Administrator: C03, C04, C08, C11, C13, C14, C20, C23 and C34, listed in the spec's domain handoff. Account B's role is not the same, so L2 and L3 re-run the reads under account B.

## R1 Shape of the change

**Decision**: a new tool, `scom_get_timeline`, on a new `TimelineTools` class in the Host, calls one method on a new timeline area: `UseManagementGroup(c => c.Timeline.GetTimeline(request))`. `ManagementGroupConnection` gains `Timeline : ITimelineOperations`, created on first use through a private `Lazy`, beside the other areas. The area is `TimelineOperations : BaseManagementGroupOperation` in `src/Cookdown.Scom.Mcp.Adapter/Operations/Timeline/`, with one internal static reader per source and one for the object set in the same folder. The Core types are in `src/Cookdown.Scom.Mcp.Core/Timeline/` ([contract](contracts/scom_get_timeline.md#types)).

**Reuse, without changing an earlier story's behaviour**:
- Story 007's `ObjectRef`, for an entry's object.
- Story 004's `ResolutionStateRef`, with names from `Connection.Alerts.GetResolutionStates()`, which is already cached.
- `ScomValues.AsScomUtc` and `ScomValues.NullIfEmpty`.
- Story 007's private `ObjectOperations.Words(HealthState)` becomes `internal`, so the console's health words have one copy.
- Story 004's private `AlertOperations.NameOf` becomes `internal`, so severity and priority words have one copy.

Making a member `internal` changes no code path, so no earlier story's scripts are re-run.

**Rejected**: calling `Connection.Objects.GetObject` and `Connection.Alerts.GetAlert` for the anchor. They read the whole object view and the whole alert explanation, far more than the timeline needs. Moving `Words` and `NameOf` into `ScomValues` was rejected because it would change stories 004 and 007's files and need their scripts re-run (story 007's fixture change is groomed after 7 days).

## R2 The anchor and the target

**Decision**:
- **Alert anchor**: for an `alertId`, one row is read with `GetPartialMonitoringAlertReader(new MonitoringAlertCriteria("Id = '<id>'"), null, [Id, MonitoringObjectId, TimeRaised, LastModified])`. `LastModified` is required or the server refuses the query (story 004). No row gives `No alert has ID <id>.`
- **Target object**: `EntityObjects.GetObject<PartialMonitoringObject>(id, new ObjectQueryOptions())`, as story 007 does. `ObjectNotFoundException` gives `No object has ID <id>.` for an `objectId`. For an alert whose object SCOM no longer holds, it gives `Alert <alert id> was raised on object <object id>, which SCOM no longer has.`
- **Read from the target**: `firstAdded` comes from `TimeAdded`, and `displayName` and `path` come from the same load.
- **Failures**: any other exception from these reads is the call's `error`.

**Evidence**: story 004's partial reader (`AlertOperations.GetManagementGroupAlerts`) and story 005's `Id =` criteria. C08 ObjectRecordMetadata found that `TimeAdded` survives removal and re-insertion. Offline reflection confirmed `TimeAdded` on `PartialMonitoringObject`.

**Rejected**: `OperationalData.GetMonitoringAlert(Guid)`, which loads every alert property. A deleted object's alert has no object to read and no window to anchor, so it is an error rather than an empty timeline. That edge case is outside SC-003's list, so the proof marks it unverified.

## R3 The window

**Decision**: the Host takes `now` once (`DateTime.UtcNow`) and passes it in the request.
- **Object**: `[now − hours, now]`.
- **Alert**: `[raised − hours/2, raised + hours/2]`. When that end is after `now`, the window is `[now − hours, now]` (FR-003).

SCOM criteria use whole-second literals, with `from` rounded down and `to` rounded up, in the zone-less `yyyy-MM-ddTHH:mm:ss` form. Rows are then kept only when their time lies exactly in `[from, to]`.

**Evidence**: C20 found that SCOM rounds a millisecond literal to its stored 1/300-second grid, so whole seconds are exact. C34 found that zone-less literals compare unshifted with the stored UTC values. Widening by under a second and filtering on the client gives the exact window without story 004's private SQL-grid helper. The two whole-second helpers repeat `AlertOperations`' two one-line methods rather than moving them ([R1](#r1-shape-of-the-change)).

## R4 The object set

**Decision**:
- **Relationship class**: `EntityTypes.GetRelationshipClass(SystemRelationship.Hosting)` or `(SystemRelationship.Containment)`, looked up on each call ([R11](#r11-caching)).
- **The read**: one `EntityObjects.GetRelationshipObjectsWhereSource<PartialMonitoringObject>(targetId, relationship, DerivedClassTraversalDepth.Recursive, TraversalDepth.Recursive, new ObjectQueryOptions())`. Deleted rows are dropped.
- **The walk**: a breadth-first walk from the target over the returned edges keeps only the objects reachable through them. This is C11's method: the raw recursive call also returns edges beneath objects linked by other relationships.
- **Order and cap**: objects are ordered by depth, then display name. The target plus the first 499 are kept, and `objectsCut` is set when more were reached.
- **What is kept per object**: ID, display name, `StateLastModified`, `InMaintenanceMode` and `MaintenanceModeLastModified`, copied into plain values. No SDK object leaves the read.
- **A group**: `EntityTypes.GetClass(SystemClass.Group)`, then `target.IsInstanceOf(groupClass)`. A group, `children = none`, and a target with nothing beneath it all give a set of the target alone.

**Evidence**:
- C11 ran one recursive call plus the walk. From SQL01's computer, hosting reached 19 objects and containment 31, and the DB engine was reached only through `Microsoft.SQLServer.Windows.ServerComputerContainsDBEngine`.
- C14 found `System.Group` by its system name and checked membership with `IsInstanceOf`.
- C11's group finding: going down from a computer never reached a group.

**Lab check L2**: the set sizes and read time from the fixture target and from AGENT01's computer, for both families.

**Rejected**: a one-level walk, which costs one call per object (C11 counted 20 calls against 1 on SQL01). Classifying each row against `System.Group`, because only the target is checked (spec FR-004).

## R5 Alerts, events and task runs: one recursive read each

**Decision**: each of these three sources makes one read from the target with the window in the criteria. It uses `TraversalDepth.Recursive` when the set has more than one object, and `OneLevel` otherwise. It then keeps only the rows whose object is in the set.

| Source | Read | Criteria |
|---|---|---|
| alerts | `GetPartialMonitoringAlertReader(targetId, criteria, depth, null, properties)` with `Id`, `Name`, `Parameters`, `Severity`, `Priority`, `ResolutionState`, `TimeRaised`, `TimeResolved`, `MonitoringObjectId`, `MonitoringObjectDisplayName` and `LastModified` | `(TimeRaised >= 'from' AND TimeRaised <= 'to') OR (TimeResolved >= 'from' AND TimeResolved <= 'to')` |
| events | `GetMonitoringEventReader(targetId, criteria, depth)` | `TimeGenerated >= 'from' AND TimeGenerated <= 'to'`, the same field the entry is placed by |
| tasks | `TaskRuntime.GetTaskResults(targetId, criteria, depth)` | `TimeScheduled >= 'from' AND TimeScheduled <= 'to'` |

**Evidence**:
- C03 proved alerts by object with `Recursive`.
- C34 proved events by object and by a host's contained objects, with `TimeGenerated` filtered in SCOM independently of `TimeAdded`.
- C20 proved the task criteria with `GetTaskResults(TaskResultCriteria)`.
- The `Recursive` traversal follows containment (C11 OBJ-HOST-03 and C03). It returns at least the hosting set, so filtering on the client gives exactly the set for both families.

**Lab check L3**: the task overload with an instance and traversal is new to this codebase. L3 also confirms that `TimeResolved` and `TimeGenerated` are accepted in criteria. If the task overload is refused, the fallback is `GetTaskResults(new TaskResultCriteria(...))` with `TargetObjectId = '<id>' OR ...` in chunks of 100 IDs, as SquaredUp chunks alert lookups.

**Rejected**:
- Criteria with a list of object IDs as the first choice. It is unproven for events and tasks, and the recursive read is proven.
- One read per object. With up to 500 objects, that is up to 500 calls.

**Cost**: rows for containment-only objects, such as a SQL engine under `hosting`, are read and dropped. For events this counts against the scan cap ([R6](#r6-events)).

## R6 Events

**Decision**:
- **The read**: as C34 reads, with `BufferSize` 250, stopping at the scan cap. Each `Read()` checks the call's cancellation token, so the source stops within one batch after its time limit ([R10](#r10-parallel-reads-and-the-time-limit)).
- **Entry fields**: `TimeGenerated` is the entry's time, and `TimeAdded` is `timeStored`. `Number`, `PublisherName` (as `publisher`) and `Level` (SCOM's text) are kept.
- **Message**: `Description` is cut to 1,000 characters without splitting a surrogate pair (story 005's three lines, repeated), with `messageCut` set.
- **Scan cap**: **2,000 events** per read, C34's verified default, chosen by the owner in the third clarify round (spec FR-006). Its one definition is `TimelineLimits.EventScanCap`. When the scan reaches it, `total`, `coveredFrom` and `coveredTo` are left out, the status is `cutShort`, and the reason says the scan reached its cap and asks for a narrower window.

**Evidence**:
- C34 recorded the scan cap and the reader's largest `BufferSize` (10,000).
- The perf suggestions (Area 8) found that the first `Read()` fills a whole batch, so a smaller buffer lets an early stop work.
- C34 found SCOM's row order is not by time, so a capped scan cannot promise the entries nearest the anchor. The `cutShort` reason says so.

**Rejected**: `GetPartialMonitoringEventReader`, which is unproven here, and windowing on `TimeAdded`, because the entry is placed at when the event happened (spec FR-002).

## R7 Health changes

**Decision**:
- **Which objects**: only objects in the set whose `StateLastModified` is at or after `window.from` are read. An object whose health last changed before the window cannot have a change in it.
- **The reads**: the source batch-loads those objects with `EntityObjects.GetObjectReader<PartialMonitoringObject>(ids, new ObjectQueryOptions())`, so it holds its own SDK instances ([R10](#r10-parallel-reads-and-the-time-limit)). For each object it calls `GetMonitoringStates(monitors)`, with `monitors` typed `IEnumerable<ManagementPackMonitor>` so that the current overload is chosen ([compile check](#research--009-what-happened-to-this-object)), then `GetStateChangeEvents()` on that state.
- **Kept**: changes with `TimeGenerated` in the window, mapped through `ObjectOperations.Words`. A state with no row (`Id` null) has no changes.
- **The top monitor**: `System.Health.EntityState`, looked up on each call with `Monitoring.GetMonitors(new ManagementPackMonitorCriteria("Name = 'System.Health.EntityState'"))` ([R11](#r11-caching)).

**Evidence**:
- C08 ObjectStateLastModified found `StateLastModified` equal to the newest `EntityState` change's `TimeGenerated` on all 4 fixture objects.
- C13 StateChangeHistory found `GetStateChangeEvents()` takes no filter.
- Story 007 reads the same changes through `GetStateHierarchy()`. That returns the whole tree (126 nodes on a management server), where `GetMonitoringStates` returns one state.
- `GetObjectReader<PartialMonitoringObject>(ICollection<Guid>, ...)` is the batch load in SquaredUp's and the SaaS connector's code (perf suggestions, Area 2).

**Rejected**: reading every object's history. Each read fetches every retained change, and most objects have none in the window.

## R8 Maintenance

**Decision**:
- **Which objects**: objects in the set that are in maintenance now, or whose `MaintenanceModeLastModified` is at or after `window.from`.
- **The reads**: they are batch-loaded as in R7. Each object's `GetMaintenanceWindowHistory()` is read under `#pragma warning disable CS0618`, with a comment naming C23 (there is no other history read).
- **Kept**: windows that overlap the window. A row whose end is before its start, which C23 saw once, is an empty interval and is dropped.
- **Entries**:
  - `maintenanceStarted` at `StartTime` and `maintenanceEnded` at `EndTime`, when each falls in the window.
  - `maintenanceOngoing` at `window.from`, for a window that started before it and had not ended by then.
- **Merging**: windows with the same start, end (or none) and comments merge into one entry with `objects`, ordered by display name (owner, clarify round 2).
- **Fields**: `reason` as SCOM names it, `comments` (left out when empty), `user`, `start` and `scheduledEnd`, mapped as `ScomValues.ToWindowInfo` maps a window.

**Evidence**:
- C23 found the history read returns an object's whole stored history (50 rows in 431 ms), with ended and open windows.
- One recursive maintenance gives each object its own identical row.
- `MaintenanceModeLastModified` moved on every start, update and stop. It is null for an object never in maintenance.

**Lab check L4**: whether a window that runs to its scheduled end also moves `MaintenanceModeLastModified`. If it does not, the filter becomes "the stamp is not null", which reads every object that was ever in maintenance.

## R9 Task runs

**Decision**:
- **The read**: R5's read. `taskName` is the task's display name, else its name, from `TaskConfiguration.GetTask(TaskId)`, cached per task ID as configuration. A task SCOM no longer has gives its ID as text.
- **Fields**: `status` is the `Runtime.TaskStatus` name, any of its 11 values, unchanged. Every row gives `taskRun` whatever its status, so the extra values need no mapping. `submittedBy` is as SCOM records it. `started` and `finished` are left out when null.
- **Not returned**: task output and error text (spec, out of scope).

**Evidence**:
- C20 TaskRunCandidates found that runs accumulate across callers, including SCOM's internal reset and recalculate tasks. Those are returned like any other run.
- C18 GetTaskDefinition proved `GetTask(Guid)`.
- `ManagementGroup.TaskRuntime` is `Runtime.ITaskRuntimeManagement`, in Microsoft.EnterpriseManagement.Runtime.dll, so the Adapter needs that reference (offline reflection and compile check, 2026-11-19).

## R10 Parallel reads and the time limit

**Decision**: inside the one `UseManagementGroup` callback, in two phases:

1. **One after another**: the anchor, the target, the group check and the object set.
2. **Together**: one `Task.Run` per requested source (at most five), all sharing one `CancellationTokenSource` and one deadline at start + 30 seconds. The callback waits on each task until the deadline. A finished task gives its result, or `failed` with its exception's message. A task still running at the deadline is `timedOut`, its token is cancelled, and the callback returns without it.

No SDK object crosses threads. The object-set read hands each source plain IDs and stamps, and the state and maintenance sources each batch-load their own instances.

**Evidence**:
- Our other products make concurrent SDK calls on one `ManagementGroup`. ConnectionCenter uses up to 5, and its note says "only degree 5 has been verified against a live management group". The SaaS connector uses 15 (perf suggestions, cross-cutting techniques).
- `UseManagementGroup` takes no lock (`AuthorisedScomConnection`), so tool calls are already concurrent on one connection.
- The constitution says cached SDK objects "are not assumed to be thread-safe". Sharing none avoids the question.

**Lab check L6**: the happy-path call itself, with all five sources running together and none failing. The proof records the call time against the sum of L3's single reads.

**Exception**: a timed-out read that is a single SDK call cannot be interrupted. It runs on its thread until SCOM answers, and its result is dropped. This outlives the callback ([plan, Complexity Tracking](plan.md#complexity-tracking)). The event read stops within one batch.

**Rejected**: waiting for every source, which is what the owner's 30-second limit replaces. Running the sources one after another, which makes the call take the sum of the reads.

## R11 Caching

**Decision**: the area's existing `ConcurrentDictionary` `Cache` (story 003) holds timed entries, each a value with its read time. A lookup treats an entry older than its maximum age as missing, and each call first sweeps out expired timeline entries. `ClearCache()` empties the dictionary, so it drops everything (constitution 1.5.0). Each call first checks `Connection.IsConnected` and calls `ClearCache()` when it is false. Connection recovery also clears all caches ([story 028](../../docs/028-connection-recovery.md)).

| Key | Value | Maximum age |
|---|---|---|
| `config:task:<id>` | the task's name | 1,800 s |
| `timeline:<alert or object>:<id>:<children>:<hours>` | the window, the target and the object set as plain values, and per source: status, total, whether the read was complete, its cut reason, the read time and the entries returned (the selection for the `limit` asked) | 600 s |

Other configuration (the group class, the two relationship classes and the top monitor) is looked up on each call. The SDK's own configuration cache serves repeats on this connection, which keeps the SDK default `CacheMode.Configuration`. Story 007's R3 does the same for the hosting class. Caching those lookups here would mean holding SDK objects, which the constitution's cache rule keeps out, or holding IDs that still need the same lookup to use.

A call within 600 seconds with the same key reuses the window (FR-008). Each requested source is handled like this:

| Cached state of the source | Call's `limit` | Result |
|---|---|---|
| Not cached | any | Read for the cached window and added |
| Cached | same or smaller | Served from the cache: the entries nearest the anchor. A `cutShort` source stays `cutShort`, with its `total` and `reason` |
| Cached, read complete (not `cutShort`) | larger | Served from the cache, because nothing more exists |
| Cached, `cutShort` | larger | Read again for the same window, replacing the cached entry, with a new `readAt` |
| `failed` or `timedOut` | any | Never cached, so the next call reads it again |

**Evidence**:
- Story 003 also used the dictionary, but because it had no single-item lookup ([story 003 research](../003-resolution-states/research.md)). It is not evidence for this choice. The task-name cache is a single-item lookup, so the dictionary is recorded as an exception in the plan, justified by the next point.
- Constitution 1.5.0 requires `ClearCache()` to drop cached state, and `ClearCache()` only clears the dictionary.
- `IsConnected` is a live check. By reflection on the installed 2022 SDK, `ManagementGroup.IsConnected` calls the SDK service's `IsAlive()` on the open channel, and returns false when that call throws. It costs one round trip per call. A dropped connection reading false has not been seen in the lab (spec SC-003).
- Owner answers in the spec's Clarifications: cache only what a call returned, and read a cut-short source again for a larger `limit`.

**Rejected**: `MemoryCache`. `ClearCache()` is not virtual, so the area could not clear it ([plan, Complexity Tracking](plan.md#complexity-tracking)). Caching every matched entry, which goes beyond option C, which the owner rejected.

## R12 Choosing and ordering entries

**Decision**: each source collects every entry in the window that it read.
- **Selection**: it keeps the `limit` entries nearest the anchor, which is the alert's raise time or `now`. Distance is `|time − anchor|`, with ties broken by later time, then entry ID.
- **Summary**:
  - `returned` is the number kept.
  - `total` is the number matched, left out when the event scan reached its cap.
  - When entries were left out, `cutShort` with `coveredFrom` and `coveredTo` as the earliest and latest kept times. Because the kept entries are the nearest, none was left out after the first and before the last. When the event scan reached its cap, both are left out, because unscanned events may fall between them.
- **Merge**: the kept entries of all sources are merged newest first. Ties are ordered by source name, then entry ID.
- **Entry IDs**, each unique within its source:
  - alerts: the alert ID and `raised` or `resolved`;
  - events: the event ID;
  - health changes: the state change event's ID;
  - task runs: the task result ID;
  - maintenance: the first object's ID, the start time and the kind.

**Rejected**:
- An alert ID alone, or a maintenance window's object and start alone, as the entry ID. One alert gives a raised and a resolved entry, and one window gives a started and an ended entry, so the IDs would not break ties.
- An `objectAdded` entry at `firstAdded`. The owner asked for a one-line first-added date, which `target.object.firstAdded` gives. An entry would need a sixth source name that `include` does not list and no test checks.

## R13 Time rules

**Decision**: every SCOM time goes through `ScomValues.AsScomUtc`:
- event `TimeGenerated` and `TimeAdded`;
- task `TimeScheduled`, `TimeStarted` and `TimeFinished`;
- state change `TimeGenerated`;
- maintenance times;
- the alert's `TimeRaised` and `TimeResolved`;
- the object's `TimeAdded`.

**Evidence**: C34 found event times come back with `Kind = Unspecified`, and `TimeGenerated` equalled the event's `+00:00` instant. C20 found the same for task times. Both runs were at UTC+0, so a non-UTC server is not verified.

**Lab check L5**: the fixture event's and task run's recorded times, against the owner's own UTC note of when they were made.

## R14 Input and errors

**Decision**: the Host validates before reaching SCOM, and each failure is an `error` saying what is allowed:
- exactly one of `alertId` and `objectId`, a well-formed GUID;
- `hours` 1 to 168;
- `children` one of `hosting`, `containment` or `none`;
- `include` values from the five source names, with none repeated (an empty list counts as left out, so all five are read);
- `limit` 1 to 200.

The not-found texts are in [R2](#r2-the-anchor-and-the-target). A missing SDK gives `ScomSdkResolver.NotFoundMessage`, and any other exception gives its message, as in `ObjectTools`.

**Rejected**: accepting duplicate `include` values silently. They are a caller mistake, and an error says so.

## R15 Fixture

**Decision**:
- **What the owner makes**: the five fixture entries are made by hand in the lab, using the console or the Operations Manager PowerShell module. Quickstart step 1 lists them.
- **Recording**: a read-only script, `specs/009-object-timeline/tests/Get-TimelineFixture.ps1`, then reads each one back from SCOM and writes `tests/fixtures/local/expected-object-timeline.json` ([format](../../tests/fixtures/README.md#object-timeline)).

**Finding (owner agreed, 2026-11-19)**: the fixture alert's object is the timeline's target, and `hosting` covers only that object and what it hosts. So every other fixture entry must be on the alert's object or an object it hosts, not just anywhere on the computer. The clarify answer's "on the computer or an object it hosts" held only when the alert was raised on the computer object itself. The spec's Fixture bullet now says this. **Lab check L1** picks the route: an alert on AGENT01's Windows Computer, or a hosted object such as its health service that can carry all five entries. The target's 24-hour event read must stop short of the 2,000-event scan cap, or the scan may miss the fixture event ([R6](#r6-events)).

**L1 outcome (owner's choice, 2026-11-19)**: no AGENT01 route carries all five. Since October, no alert was raised on AGENT01's Windows Computer or its health service; the only alerts in its hosting set are on the Checkout API endpoint, and nothing collects events on that endpoint. The HealthService 1215 event that maintenance logs is on the health service, which the endpoint does not host. So the fixture uses `Cookdown.Lab.Fixtures.Computer01` (`c49def51-27a9-740c-80c0-837c82bff50f`), an unhosted lab pack object. Its pack raises a rule alert on SDK event 9001 and collects every SDK event sent to it (`CollectSdkEvents`), its `SdkEventHealth` monitor gives health changes on events 9101 and 9100, and the **Get Monitor State** task targets `System.Entity`, so it runs on any object. All five entries are on the target itself.

**Rejected**: a script that makes the lab writes itself, as story 008's does. The alert and event route is not known until L1. Maintenance and a task run are two console actions. **Superseded (2026-11-19, owner's request)**: once L1 fixed the route, the owner asked for the writes to be scripted through the SDK, so `tests/Set-TimelineFixture.ps1` makes them (`-Phase Start`, then `-Phase Finish`). `Start-SCOMTask` would not run without `-TaskCredentials` here, so the script submits the task with `ManagementGroup.TaskRuntime.SubmitTask`, which uses the default action account.

## R16 Lab check outcomes

Use the fixture recorder to check the alert target and hosted objects. Compare hosting and containment, exercise all five sources, and check whether the event scan reaches its 2,000-row cap. The SDK can return UTC ticks with an unspecified kind. Compare maintenance end times with the last-modified stamp and measure the parallel reads on this lab. Follow the [quickstart](quickstart.md) and keep the outputs local.
