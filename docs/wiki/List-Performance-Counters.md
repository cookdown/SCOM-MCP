# `scom_list_performance_counters`

Find collected performance series and identify the object that owns each one. [Read a performance trend](Read-a-Performance-Trend.md)

## Inputs

| Argument | Required or default | Meaning |
| --- | --- | --- |
| `objectId` | Required | Monitored-object GUID, such as `alert.source.id`. |
| `scope` | `object` | Use `computer` to include the computer and monitored objects on it. |
| `nameFilter` | All names | Case-insensitive substring of the performance object, counter or instance name. Use 1–256 characters without control characters. |
| `limit` | 50 | Maximum counter rows, 1–200. |

## Example

```json
{"name":"scom_list_performance_counters","arguments":{"objectId":"11111111-1111-4111-8111-111111111111","scope":"computer","nameFilter":"memory"}}
```

For history, pass the owner ID from `counters.objects[].id` and its counter's `seriesId` to [Get performance data](Get-Performance-Data.md). `samples24h` and `lastSample` indicate recent collection. Check `truncated`, `objectsCut`, `seriesCut` and each counter's `samplesCut` before treating rows or counts as complete. If there are no rows, read `empty.note` and `unavailable`.

[Back to tools](Tools.md) · [Feature specification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/specs/012-list-performance-counters/spec.md)
