# `scom_find_alerts`

List visible open alerts of any age, or select one resolution state. [Triage active alerts](Triage-Active-Alerts.md)

## Inputs

| Argument | Required or default | Meaning |
| --- | --- | --- |
| `resolutionState` | All open states | One configured integer from 0 to 255. Use 255 for Closed. |
| `limit` | 25 | Rows per page, 1–200. |
| `cursor` | Fresh capture | Pass the returned `nextCursor` string with the same state filter. |

## Example

```json
{"name":"scom_find_alerts","arguments":{"limit":5}}
```

`total` counts all captured rows. `returned` counts this page. Follow `nextCursor` until `complete` is `true`. Pages retain the original values for five minutes from the start of capture. After expiry, omit `cursor` to start again. Use `alerts[].id` for current details. [Get alert](Get-Alert.md)

[Back to tools](Tools.md) · [Feature specification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/specs/016-active-alert-discovery/spec.md)
