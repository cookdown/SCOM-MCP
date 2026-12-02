# `scom_get_alert`

Read one alert’s current record, the workflow that raised it and any requested supporting data. [Investigate an alert](Investigate-an-Alert.md)

## Inputs

| Argument | Required or default | Meaning |
| --- | --- | --- |
| `id` | Required | Alert GUID from `alerts[].id` in a recent-alert list or alert search. |
| `includeContext` | `true` | Includes the trigger context captured when it fired. |
| `includeHistory` | `false` | Reads the alert's audit history, capped at 200 entries. |
| `includeKnowledge` | `false` | Reads and renders relevant management pack knowledge. |
| `includeCustomFields` | `false` | Includes populated custom-field values. |

## Example

```json
{"name":"scom_get_alert","arguments":{"id":"11111111-1111-4111-8111-111111111111","includeHistory":true,"includeKnowledge":true}}
```

Use `alert.source.id` to investigate the affected object and `alert.raisedBy.id`, when present, to inspect the rule or monitor. Check `alert.context.truncated` before quoting trigger text. [Get object](Get-Object.md) · [Get workflow](Get-Workflow.md)

`lastModified` dates the last alert edit. History and knowledge can each perform an extra SDK read. Omitted sections skip their optional reads. Check history truncation before drawing conclusions about older changes. For the raising monitor's latest state, read `actions.reset` through action discovery. For repeated transitions, use the source and monitor IDs with `scom_get_state_changes`. [Get alert actions](Get-Alert-Actions.md) · [Monitor transitions](Get-Object-Health-Tree.md#monitor-transitions)

[Back to tools](Tools.md) · [Feature specification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/specs/005-alert-details/spec.md)
