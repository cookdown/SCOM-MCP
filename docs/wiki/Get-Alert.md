# `scom_get_alert`

Read one alert’s current record and the trigger context captured when it fired. [Investigate an alert](Investigate-an-Alert.md)

## Inputs

| Argument | Required or default | Meaning |
| --- | --- | --- |
| `id` | Required | Alert GUID from `alerts[].id` in a recent-alert list or alert search. |

## Example

```json
{"name":"scom_get_alert","arguments":{"id":"11111111-1111-4111-8111-111111111111"}}
```

Use `alert.source.id` to investigate the affected object and `alert.raisedBy.id`, when present, to inspect the rule or monitor. Check `alert.context.truncated` before quoting trigger text. [Get object](Get-Object.md) · [Get workflow](Get-Workflow.md)

`lastModified` dates the last alert edit. For the raising monitor’s latest state, read `actions.reset` through action discovery. For the full alert history, open the alert in the console. [Get alert actions](Get-Alert-Actions.md)

[Back to tools](Tools.md) · [Feature specification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/specs/005-alert-details/spec.md)
