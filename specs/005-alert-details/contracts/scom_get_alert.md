# Contract: `scom_get_alert`

The [first-release operator read contracts](../../../docs/operator-read-contracts.md#alert-discovery-and-detail) extend this donor baseline.

**Reader**: the implementer and the test-script author. Requirements are in the [spec](../spec.md); this page fixes the listing, the shapes and the read.

## Listing

| Field | Value |
|---|---|
| Name | `scom_get_alert` |
| Title | `Get one alert` |
| Annotations | read-only, idempotent, not open-world, structured content |
| Description | Read one alert by alert GUID for its source object, raising monitor or rule, and captured trigger context. When explaining a hosted alert, read alert.source.id with scom_get_object, then read object.host.id when present. Report the host's observed health and qualify any link to the trigger. lastModified dates an alert edit. Flapping requires repeated changes in the raising monitor's state. Object history covers top-level health. For usage and examples, call scom_get_help with this tool's name. |
| Input | `id` (string, required): the alert's GUID, for example `9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e`. |

## Result

Exactly one of `alert` or `error` is present. Null members are left out.

```jsonc
{
  "alert": {
    "id": "<guid>",
    "name": "<formatted name>",
    "description": "<formatted description>",
    "severity": "Error",                 // SCOM's name, as story 004
    "priority": "Normal",
    "resolutionState": { "code": 0, "name": "New" },   // name left out when the code is not in the catalogue
    "timeRaised": "2026-11-18T09:12:03.457Z",
    "lastModified": "2026-11-18T09:40:11.120Z",
    "repeatCount": 0,
    "owner": "<owner>",                  // left out when none
    "source": {
      "id": "<guid>",
      "displayName": "<object display name>",
      "path": "<object path>",           // left out when none
      "computer": "<principal name>",    // left out when none
      "class": { "id": "<guid>", "displayName": "<class display name>" }   // displayName left out when unreadable
    },
    "raisedBy": {
      "kind": "monitor",                 // or "rule"
      "id": "<guid>",
      "name": "<workflow Name>",         // name, displayName and managementPack left out when the workflow is gone
      "displayName": "<workflow DisplayName>",
      "managementPack": { "name": "<pack Name>", "displayName": "<pack DisplayName>", "sealed": true }
    },
    "context": { "data": "<raw context, at most AlertContext.MaximumLength characters>", "truncated": false }
  }
}
```

```json
{ "error": "No alert has ID 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e." }
```

## Types

All in Core under `Alerts/`, immutable, no SDK types. `ResolutionStateRef` is story 004's, reused.

| Type | Members |
|---|---|
| `AlertDetail` | `Id`, `Name`, `Description`, `Severity`, `Priority`, `ResolutionState` (`ResolutionStateRef`), `TimeRaised`, `LastModified` (UTC), `RepeatCount`, `Owner?`, `Source` (`AlertSource`), `RaisedBy` (`AlertWorkflow`), `Context` (`AlertContext`) |
| `AlertSource` | `Id`, `DisplayName`, `Path?`, `Computer?`, `Class` (`AlertClassRef`: `Id`, `DisplayName?`) |
| `AlertWorkflow` | `Kind` (`monitor` or `rule`), `Id`, `Name?`, `DisplayName?`, `ManagementPack?` (`ManagementPackRef`: `Name`, `DisplayName?`, `Sealed`) |
| `AlertContext` | `Data`, `Truncated`; `const int MaximumLength = 8000` (the one definition of the cap) |

The Host wraps the result in `AlertDetailResult { Alert?, Error? }` in `Tools/AlertTools.cs`, as `RecentAlertsResult` does.

## Adapter

`IAlertOperations.GetAlert(Guid id)` returns `AlertDetail?`, null when SCOM has no such alert. Alerts are not cached.

### SDK columns

The partial read ([research R1](../research.md#r1-the-read-the-partial-alert-reader-filtered-on-id)) selects: `Id`, `Name`, `Parameters`, `Description`, `Context`, `Severity`, `Priority`, `ResolutionState`, `TimeRaised`, `LastModified`, `RepeatCount`, `Owner`, `IsMonitorAlert`, `RuleId`, `ProblemId`, `ClassId`, `MonitoringObjectId`, `MonitoringObjectDisplayName`, `MonitoringObjectPath`, `PrincipalName`.

Then, by `IsMonitorAlert`, `GetMonitor` or `GetRule` on the workflow ID ([R2](../research.md#r2-which-field-holds-the-raising-workflows-id)), its `GetManagementPack()`, and `EntityTypes.GetClass` on `ClassId` ([R3](../research.md#r3-workflow-management-pack-and-class)). All inside the `UseManagementGroup` callback.
