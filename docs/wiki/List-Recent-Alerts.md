# `scom_list_recent_alerts`

List visible alerts by time raised, newest first, including Closed alerts. [Review recently raised alerts](Review-Recent-Alerts.md)

## Inputs

| Argument | Required or default | Meaning |
| --- | --- | --- |
| `since` | 24 hours ago | Inclusive start time as an ISO 8601 string with `Z` or an explicit offset. |
| `limit` | 25 | Maximum rows, 1–200. |

## Example

```json
{"name":"scom_list_recent_alerts","arguments":{"limit":5}}
```

`timeRaised` dates the trigger and `lastModified` dates the last alert edit. An empty `alerts` array means no visible alerts qualified. If `truncated` is `true`, more alerts qualified than fit the limit. Open a row by `alerts[].id`. For older alerts that are still open, search by state. [Get alert](Get-Alert.md) · [Find alerts](Find-Alerts.md)

[Back to tools](Tools.md) · [Feature specification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/specs/004-recent-alerts/spec.md)
