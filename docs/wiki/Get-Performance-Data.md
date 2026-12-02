# `scom_get_performance_data`

Read stored samples for one performance series over a UTC time window. [Read a performance trend](Read-a-Performance-Trend.md)

## Inputs

| Argument | Required or default | Meaning |
| --- | --- | --- |
| `objectId` | Required | Owner GUID from `counters.objects[].id` in [List performance counters](List-Performance-Counters.md). |
| `seriesId` | Required | `seriesId` from a counter on that same owner. |
| `from` | 24 hours before `to` | Inclusive UTC start (`Z` or `+00:00`), at or before `to`. |
| `to` | Now | Inclusive UTC end (`Z` or `+00:00`), no later than now. |
| `bucket` | `auto` | Also accepts `5m`, `15m`, `1h` or `1d`. The host may widen the bucket to fit 200 points. |

## Example

```json
{"name":"scom_get_performance_data","arguments":{"objectId":"11111111-1111-4111-8111-111111111111","seriesId":"22222222-2222-4222-8222-222222222222","bucket":"auto"}}
```

Check `data.state` for usable samples, then read `summary`, the actual `bucket` and `gaps`. Empty buckets are omitted. Null samples indicate missing values. Optimized collection can leave gaps while a value stays within tolerance. SCOM supplies no separate units field.

If `truncated` is true, the summary and points cover only the samples read. For a request beyond retention, shorten the window to the duration given in the error.

[Back to tools](Tools.md) · [Feature specification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/specs/013-get-performance-data/spec.md)
