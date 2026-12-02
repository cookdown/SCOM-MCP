# Contract: `scom_list_maintenance`

The [first-release operator read contracts](../../../docs/operator-read-contracts.md#maintenance) extend this donor baseline.

**Reader**: the implementer and the test-script author. Requirements are in the [spec](../spec.md); this page fixes the listing, the shapes and the read.

## Listing

| Field | Value |
|---|---|
| Name | `scom_list_maintenance` |
| Title | `List objects in maintenance` |
| Annotations | read-only, idempotent, not open-world, structured content |
| Description | List objects currently in maintenance and their windows, including recursive coverage. For usage and examples, call scom_get_help with this tool's name. |
| Input | `limit` (integer, optional): most objects to return, 1 to 200. Default: 25. |

The numbers in the description and the input description repeat `MaintenanceObjectList.DefaultLimit` and `MaximumLimit` ([plan, complexity tracking](../plan.md#complexity-tracking)).

## Result

Exactly one of `objects` or `error` is present. Null members are left out.

```jsonc
{
  "limit": 25,
  "total": 36,
  "truncated": true,
  "objects": [
    {
      "id": "<guid>",
      "displayName": "<object display name>",
      "path": "<object path>",                       // left out when none
      "class": { "id": "<guid>", "displayName": "<class display name>" },   // displayName left out when unreadable
      "maintenanceLastModified": "2026-11-18T14:02:11.000Z",   // left out when SCOM has none
      "windowFound": true,
      "window": {                                   // left out when windowFound is false
        "startTime": "2026-11-18T14:02:10.000Z",
        "scheduledEndTime": "2026-11-18T16:02:10.000Z",
        "reason": "PlannedOther",
        "comments": "<SCOM text>",                  // left out when none
        "user": "<account>",
        "lastModified": "2026-11-18T14:02:11.000Z"
      }
    }
  ]
}
```

```json
{ "error": "limit must be from 1 to 200." }
```

Times are UTC ISO 8601 with `Z` ([research R5](../research.md#r5-times)). Rows are ordered by `maintenanceLastModified` newest first (null last), then `displayName` (ordinal), then `id`.

## Types

The new types are in Core under `Maintenance/`. They are immutable and hold no SDK types.

| Type | Members |
|---|---|
| `MaintenanceObjectList` | `Limit`, `Total`, `Truncated`, `Objects` (`IReadOnlyList<MaintenanceObject>`); `const int DefaultLimit = 25`, `const int MaximumLimit = 200` (the one definition of each) |
| `MaintenanceObject` | `Id`, `DisplayName`, `Path?`, `Class` (`MaintenanceClassRef`: `Id`, `DisplayName?`), `MaintenanceLastModified?` (UTC), `WindowFound`, `Window?` (`MaintenanceWindowInfo`) |
| `MaintenanceWindowInfo` | `StartTime`, `ScheduledEndTime`, `LastModified` (UTC), `Reason`, `Comments?`, `User` |

`MaintenanceClassRef` mirrors story 005's `AlertClassRef` rather than reusing it, so that story 005's types stay unchanged ([research R6](../research.md#r6-a-new-maintenance-area-not-a-change-to-the-alert-area)).

The Host wraps the result in `MaintenanceListResult { Limit?, Total?, Truncated?, Objects?, Error? }` in `Tools/MaintenanceTools.cs`, as `RecentAlertsResult` does.

## Adapter

`IMaintenanceOperations.GetObjectsInMaintenance(int limit)` returns `MaintenanceObjectList`. Maintenance is state and is never cached. All of this happens inside the `UseManagementGroup` callback:

1. Scan ([R1](../research.md#r1-the-scan-every-flagged-object-default-query-options)).
2. Sort and cut ([R2](../research.md#r2-order-and-cut)).
3. Read each returned row's window ([R3](../research.md#r3-the-window-read)).
4. Look up each distinct class ([R4](../research.md#r4-the-class-name)).
