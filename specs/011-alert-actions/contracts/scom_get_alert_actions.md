# Contract: `scom_get_alert_actions`

**Reader**: the implementer and the test-script author. Requirements are in the [spec](../spec.md). This page fixes the listing, the inputs, the shapes, the texts and the Adapter members.

## Listing

| Field | Value |
|---|---|
| Name | `scom_get_alert_actions` |
| Title | `List the actions for an alert` |
| Annotations | `ReadOnly = true`, `Idempotent = true`, `OpenWorld = false`, `UseStructuredContent = true` |

**Description** (fixed text; no SCOM text appears in it):

> Discover possible actions for an alert GUID. Returns server or console routes and pack settings. Runs nothing. For usage and examples, call scom_get_help with this tool's name.

## Inputs

| Input | Type | Parameter description (fixed text) |
|---|---|---|
| `alertId` | string, required | Required. The alert's GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e. An object's ID is not an alert ID. |
| `limit` | integer | Optional. Most rows in each of the task, diagnostic and recovery lists, 1 to 200. Default: 50. |

The numbers in these texts, and in the description, repeat `AlertActionLimits` (plan, Complexity Tracking).

## Result

Exactly one of `actions` or `error` is present, and null members are left out.

```jsonc
{
  "actions": {
    "alert": {                                   // story 005's shapes
      "id": "<guid>",
      "name": "<Name>",
      "resolutionState": { "code": 0, "name": "New" },
      "raisedBy": { "kind": "monitor", "id": "<guid>", "name": "<Name>", "displayName": "<DisplayName>",
                    "managementPack": { "name": "<Name>", "sealed": false, "displayName": "<DisplayName>" } },
      "source": { "id": "<object guid>", "displayName": "<DisplayName>", "class": { "id": "<guid>", "displayName": "<DisplayName>" },
                  "path": "<Path>", "computer": "<PrincipalName>" }
    },
    "update": {
      "runWith": "scom_update_alert",
      "fields": ["comment", "resolutionState", "owner", "ticketId", "customField1", "…", "customField10", "clear"]
    },
    "reset": {                                   // monitor alerts only
      "runWith": "console",
      "consoleHint": "<fixed text>",
      "monitor": { "id": "<guid>", "name": "<Name>", "displayName": "<DisplayName>", "kind": "unit" },
      "currentState": "Critical",                // Healthy | Warning | Critical | Not monitored
      "stateLastModified": "2026-11-19T17:16:34.000Z",   // left out when SCOM holds no state row
      "available": true,
      "autoResolve": true
    },
    "recalculate": { "runWith": "console", "consoleHint": "<fixed text>", "available": true },   // monitor alerts only
    "diagnostics": {                             // monitor alerts only
      "runWith": "console", "consoleHint": "<fixed text>", "truncated": false, "total": 1,
      "items": [
        { "id": "<guid>", "name": "<Name>", "displayName": "<DisplayName>", "description": "<text>",
          "managementPack": { "name": "<Name>", "sealed": false }, "executeOnState": "Critical", "enabled": false }
      ]
    },
    "recoveries": {                              // monitor alerts only
      "runWith": "console", "consoleHint": "<fixed text>", "truncated": false, "total": 2,
      "items": [
        { "id": "<guid>", "name": "<Name>", "managementPack": { "name": "<Name>", "sealed": false },
          "executeOnState": "Critical", "resetsMonitor": true, "enabled": false },
        { "id": "<guid>", "name": "<Name>", "managementPack": { "name": "<Name>", "sealed": false },
          "afterDiagnostic": "<diagnostic guid>", "resetsMonitor": false, "enabled": false }   // chained: no executeOnState
      ]
    },
    "tasks": {
      "runWith": "console", "consoleHint": "<fixed text>", "truncated": false, "total": 1,
      "items": [
        { "id": "<guid>", "name": "<Name>", "displayName": "<DisplayName>", "description": "<text>",
          "managementPack": { "name": "<Name>", "sealed": false },
          "target": { "id": "<class guid>", "displayName": "<DisplayName>" }, "enabled": true, "timeoutSeconds": 60 }
      ]
    },
    "unavailable": [ { "part": "state", "reason": "<SCOM's message>" } ]   // left out when every part was read
  }
}
```

