# `scom_list_resolution_states`

Look up the codes for this management group’s built-in and custom alert states. [Update an alert](Update-an-Alert.md)

## Inputs

No arguments.

## Example

```json
{"name":"scom_list_resolution_states","arguments":{}}
```

`resolutionStates` lists `code`, `name` and `isSystem` in code order. Use the selected code to find alerts or request an approved update. The connection caches the list. If a recent edit is missing, check again on a fresh host connection. [Find alerts](Find-Alerts.md) · [Update alert](Update-Alert.md)

[Back to tools](Tools.md) · [Feature specification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/specs/003-resolution-states/spec.md)
