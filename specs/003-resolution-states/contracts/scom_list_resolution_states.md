# Contract: `scom_list_resolution_states`

**Reader**: the implementer, and whoever checks the lab results against it.

Lists every alert resolution state in the connected management group (spec FR-001 to FR-007). It is listed with an output schema, because it uses structured content.

## Listing

| Attribute | Value |
|---|---|
| Name | `scom_list_resolution_states` |
| Title | `List alert resolution states` |
| Read-only | `true` |
| Idempotent | `true` |
| Open-world | `false` |
| Structured content | `true` |
| Description | List this management group's configured alert resolution codes and names, including custom states. For usage and examples, call scom_get_help with this tool's name. |

The description is fixed text. It never contains a state name (FR-006).

## Input

No arguments.

## Output

Structured content. A failure is returned as a normal result with `error`, never as a protocol error or `isError`. Exactly one of the two fields is present.

| Field | Type | When present | Source |
|---|---|---|---|
| `resolutionStates` | array of objects (below) | on success | one entry per item from `OperationalData.GetMonitoringAlertResolutionStates()`, ordered by `code` ascending. A `null` from the SDK gives an empty array. |
| `error` | string | on any failure | the exception's message, or `ScomSdkResolver.NotFoundMessage` when the SDK assemblies cannot be loaded (the same text as `scom_test_connection`). Text from SCOM is returned as data. |

Each `resolutionStates` entry:

| Field | Type | Source |
|---|---|---|
| `code` | integer, 0 to 255 | `MonitoringAlertResolutionState.ResolutionState` |
| `name` | string | `MonitoringAlertResolutionState.Name`, as SCOM returns it (text from SCOM, returned as data) |
| `isSystem` | boolean | `MonitoringAlertResolutionState.IsSystem`. Never derived from the code. |

Nothing is added, removed, renamed or filled in from a static table (FR-003).

### Success

```json
{
  "resolutionStates": [
    { "code": 0, "name": "New", "isSystem": true },
    { "code": 160, "name": "<custom>", "isSystem": false },
    { "code": 247, "name": "Awaiting Evidence", "isSystem": true },
    { "code": 248, "name": "Assigned To Engineering", "isSystem": true },
    { "code": 249, "name": "Acknowledged", "isSystem": true },
    { "code": 250, "name": "Scheduled", "isSystem": true },
    { "code": 254, "name": "Resolved", "isSystem": true },
    { "code": 255, "name": "Closed", "isSystem": true }
  ]
}
```

### Failure

```json
{ "error": "<message>" }
```

## Caching

The list is read from SCOM on the first call on a connection and kept in the alert area's cache for that connection. Later calls on the same connection return the cached list (FR-011). A failed read is not cached. A state created or renamed in the console after the first call is not seen until the connection is discarded, which in practice means the server process is restarted.
