# Contract: `scom_update_alert`

**Reader**: the implementer and the test-script author. Requirements are in the [spec](../spec.md). This page fixes the listing, the inputs, the shapes, the texts and the Adapter call.

## Listing

| Field | Value |
|---|---|
| Name | `scom_update_alert` |
| Title | `Update an alert` |
| Annotations | `ReadOnly = false`, `Destructive = true`, `Idempotent = false`, `OpenWorld = false`, `UseStructuredContent = true` |

**Description** (fixed text; no SCOM text appears in it):

> Write fields or a permanent comment to one alert. Obtain approval for the exact comment before sending. Confirm monitor closure separately. SCOM enforces the configured account's permissions. For usage and examples, call scom_get_help with this tool's name.

## Inputs

| Input | Type | Parameter description (fixed text) |
|---|---|---|
| `alertId` | string, required | Required. The alert's GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e. |
| `comment` | string | Optional. Text added to the alert's history, saying why the change was made. 1 to 2,000 characters. Show the user the exact text first. |
| `resolutionState` | integer | Optional. A code from scom_list_resolution_states, 0 to 255. 255 closes the alert and 0 reopens it. |
| `owner` | string | Optional. Free text, 1 to 255 characters, such as a person's or team's name. |
| `ticketId` | string | Optional. 1 to 150 characters. |
| `customField1` to `customField10` | string | Optional. Custom field *n*, 1 to 255 characters. |
| `clear` | array of strings | Optional. Fields to empty: owner, ticketId, customField1 to customField10. |
| `confirmMonitorClose` | boolean | Optional. Set true only after the user approves closing this monitor-generated alert. The group's closure setting can reset the monitor's health. Default false. |

The numbers in these texts repeat `AlertUpdateLimits` (plan, Complexity Tracking).

## Result

Exactly one of `alert`, `confirmationNeeded` or `error` is present, and null members are left out. Since story 028, an `error` for an update whose outcome is unknown may also carry `currentAlert` and `recentHistory` (below).

### Updated

```jsonc
{
  "alert": {
    "id": "<guid>",
    "name": "<Name>",
    "resolutionState": { "code": 255, "name": "Closed" },   // name left out when no catalogue holds the code
    "owner": "Cookdown test 20261119143000",                // each text field left out when empty
    "ticketId": "UA-20261119143000",
    "customField1": "20261119143000",
    "lastModified": "2026-11-19T14:30:02.113Z",
    "lastModifiedBy": "DOMAIN\\user",                  // as SCOM wrote it
    "timeResolved": "2026-11-19T14:30:02.113Z",             // closed alerts only
    "resolvedBy": "DOMAIN\\user"                       // closed alerts only
  },
  "changed": ["resolutionState", "owner", "ticketId", "customField1"],   // input-table order; [] when every value already matched
  "historyEntry": {                                          // left out when the call wrote nothing
    "timeModified": "2026-11-19T14:30:02.113Z",
    "modifiedBy": "DOMAIN\\user",
    "comments": "Cookdown update-alert test 20261119143000"   // left out when the call had no comment
  }
}
```

### Confirmation

```jsonc
{
  "confirmationNeeded": {
    "reason": "monitorAlertClose",
    "alertId": "<guid>",
    "monitor": { "id": "<guid>", "displayName": "<DisplayName, or Name when empty>" },   // displayName left out when the monitor can't be read
    "monitorState": "Critical",          // Healthy | Warning | Critical | Not monitored; left out when the read fails
    "message": "<fixed text below>"
  }
}
```

`message`, when `monitorState` is known (one constant, with the state word filled in):

> This alert was raised by a monitor that is currently <state>. Check the management group's alert closure setting under Administration > Settings. SCOM can refuse closure while the monitor is unhealthy, or reset its health when the alert closes. Explain the applicable setting and ask the user to confirm the close before calling again with confirmMonitorClose: true.

When the state could not be read, the first sentence is "This alert was raised by a monitor whose current health could not be read." and the rest is the same.

### Errors

Each is `{ "error": "<text>" }`, never an MCP error. `<id>` is the GUID in lower-case `D` format.

