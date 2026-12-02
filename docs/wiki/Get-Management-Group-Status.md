# `scom_get_management_group_status`

Check management server health and open alerts alongside agent totals for the management group. [Check management group status](Check-Management-Group-Status.md)

## Inputs

No arguments. Send `{}`.

## Example

```json
{"name":"scom_get_management_group_status","arguments":{}}
```

Each entry in `managementGroupStatus.managementServers` reports the health service's stored `state` and `isAvailable`. Its `openAlerts` counts alerts on the server computer, hosted roles and health service watcher. This list excludes gateways and resource pools.

`agents` counts health, availability and maintenance separately. An unavailable agent can still have stored `Success`. Check `unavailable` for failed reads before interpreting a missing count. A returned zero is a completed count.

[Back to tools](Tools.md) · [Feature specification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/specs/020-get-management-group-status/spec.md)
