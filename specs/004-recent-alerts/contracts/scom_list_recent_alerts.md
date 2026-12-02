# Contract: `scom_list_recent_alerts`

**Reader**: the implementer, and whoever checks the lab results against it.

Lists the alerts raised in the connected management group since a UTC time, newest raised first, at most `limit` of them (spec FR-001 to FR-014). It is listed with an output schema, because it uses structured content.

## Listing

| Attribute | Value |
|---|---|
| Name | `scom_list_recent_alerts` |
| Title | `List recent alerts` |
| Read-only | `true` |
| Idempotent | `true` |
| Open-world | `false` |
| Structured content | `true` |
| Description | List alerts by raised time, newest first, including Closed. Use scom_find_alerts for active alerts of any age or for an exact resolution state. Use scom_get_overview for whole-group open alert counts. For usage and examples, call scom_get_help with this tool's name. |

The description is fixed text. It never contains an alert or source name (FR-013).

## Input

| Argument | Type | Required | Rule |
|---|---|---|---|
| `since` | string | no | ISO 8601 timestamp ending in `Z` or a `±hh:mm` offset, for example `2026-11-18T09:00:00Z`. Converted to UTC. Omitted: the call time minus 24 hours. |
| `limit` | integer | no | 1 to 200. Omitted: 25. |

The argument descriptions say the same in one line each. An invalid argument returns `error` and reaches no SDK call (FR-005):

| Input | `error` |
|---|---|
| `limit` below 1 or above 200 | `limit must be from 1 to 200.` |
| `since` with no `Z` or offset | `since must be an ISO 8601 UTC time ending in Z or an offset, for example 2026-11-18T09:00:00Z.` |
| `since` that does not parse | the same text as above |

## Output

Structured content. A failure is a normal result with `error`, never a protocol error or `isError`. On success `since`, `limit`, `truncated` and `alerts` are present and `error` is absent; on failure only `error` is present.

| Field | Type | Meaning |
|---|---|---|
| `since` | string, UTC ISO 8601 with `Z` | The window start applied: the input (or default) snapped up to SQL's datetime grid. |
| `limit` | integer | The limit applied. |
| `truncated` | boolean | True when more alerts were raised in the window than `alerts` holds. |
| `alerts` | array (below) | At most `limit` alerts raised at or after `since`, ordered by `timeRaised` descending, then `id` ascending. When `truncated`, these are the newest `limit` of the window. |
| `error` | string | On any failure: an input message above, the exception's message, or `ScomSdkResolver.NotFoundMessage` when the SDK assemblies cannot be loaded. |

Each `alerts` entry:

| Field | Type | Source (`MonitoringAlertProperty`) |
|---|---|---|
| `id` | string (GUID) | `Id` |
| `name` | string | `Name`, formatted (because `Parameters` is also requested). Text from SCOM, returned as data. |
| `severity` | string | `Severity`, named by `ManagementPackAlertSeverity`: `Information`, `Warning`, `Error`. An unknown value as its digits. |
| `priority` | string | `Priority`, named by `ManagementPackWorkflowPriority`: `Low`, `Normal`, `High`. An unknown value as its digits. |
| `resolutionState.code` | integer, 0 to 255 | `ResolutionState` |
| `resolutionState.name` | string, or absent | The name for that code in the alert area's cached catalogue (story 003). Absent when the code is not in it: the Core value is null, and the MCP SDK's JSON settings leave out null members. |
| `timeRaised` | string, UTC ISO 8601 with `Z` | `TimeRaised` |
| `lastModified` | string, UTC ISO 8601 with `Z` | `LastModified` |
| `source` | string | `MonitoringObjectDisplayName`. Text from SCOM, returned as data. |
| `isMonitorAlert` | boolean | `IsMonitorAlert` |

### Success

```json
{
  "since": "2026-11-18T09:00:00.000Z",
  "limit": 200,
  "truncated": false,
  "alerts": [
    {
      "id": "8d1f6c3a-2b7e-4f0a-9c51-3e6a0b7d2f14", "name": "Synthetic Test Alert B", "severity": "Warning", "priority": "Normal",
      "resolutionState": { "code": 0, "name": "New" },
      "timeRaised": "2026-11-18T09:20:00.000Z", "lastModified": "2026-11-18T09:25:00.000Z",
      "source": "LAB-SRV01.lab.local", "isMonitorAlert": false
    },
    {
      "id": "1a9e4b27-6c3d-4e85-b0f2-7d5c8a1e3b60", "name": "Synthetic Test Alert A", "severity": "Error", "priority": "High",
      "resolutionState": { "code": 160, "name": "Lab Custom State" },
      "timeRaised": "2026-11-18T09:10:00.000Z", "lastModified": "2026-11-18T09:30:00.000Z",
      "source": "LAB-SRV01.lab.local", "isMonitorAlert": false
    }
  ]
}
```

### Failure

```json
{ "error": "<message>" }
```

## The read

Inside `UseManagementGroup`, `AlertOperations.GetManagementGroupAlerts(sinceUtc, limit)`:

1. Snaps `sinceUtc` up to the SQL datetime grid.
2. Counts `TimeRaised >= since` with `GetMonitoringAlertsCount`.
3. If the count is over `limit`, narrows to the latest whole-second cut-off whose count is still at least `limit`, by bisection with further counts ([research R2](../research.md#r2-getting-the-newest-limit-alerts-with-a-bounded-read-narrow-the-window-by-counting)).
4. Reads `TimeRaised >= cutoff` with `GetPartialMonitoringAlertReader(criteria, null, Id, Name, Parameters, Severity, Priority, ResolutionState, TimeRaised, MonitoringObjectDisplayName, IsMonitorAlert, LastModified)`, at most 10,000 rows, disposing the reader on every path.
5. Sorts by `TimeRaised` descending then `Id` ascending, keeps `limit`, names states from the cached catalogue, and returns an immutable Core list.

Every criteria string is `TimeRaised >= '<yyyy-MM-ddTHH:mm:ss.fff>'` from a UTC `DateTime`, built by one private method ([research R10](../research.md#r10-building-the-criteria-scoms-expression-text-from-a-small-typed-builder)). Every time read from SCOM is forced to UTC by one commented helper, because the SDK returns SCOM's UTC times as `Unspecified` ([research R4](../research.md#r4-times-utc-in-utc-out-on-sqls-datetime-grid)).

Never cached. Never filtered or ordered on `LastModified`; the reader's `lastModified` argument is always `null`.