| Condition | Text |
|---|---|
| Malformed `alertId` | `alertId must be an alert GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e.` |
| A value input (`owner`, `ticketId`, `customField1` to `customField10`) is `""` | `<input> is empty. To empty a field, list it in clear instead.` |
| Text over its limit | `<input> is <n> characters; the limit is <limit>.` |
| Comment that is `""` or whitespace only | `comment must contain at least one character that is not whitespace.` |
| `resolutionState` out of range | `resolutionState must be a code from 0 to 255, from scom_list_resolution_states.` |
| Unknown `clear` entry | `clear can name only owner, ticketId and customField1 to customField10; '<value>' is not one of them.` |
| A field both set and cleared | `<field> is both set and listed in clear. Set it or clear it, not both.` |
| No change given | `Nothing to update: give a comment, resolutionState, owner, ticketId, a custom field, or fields to clear.` |
| Code not in the catalogue, after the fresh read | `Resolution state <code> is not in this management group's catalogue. Use a code from scom_list_resolution_states.` |
| No such alert | `No alert has ID <id>.` |
| Several rows for one ID | `SCOM returned <n> alerts for ID <id>.` |
| Monitor still unhealthy | `SCOM refused to close alert <id> because the monitor that raised it is still unhealthy. Reset the monitor's health, or fix the problem, so the alert can close. SCOM recorded the refused attempt in the alert's history; the comment was not stored. Check the alert with scom_get_alert.` |
| Concurrent change, twice | `Alert <id> changed while it was being updated, and changed again on the retry. Nothing from this call was stored. Read it again with scom_get_alert and retry.` |
| Not permitted | `This server's SCOM account is not allowed to update alerts. It needs the Operator role or higher.` |
| Connection lost before `Update` was sent (story 028) | `The SCOM connection was lost before the update to alert <id> was sent, so nothing was stored. Call scom_update_alert again; the next call reconnects.` |
| Connection lost after `Update` was sent (story 028, FR-008) | `The SCOM connection was lost after the update to alert <id> was sent, so the change may or may not have been stored. Read the alert with scom_get_alert before trying again.` With it, when the restored connection could read the alert: `currentAlert`, in the same shape as `alert`, and `recentHistory`, the alert's five newest history rows, newest first, each shaped like `historyEntry`. Compare both with the request before any retry; a retry with a comment adds another permanent history row. |
| Connection failure, missing SDK, any other failure | As `scom_get_alert`: the resolver's message, or the exception's message |

The checks that need no SCOM call run first, in [research R8](../research.md#r8-input-validation)'s order.

## Types

In `src/CookdownCommunity.Scom.Mcp.Core/Alerts/`. Every nullable member is a constructor parameter with a `null` default.

| Type | Members |
|---|---|
| `AlertUpdateLimits` | `CommentMaxLength` 2000, `OwnerMaxLength` 255, `TicketIdMaxLength` 150, `CustomFieldMaxLength` 255. Each doc comment names the parameter descriptions that repeat it |
| `AlertUpdateRequest` | `AlertId`, `Comment?`, `ResolutionState?` (`int`), `Owner?`, `TicketId?`, `CustomFields` (number to text), `Clear` (field names), `ConfirmMonitorClose` |
| `UpdatedAlert` | `Id`, `Name`, `ResolutionState` (`ResolutionStateRef`), `Owner?`, `TicketId?`, `CustomField1?` to `CustomField10?`, `LastModified`, `LastModifiedBy`, `TimeResolved?`, `ResolvedBy?` |
| `AlertHistoryEntry` | `TimeModified`, `ModifiedBy`, `Comments?` |
| `MonitorCloseConfirmation` | `Reason`, `AlertId`, `Monitor` (`Id`, `DisplayName?`), `MonitorState?`, `Message` |
| `AlertUpdateOutcome` | One of: updated (`UpdatedAlert`, `Changed`, `AlertHistoryEntry?`), confirmation needed (`MonitorCloseConfirmation`), not found, refused (`Message`) |

The Host's `UpdateAlertResult` carries `Alert?`, `Changed?`, `HistoryEntry?`, `ConfirmationNeeded?` and `Error?`.

## Adapter

- `IAlertOperations.UpdateAlert(AlertUpdateRequest request)` returns an `AlertUpdateOutcome`. It runs the spec's FR-004 steps 2 to 8 inside the `UseManagementGroup` callback, with one `Update` call site ([research R2 to R7](../research.md#r2-loading-the-alert-and-the-comparison)).
- `IOperations.MarkCacheDirty()` and `BaseManagementGroupOperation.IsCacheDirty`. `ClearCache()` also clears the flag ([R3](../research.md#r3-the-resolution-state-check-the-fresh-read-and-the-cache-dirty-flag)).