- **Each item**: `displayName` and `description` are left out when empty. `descriptionCut: true` is added when the description was cut at 1,000 characters, and left out otherwise.
- **Rule alerts**: `reset`, `recalculate`, `diagnostics` and `recoveries` are left out, and `raisedBy.kind` is `rule`.
- **Pack settings**: `enabled` and `autoResolve` are the pack's own values, with overrides not applied. `autoResolve` is false when the monitor has no alert settings.
- **States**: `executeOnState` and `currentState` use story 007's words: Healthy, Warning, Critical or Not monitored.
- **Times**: UTC, ending in `Z`.
- **Order**: each list by display name, or name when the display name is empty, ignoring case, then by name. Both comparisons are ordinal.
- **The rules** for `available`, the hidden-task filter, the caps and `enabled` are in [research](../research.md) R3 to R7.

## Console hints

Each is one constant in the Adapter, fixed text written by this server:

| Kind | `consoleHint` |
|---|---|
| `reset` | In the Operations console, open Health Explorer on the alert's object, select this monitor and choose Reset Health. This server has no reset tool. A reset marks the monitor healthy and fixes nothing; the alert then closes by itself only when auto-resolve is on. The autoResolve value shown is the pack's setting, and an override can change it. |
| `recalculate` | In the Operations console, open Health Explorer on the alert's object, select this monitor and choose Recalculate Health. This server has no recalculate tool. |
| `diagnostics` | In the Operations console, open Health Explorer on the alert's object, select a state change event of this monitor, and run the diagnostic from there. This server has no tool to run it. |
| `recoveries` | In the Operations console, open Health Explorer on the alert's object, select a state change event of this monitor, and run the recovery from there; a chained recovery is offered after its diagnostic. This server has no tool to run it. |
| `tasks` | In the Operations console, select the alert's object and run the task from the Tasks pane. This server has no tool to run tasks. |

## Errors

Each is `{ "error": "<text>" }`, never an MCP error. `<id>` is the GUID in lower-case `D` format.

| Condition | Text |
|---|---|
| Malformed `alertId` | `alertId must be an alert GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e.` |
| `limit` outside 1 to 200 | `limit must be from 1 to 200.` |
| No such alert | `No alert has ID <id>.` |
| Connection failure, missing SDK, any other failure before the alert is read | As `scom_get_alert`: the resolver's message, or the exception's message |

`alertId` is checked first, then `limit`, both before reaching SCOM.

## Unavailable parts

