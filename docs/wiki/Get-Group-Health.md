# `scom_get_group_health`

Count the health and availability of a group's visible direct members and find the members that need attention. [Trace an unhealthy object or group member](Trace-Unhealthy-Objects.md)

## Inputs

| Argument | Required or default | Meaning |
| --- | --- | --- |
| `objectId` | Required | Monitored-object GUID of the SCOM group. |
| `countsOnly` | `false` | Set to `true` to omit `members` and `truncated`. |
| `limit` | 25 | Maximum member rows, 1–200. Counts always cover all visible direct members. |

## Example

```json
{"name":"scom_get_group_health","arguments":{"objectId":"11111111-1111-4111-8111-111111111111","countsOnly":true}}
```

`groupHealth.counts` reports health, availability and maintenance separately. A nested group contributes its own state. Omit `countsOnly` to see Error and Warning members first, followed by any unrecognized states. If `truncated` is true, more members qualified than the limit allowed.

[Back to tools](Tools.md) · [Feature specification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/specs/018-get-group-health/spec.md)
