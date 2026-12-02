# Contract: `scom_get_object`

**Reader**: the implementer and the test-script author. Requirements are in the [spec](../spec.md). This page fixes the listing, the shapes and the reads.

## Listing

| Field | Value |
|---|---|
| Name | `scom_get_object` |
| Title | `Get one object` |
| Annotations | read-only, idempotent, not open-world, structured content |
| Description | Read current health and maintenance plus retained top-monitor history for one monitored object GUID. Use scom_get_object_health_tree to follow unhealthy monitor branches. For usage and examples, call scom_get_help with this tool's name. |
| Input | `objectId` (string, required): the object's GUID, for example an alert's `source.id`. |
| Input | `historyLimit` (integer, optional): most health changes to return, 1 to 50. Default: 10. |

The numbers 10 and 50 in both descriptions are literal text that must equal `ObjectHistory.DefaultLimit` and `ObjectHistory.MaximumLimit` ([plan, Complexity Tracking](../plan.md#complexity-tracking)).

## Result

Exactly one of `object` or `error` is present. Null members are left out.

```jsonc
{
  "object": {
    "id": "<guid>",
    "displayName": "DC01",
    "name": "<name>",                     // name, path and fullName left out when SCOM has none
    "path": "DC01.scomlab.test",
    "fullName": "<full name>",
    "classes": [                          // left out when unavailable
      { "id": "<guid>", "name": "<class Name>", "displayName": "<class DisplayName>" }   // displayName left out when empty
    ],
    "host": { "id": "<guid>", "displayName": "DC01.scomlab.test" },   // left out when hosted by nothing or unavailable
    "isAvailable": true,
    "health": {
      "state": "Warning",                 // Healthy | Warning | Critical | Not monitored | "<n>"
      "stateLastModified": "2026-11-14T18:04:41.460Z",   // left out when SCOM has none
      "aggregates": [                     // left out when unavailable
        { "name": "System.Health.AvailabilityState", "displayName": "Availability", "state": "Healthy" },
        { "name": "System.Health.ConfigurationState", "displayName": "Configuration", "state": "Warning" }
      ]
    },
    "maintenance": {
      "inMaintenance": false,
      "window": {                         // story 006's shape; left out when not in maintenance, when SCOM has no current window, or when unavailable
        "startTime": "2026-11-18T10:00:00.000Z",
        "scheduledEndTime": "2026-11-18T11:00:00.000Z",
        "reason": "PlannedOther",         // Reason.ToString()
        "comments": "<comments>",         // left out when empty
        "user": "<account>",
        "lastModified": "2026-11-18T10:00:01.000Z"
      }
    },
    "history": {                          // left out when unavailable
      "monitor": { "name": "System.Health.EntityState", "displayName": "Entity Health" },
      "changes": [                        // newest first, at most historyLimit; empty when none retained
        { "timeGenerated": "2026-11-14T18:04:41.460Z", "oldState": "Healthy", "newState": "Warning" }
      ],
      "truncated": false
    },
    "unavailable": [                      // left out when every read succeeded
      { "part": "host", "reason": "<failure message>" }
    ]
  }
}
```

```json
{ "error": "No object has ID <alert GUID>." }
```

Other `error` texts are in [research R8](../research.md#r8-input-and-errors).

## Types

New types are in Core under `Objects/`, immutable, with no SDK types. The window reuses story 006's `Core/Maintenance/MaintenanceWindowInfo` ([006 contract](../../006-maintenance-overview/contracts/scom_list_maintenance.md#types)). Every member that may be null is a constructor parameter with a `null` default, so the MCP SDK's output schema does not mark it required.

| Type | Members |
|---|---|
| `ObjectDetail` | `Id`, `DisplayName`, `Name?`, `Path?`, `FullName?`, `Classes?` (list of `ObjectClassRef`), `Host?` (`ObjectRef`), `IsAvailable`, `Health` (`ObjectHealth`), `Maintenance` (`ObjectMaintenance`), `History?` (`ObjectHistory`), `Unavailable?` (list of `UnavailablePart`) |
| `ObjectClassRef` | `Id`, `Name`, `DisplayName?` |
| `ObjectRef` | `Id`, `DisplayName` |
| `ObjectHealth` | `State`, `StateLastModified?` (UTC), `Aggregates?` (list of `AggregateState`: `Name`, `DisplayName?`, `State`) |
| `ObjectMaintenance` | `InMaintenance`, `Window?` (story 006's `MaintenanceWindowInfo`: `StartTime`, `ScheduledEndTime`, `LastModified` (UTC), `Reason`, `Comments?`, `User`) |
| `ObjectHistory` | `Monitor` (`MonitorRef`: `Name`, `DisplayName?`), `Changes` (list of `HealthChange`: `TimeGenerated` (UTC), `OldState`, `NewState`), `Truncated`; `const int DefaultLimit = 10`, `const int MaximumLimit = 50` (the one definition of each) |
| `UnavailablePart` | `Part`, `Reason`; constants `Classes = "classes"`, `Host = "host"`, `MaintenanceWindow = "maintenanceWindow"`, `Aggregates = "aggregates"`, `History = "history"` |

The Host wraps the result in `ObjectDetailResult { Object?, Error? }` in `Tools/ObjectTools.cs`, as `AlertDetailResult` does, with JSON names `object` and `error`.

## Adapter

`IObjectOperations.GetObject(Guid id, int historyLimit)` returns `ObjectDetail?`, null when SCOM has no such object. It throws `ArgumentOutOfRangeException` for a `historyLimit` outside 1 to `ObjectHistory.MaximumLimit`. Nothing is cached. `ManagementGroupConnection.Objects` exposes the area.

### SDK reads

All inside the `UseManagementGroup` callback, in this order ([research](../research.md)):

| Part | Read | Expected outcome that is not a failure |
|---|---|---|
| object | `EntityObjects.GetObject<PartialMonitoringObject>(id, new ObjectQueryOptions())` | `ObjectNotFoundException` → null (not found) |
| `classes` | `GetMostDerivedClasses()` on the object | — |
| `host` | `EntityTypes.GetRelationshipClass(SystemRelationship.Hosting)`, then `EntityObjects.GetRelationshipObjectsWhereTarget<EnterpriseManagementObject>(id, hosting, DerivedClassTraversalDepth.Recursive, TraversalDepth.OneLevel, new ObjectQueryOptions())`, ignoring `IsDeleted` rows | no rows → no `host` |
| `maintenanceWindow` | only when `InMaintenanceMode`: `GetMaintenanceWindow()` on the object, mapped by `ScomValues.ToWindowInfo` | `ObjectNotFoundException` → no `window` |
| `aggregates`, `history` | `GetStateHierarchy()` on the object; root `ChildNodes` for aggregates; root `Item.GetStateChangeEvents()` for history | root state `Id` null → empty `changes`, no events call |

An exception in a part other than the object read puts that part in `unavailable` ([research R6](../research.md#r6-partial-failure)). A failed `GetStateHierarchy()` puts both `aggregates` and `history` there.
