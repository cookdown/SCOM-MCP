# `scom_get_object`

Read one monitored object's class, health, availability, maintenance and recent top-level health changes. [Trace an unhealthy object or group member](Trace-Unhealthy-Objects.md)

## Inputs

| Argument | Required or default | Meaning |
| --- | --- | --- |
| `objectId` | Required | Monitored-object GUID, such as `alert.source.id` from [Get alert](Get-Alert.md). |
| `historyLimit` | 10 | Retained top-monitor changes to return, newest first, 1–50. |

## Example

```json
{"name":"scom_get_object","arguments":{"objectId":"11111111-1111-4111-8111-111111111111","historyLimit":5}}
```

Read `object.health`, `isAvailable` and `maintenance` together. Follow `object.host.id` to inspect the immediate host, which may itself be an application. Check `object.unavailable` for any part that failed. `history.changes` covers the object's top monitor. Use the [health tree](Get-Object-Health-Tree.md) to trace currently unhealthy branches.

[Back to tools](Tools.md) · [Feature specification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/specs/007-object-details/spec.md)
