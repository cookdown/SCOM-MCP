# Contract: `scom_test_connection`

**Reader**: the implementer, and whoever checks the lab results against it.

The server exposes `scom_test_connection` for connection diagnostics. It is listed with an output schema, because it uses structured content.

## Input

No arguments.

## Output

Structured content. A failure is returned as a normal result with `isConnected: false`, never as a protocol error or `isError`. Members marked optional are left out when they have no value.

| Field | Type | When present | Source |
|---|---|---|---|
| `isConnected` | boolean | always | `ManagementGroup.IsConnected` after a connect; `false` on any failure |
| `managementServer` | string | when connected | configured `Scom:ManagementServer` |
| `managementGroup` | string | when connected | `ManagementGroup.Name` (text from SCOM, returned as data) |
| `identity` | string | when connected | `ManagementGroup.GetUserName()`, read at connect. Never `SCOM_USERNAME` and never the process identity (FR-014). |
| `reconnects` | integer | always | Successful reconnects in this process. |
| `lastReconnect` | object | after a successful reconnect | Time and kind of the latest reconnect. |
| `error` | string | when not connected | the exception's message, or one of the configuration messages below. Text from SCOM is returned as data. |

### Connected

```json
{ "isConnected": true, "reconnects": 0, "managementServer": "<server>", "managementGroup": "<group>", "identity": "<DOMAIN\\user>" }
```

If the connection drops after it was made, the next call recovers it before answering. Since story 028 the result always carries `reconnects` (0 before any reconnect), and `lastReconnect` once `reconnects` is at least 1 ([story 028 contract](../../028-connection-recovery/contracts/scom_test_connection.md)).

### Not connected

```json
{ "isConnected": false, "reconnects": 0, "error": "<message>" }
```

Configuration messages, checked in this order before any connect is attempted:

| Condition | Message must name |
|---|---|
| `Scom:ManagementServer` empty or unset (FR-022) | the setting, and the three ways to set it |
| exactly one of `SCOM_USERNAME` and `SCOM_PASSWORD` set (FR-016) | the variable that is missing |
| `SCOM_USERNAME` has no `\` | the expected `DOMAIN\user` form (the value itself is not echoed) |
| SDK assemblies not found (FR-020) | `ScomSdkResolver.NotFoundMessage`, including the folders searched |

The password never appears in any field or log line.
