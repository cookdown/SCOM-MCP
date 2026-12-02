# `scom_get_object_health_tree`

Follow stored Warning and Error states from an object's top monitor through aggregate monitors and dependency rollups. [Trace an unhealthy object or group member](Trace-Unhealthy-Objects.md)

## Inputs

| Argument | Required or default | Meaning |
| --- | --- | --- |
| `objectId` | Required | Monitored-object GUID, such as `alert.source.id`. |
| `limit` | 25 | Maximum nodes including the root, 1–200. |

## Example

```json
{"name":"scom_get_object_health_tree","arguments":{"objectId":"11111111-1111-4111-8111-111111111111"}}
```

Read `objectHealthTree.paths` for the route from the root to each deepest or cut node. If `complete` is false, check the affected node's `cut.reason` and the tree's `unavailable` entries. Traversal skips Success and Uninitialized branches, so a healthy rollup can hide unhealthy members. The deepest observed node is a starting point for investigation.

[Back to tools](Tools.md) · [Feature specification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/specs/023-get-object-health-tree/spec.md)
