# `scom_get_object_effective_monitoring`

Check which rules and monitors apply to one object and what determines each workflow's effective Enabled setting. [Check monitoring and overrides](Check-Monitoring-and-Overrides.md)

## Inputs

| Argument | Required or default | Meaning |
| --- | --- | --- |
| `objectId` | Required | Monitored-object GUID, such as `alert.source.id` or a row ID from [Find monitoring inventory](Find-Monitoring-Inventory.md). |
| `limit` | 25 | Workflow rows to return, 1–200. |

## Example

```json
{"name":"scom_get_object_effective_monitoring","arguments":{"objectId":"11111111-1111-4111-8111-111111111111"}}
```

In `effectiveMonitoring.workflows`, compare `defaultValue` with `effective` and check `override` for the winning Enabled override. Counts cover all applicable workflows even when `truncated` is true. Check `settingsEstablished` and `unavailable` for unresolved settings. Thresholds, intervals and evidence that a workflow actually ran require separate checks.

[Back to tools](Tools.md) · [Feature specification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/specs/019-get-object-effective-monitoring/spec.md)
