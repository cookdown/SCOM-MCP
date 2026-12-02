# `scom_get_alert_actions`

Discover actions for an alert and where to perform each one. This call only reads SCOM. [Preview an alert action](Preview-an-Alert-Action.md)

## Inputs

| Argument | Required or default | Meaning |
| --- | --- | --- |
| `alertId` | Required | Alert GUID from `alerts[].id`. |
| `limit` | 50 | Maximum rows in each task, diagnostic and recovery list, 1–200. |

## Example

```json
{"name":"scom_get_alert_actions","arguments":{"alertId":"11111111-1111-4111-8111-111111111111","limit":5}}
```

Read each action’s `runWith`. For a supported action, preview the discovered action ID against `actions.alert.source.id`. Follow `consoleHint` for console actions. SCOM checks permissions when the action runs. [Execute action](Execute-Action.md)

Check list totals, `truncated` and `unavailable` before concluding an action is absent. Monitor alerts can include `actions.reset.currentState` and `stateLastModified` for the raising monitor. Rule alerts omit the monitor sections.

[Back to tools](Tools.md) · [Feature specification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/specs/011-alert-actions/spec.md)