Once the alert is read, a failed read adds `{ "part", "reason" }` and leaves out the kinds that need it ([research R8](../research.md#r8-failures-and-unavailable-parts)):

| `part` | Read | Left out |
|---|---|---|
| `object` | the alert's object | `tasks`, `reset`, `recalculate`, `diagnostics`, `recoveries` |
| `tasks` | the task read | `tasks` |
| `monitor` | the fresh monitor read | `reset`, `recalculate` |
| `state` | the state read | `reset`, `recalculate` |
| `monitorType` | the unit monitor type | `recalculate` |
| `diagnostics` | the diagnostic read | `diagnostics` |
| `recoveries` | the recovery read | `recoveries` |

## Types

In `src/CookdownCommunity.Scom.Mcp.Core/Alerts/`, unless named otherwise. Every nullable member is a constructor parameter with a `null` default, and lists are `IReadOnlyList<T>`.

| Type | Members |
|---|---|
| `AlertActionLimits` (static) | `DefaultLimit` 50, `MaximumLimit` 200, `MaximumDescriptionLength` 1000. Each doc comment names the descriptions that repeat it |
| `AlertActions` | `Alert`, `Update`, `Reset?`, `Recalculate?`, `Diagnostics?`, `Recoveries?`, `Tasks?`, `Unavailable?` (`UnavailablePart`). Constants `ConsoleRunWith` ("console") and `UpdateToolName` ("scom_update_alert") |
| `AlertActionsAlert` | `Id`, `Name`, `ResolutionState` (`ResolutionStateRef`), `RaisedBy` (`AlertWorkflow`), `Source` (`AlertSource`) |
| `AlertUpdateOption` | `RunWith`, `Fields` |
| `AlertResetOption` | `RunWith`, `ConsoleHint`, `Monitor` (`AlertActionMonitor`), `CurrentState`, `StateLastModified?`, `Available`, `AutoResolve` |
| `AlertActionMonitor` | `Id`, `Name`, `DisplayName?`, `Kind?` |
| `AlertRecalculateOption` | `RunWith`, `ConsoleHint`, `Available` |
| `AlertTaskList`, `AlertDiagnosticList`, `AlertRecoveryList` | `RunWith`, `ConsoleHint`, `Truncated`, `Total`, `Items` |
| `AlertTask` | `Id`, `Name`, `DisplayName?`, `Description?`, `DescriptionCut?`, `ManagementPack` (`ManagementPackRef`), `Target` (`AlertClassRef`), `Enabled`, `TimeoutSeconds` |
| `AlertDiagnostic` | `Id`, `Name`, `DisplayName?`, `Description?`, `DescriptionCut?`, `ManagementPack`, `ExecuteOnState`, `Enabled` |
| `AlertRecovery` | `Id`, `Name`, `DisplayName?`, `Description?`, `DescriptionCut?`, `ManagementPack`, `ExecuteOnState?`, `AfterDiagnostic?` (`Guid`), `ResetsMonitor`, `Enabled` |
| `AlertUpdateRequest` (story 010) | gains `CommentField` ("comment"), `ClearField` ("clear") and `ChangeInputs`, the change inputs in `scom_update_alert`'s input-table order |
| `UnavailablePart` (Core `Objects/`) | gains `Object`, `Tasks`, `Monitor`, `MonitorType`, `State`, `Diagnostics` and `Recoveries` |

The Host's `AlertActionsResult` carries `Actions?` and `Error?`.

## Adapter

- **`IAlertOperations.GetAlertActions(Guid alertId, int limit)`** returns `AlertActions`, or null when SCOM has no such alert. It runs inside the `UseManagementGroup` callback, in this order:
  1. story 005's `GetAlert`;
  2. the object;
  3. the tasks;
  4. for a monitor alert, the fresh monitor read, the state, the type, the diagnostics and the recoveries.

  `limit` has already passed the Host's check.
- **`Operations/Alerts/AlertActionReads.cs`** (internal static): the task, diagnostic and recovery reads, the hidden-task filter, the order, the cap and the description cut ([research R3, R6, R7](../research.md#r3-the-object-and-its-tasks)).
- **The monitor cache** in `AlertOperations` ([R4](../research.md#r4-the-monitor-the-monitor-cache-and-the-cache-dirty-flag)):
  - `Operations/Alerts/MonitorFacts.cs` (internal, immutable);
  - a cached lookup that story 005's `ReadMonitor` uses;
  - a fresh read that fills or checks the cache, which this tool and story 010's `AskMonitorClose` use. When it fails, no cached facts stand in: this tool lists `monitor` in `unavailable`, and story 010's question leaves out the display name, as before;
  - a cached on-demand flag per unit monitor type, with no fresh read.
- **Shared reads**:
  - `Operations/Objects/MonitorStateRead.cs` (internal static `Read(PartialMonitoringObject, ManagementPackMonitor)`);
  - `ScomValues.MonitorKind(ManagementPackMonitor)`, moved from story 008's `WorkflowOperations` ([R5](../research.md#r5-the-state-reset-and-recalculate));
  - `Operations/Timed.cs`, moved from story 009's `TimelineOperations`;
  - `BaseManagementGroupOperation.ConfigurationCacheSeconds` (1800), which replaces the timeline's `TaskNameCacheSeconds` ([R4](../research.md#r4-the-monitor-the-monitor-cache-and-the-cache-dirty-flag)).
