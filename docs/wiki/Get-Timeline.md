# `scom_get_timeline`

Correlate retained alerts, events, state changes, maintenance and tasks for an alert or monitored object. [Investigate an alert](Investigate-an-Alert.md)

## Inputs

| Argument | Required or default | Meaning |
| --- | --- | --- |
| `alertId` | Give exactly one ID | Alert GUID. Centres the window on the alert’s raised time. |
| `objectId` | Give exactly one ID | Object GUID. Ends the window at the time of the call. |
| `hours` | 24 | Total window length in whole hours, 1–168. |
| `children` | `hosting` | `none` for the object alone, `hosting` to include hosted objects, `containment` to include contained objects as well. |
| `include` | All five | Array of `alerts`, `events`, `stateChanges`, `maintenance` or `tasks`. Each may appear once. An empty array selects all five. |
| `limit` | 50 | Maximum entries per source, 1–200. |

## Example

```json
{"name":"scom_get_timeline","arguments":{"alertId":"11111111-1111-4111-8111-111111111111","children":"none","include":["alerts","stateChanges"]}}
```

Check `timeline.window` and each source’s `status` and `readAt` before interpreting a quiet period. A source can be cut short, fail or time out. Narrow the window or scope to investigate. Retention limits historical coverage, and source reads can be cached for ten minutes. `stateChanges` describes each object’s top monitor.

[Back to tools](Tools.md) · [Feature specification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/specs/009-object-timeline/spec.md)
