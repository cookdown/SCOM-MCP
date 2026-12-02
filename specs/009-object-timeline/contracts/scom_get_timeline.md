# Contract: `scom_get_timeline`

**Reader**: the implementer and the test-script author. Requirements are in the [spec](../spec.md). This page fixes the listing, the shapes and the reads.

## Listing

| Field | Value |
|---|---|
| Name | `scom_get_timeline` |
| Title | `Get one object's timeline` |
| Annotations | read-only, idempotent, not open-world, structured content |
| Description | Read a bounded multi-source timeline around an alert or up to now for an object. Check per-source status and readAt. For usage and examples, call scom_get_help with this tool's name. |

Inputs:

| Input | Type | Required | Meaning |
|---|---|---|---|
| `alertId` | string | one of the two | The alert's GUID |
| `objectId` | string | one of the two | The monitored object's GUID, for example an alert's `source.id` |
| `hours` | integer | no | The window size, 1 to 168. Default 24. |
| `children` | string | no | `hosting`, `containment` or `none`. Default `hosting`. |
| `include` | array of string | no | Any of `alerts`, `events`, `stateChanges`, `maintenance` and `tasks`, none repeated. Default, or an empty list: all five. |
| `limit` | integer | no | The most entries per source, 1 to 200. Default 50. |

