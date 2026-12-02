# `scom_get_help`

List the tools in the running host or read one tool’s argument schema and guide. Help works without a SCOM or SQL connection. Write and warehouse entries follow the host's launch settings. [Host options](Getting-Started.md#choose-host-options)

## Inputs

| Argument | Required or default | Meaning |
| --- | --- | --- |
| `toolName` | List installed tools | Exact, case-sensitive name from `tools[].name`, with any MCP client prefix removed. |

## Example

```json
{"name":"scom_get_help","arguments":{"toolName":"scom_list_recent_alerts"}}
```

For the named tool, read `inputSchema` for the arguments, `guide` for examples and limits, and `changesScom` for possible writes. `serverVersion` identifies the build. If a name is unknown, call with `{}` and copy the name from the catalogue.

[Back to tools](Tools.md) · [Feature specification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/specs/014-offline-tool-help/spec.md)
