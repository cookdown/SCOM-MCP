# `scom_test_connection`

Identify the SCOM management group and effective account before reading data or approving changes. [Check management group status](Check-Management-Group-Status.md)

## Inputs

No arguments.

## Example

```json
{"name":"scom_test_connection","arguments":{}}
```

When `isConnected` is `true`, compare `managementServer`, `managementGroup` and `identity` with the expected environment. The account’s SCOM role and scope determine access on subsequent calls. On failure, read `error` for the first check. [Troubleshooting](Troubleshooting.md)

[Back to tools](Tools.md) · [Feature specification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/specs/001-mcp-studio-base/spec.md)