The numbers in the description are literal text that must equal the named definitions in `TimelineLimits` ([plan, Complexity Tracking](../plan.md#complexity-tracking)).

## Result

Exactly one of `timeline` or `error` is present. Null members are left out.

```jsonc
{
  "timeline": {
    "target": {
      "alertId": "<guid>",                          // only when the call gave one
      "object": { "id": "<guid>", "displayName": "<DisplayName>", "path": "<Path>", "firstAdded": "2026-11-12T14:23:01Z" },   // path left out when empty
      "children": "hosting",
      "readAsGroup": true,                          // only for a group read as itself
      "objectCount": 19,
      "objectsCut": true                            // only when the set reached 500
    },
    "window": { "from": "2026-11-18T10:00:00Z", "to": "2026-11-19T10:00:00Z" },
    "sources": [
      { "name": "alerts", "status": "complete", "returned": 2, "total": 2, "readAt": "2026-11-19T10:00:01Z" },
      { "name": "events", "status": "cutShort", "returned": 50,
        "readAt": "2026-11-19T10:00:03Z", "reason": "The event scan reached its cap of 2,000 events, so the total is unknown and the entries may not be the nearest. Ask for a narrower window." },
      { "name": "stateChanges", "status": "none", "returned": 0, "total": 0, "readAt": "2026-11-19T10:00:01Z" },
      { "name": "maintenance", "status": "complete", "returned": 2, "total": 2, "readAt": "2026-11-19T10:00:02Z" },
      { "name": "tasks", "status": "timedOut", "returned": 0, "reason": "The read did not finish within 30 seconds." }
    ],
    "entries": [
      { "time": "2026-11-19T09:58:02Z", "source": "events", "kind": "event", "object": { "id": "<guid>", "displayName": "<name>" },
        "number": 7036, "publisher": "Service Control Manager", "level": "Information", "message": "<description>", "messageCut": false, "timeStored": "2026-11-19T09:58:20Z" },
      { "time": "2026-11-19T09:40:00Z", "source": "maintenance", "kind": "maintenanceEnded",
        "objects": [ { "id": "<guid>", "displayName": "<name>" }, { "id": "<guid>", "displayName": "<name>" } ],
        "reason": "PlannedOther", "comments": "Cookdown story 009 fixture", "user": "<DOMAIN\\user>", "start": "2026-11-19T09:35:00Z", "scheduledEnd": "2026-11-19T09:40:00Z" },
      { "time": "2026-11-19T09:31:10Z", "source": "alerts", "kind": "alertRaised", "object": { "id": "<guid>", "displayName": "<name>" },
        "alertId": "<guid>", "name": "<alert Name>", "severity": "Error", "priority": "Normal", "resolutionState": { "code": 0, "name": "New" } },
      { "time": "2026-11-19T09:31:05Z", "source": "stateChanges", "kind": "healthChange", "object": { "id": "<guid>", "displayName": "<name>" },
        "oldState": "Healthy", "newState": "Critical" },
      { "time": "2026-11-19T09:20:00Z", "source": "tasks", "kind": "taskRun", "object": { "id": "<guid>", "displayName": "<name>" },
        "taskName": "Ipconfig", "status": "Succeeded", "submittedBy": "<DOMAIN\\user>", "started": "2026-11-19T09:20:01Z", "finished": "2026-11-19T09:20:04Z" },
      { "time": "2026-11-18T10:00:00Z", "source": "maintenance", "kind": "maintenanceOngoing", "object": { "id": "<guid>", "displayName": "<name>" },
        "reason": "PlannedOther", "user": "<DOMAIN\\user>", "start": "2026-11-17T20:00:00Z", "scheduledEnd": "2026-11-18T20:00:00Z" }
    ]
  }
}
```

```json
{ "error": "No object has ID <alert GUID>." }
```

The other `error` texts are in [research R2](../research.md#r2-the-anchor-and-the-target) and [R14](../research.md#r14-input-and-errors). The rules for selecting and ordering entries are in [R12](../research.md#r12-choosing-and-ordering-entries). The cache is described in [R11](../research.md#r11-caching).

## Types

The new types are in Core under `Timeline/`. They are immutable and hold no SDK types. Every member that may be null is a constructor parameter with a `null` default, so the MCP SDK's output schema does not mark it required.

| Type | Members |
|---|---|
| `TimelineLimits` | The one definition of each value: `DefaultHours = 24`, `MinimumHours = 1`, `MaximumHours = 168`, `DefaultLimit = 50`, `MaximumLimit = 200`, `MaximumMessageLength = 1000`, `EventScanCap = 2000`, `MaximumObjects = 500`, `SourceTimeLimitSeconds = 30`, `CacheSeconds = 600` |
| `TimelineRequest` | `AlertId?`, `ObjectId?`, `Hours`, `Children`, `Sources` (list of source names), `Limit`, `NowUtc` |
| `TimelineLookup` | `Timeline?` (`TimelineResult`), `NotFound?` (the error text). Exactly one is set. |
| `TimelineResult` | `Target` (`TimelineTarget`), `Window` (`TimelineWindow`), `Sources` (list of `TimelineSourceSummary`), `Entries` (list of `TimelineEntry`) |
| `TimelineTarget` | `AlertId?`, `Object` (`TimelineObject`), `Children`, `ReadAsGroup?`, `ObjectCount`, `ObjectsCut?`; constants `Hosting = "hosting"`, `Containment = "containment"`, `None = "none"` |
| `TimelineObject` | `Id`, `DisplayName`, `Path?`, `FirstAdded` |
| `TimelineWindow` | `From`, `To` |
| `TimelineSourceSummary` | `Name`, `Status`, `Returned`, `Total?`, `CoveredFrom?`, `CoveredTo?`, `ReadAt?`, `Reason?`; constants `Complete`, `CutShort`, `None`, `Failed` and `TimedOut` (`"complete"`, `"cutShort"`, `"none"`, `"failed"`, `"timedOut"`), and the source names `Alerts`, `Events`, `StateChanges`, `Maintenance` and `Tasks` (`"alerts"`, `"events"`, `"stateChanges"`, `"maintenance"`, `"tasks"`) |
| `TimelineEntry` | `Time`, `Source`, `Kind`, `Object?` (story 007's `ObjectRef`), `Objects?` (list of `ObjectRef`). Then the fields of each kind, all optional:<br>• alerts: `AlertId?`, `Name?`, `Severity?`, `Priority?`, `ResolutionState?` (story 004's `ResolutionStateRef`)<br>• events: `Number?`, `Publisher?`, `Level?`, `Message?`, `MessageCut?`, `TimeStored?`<br>• health changes: `OldState?`, `NewState?`<br>• maintenance: `Reason?`, `Comments?`, `User?`, `Start?`, `ScheduledEnd?`<br>• task runs: `TaskName?`, `Status?`, `SubmittedBy?`, `Started?`, `Finished?`<br>Kind constants: `alertRaised`, `alertResolved`, `event`, `healthChange`, `maintenanceStarted`, `maintenanceEnded`, `maintenanceOngoing`, `taskRun`. |

The Host wraps the lookup in `TimelineToolResult { Timeline?, Error? }` in `Tools/TimelineTools.cs`, as `ObjectDetailResult` does, with JSON names `timeline` and `error`.

## Adapter

`ITimelineOperations.GetTimeline(TimelineRequest)` returns a `TimelineLookup`. `ManagementGroupConnection.Timeline` exposes the area. Every read below happens inside the `UseManagementGroup` callback ([research](../research.md)).

| Phase | Part | Read | Expected outcome that is not a failure |
|---|---|---|---|
| 1 | anchor | `GetPartialMonitoringAlertReader(criteria "Id = '<id>'", null, [Id, MonitoringObjectId, TimeRaised, LastModified])` | no row → not found |
| 1 | target | `EntityObjects.GetObject<PartialMonitoringObject>(id, new ObjectQueryOptions())` | `ObjectNotFoundException` → not found |
| 1 | group check | `EntityTypes.GetClass(SystemClass.Group)`, then `IsInstanceOf` | — |
| 1 | object set | `EntityTypes.GetRelationshipClass(SystemRelationship.Hosting or .Containment)`, then `GetRelationshipObjectsWhereSource<PartialMonitoringObject>(id, relationship, DerivedClassTraversalDepth.Recursive, TraversalDepth.Recursive, options)` and the reachability walk | no rows → the target alone |
| 2 | alerts | `GetPartialMonitoringAlertReader(targetId, criteria, depth, null, properties)` ([R5](../research.md#r5-alerts-events-and-task-runs-one-recursive-read-each)) | no rows → `none` |
| 2 | events | `GetMonitoringEventReader(targetId, criteria, depth)`, `BufferSize` 250, scan cap 2,000 ([R6](../research.md#r6-events)) | no rows → `none` |
| 2 | stateChanges | `Monitoring.GetMonitors(criteria "Name = 'System.Health.EntityState'")`, `GetObjectReader<PartialMonitoringObject>(ids, options)`, then `GetMonitoringStates(monitors)`, with `monitors` typed `IEnumerable<ManagementPackMonitor>` (an array picks the `[Obsolete]` overload), and `GetStateChangeEvents()` per object ([R7](../research.md#r7-health-changes)) | no object changed since `window.from` → `none` with no per-object read |
| 2 | maintenance | `GetObjectReader<PartialMonitoringObject>(ids, options)`, then `GetMaintenanceWindowHistory()` per object ([R8](../research.md#r8-maintenance)) | no object in or changed since `window.from` → `none` with no per-object read |
| 2 | tasks | `TaskRuntime.GetTaskResults(targetId, criteria, depth)`, then `TaskConfiguration.GetTask(taskId)` (cached) ([R9](../research.md#r9-task-runs)) | `GetTask` not found → the task ID as `taskName` |

`depth` is `Recursive` when the object set has more than one object, otherwise `OneLevel`. Every phase 2 read keeps only rows whose object is in the set and whose time is in the window. A phase 1 failure is the call's `error`. A phase 2 exception makes its source `failed`, and a phase 2 read still running at 30 seconds makes it `timedOut` ([R10](../research.md#r10-parallel-reads-and-the-time-limit)).
