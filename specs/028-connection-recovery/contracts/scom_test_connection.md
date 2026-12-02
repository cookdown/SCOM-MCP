# Contract change: `scom_test_connection`

**Reader**: the implementer, and whoever checks the story 028 results against it.

This changes [story 001's contract](../../001-mcp-studio-base/contracts/scom_test_connection.md). Everything not listed here is unchanged. When this story lands, that contract gets one line pointing here, replacing its "does not reconnect" sentence.

## Behavior

The call goes through the connection check every tool uses ([spec FR-001](../spec.md#functional-requirements)). If the held connection reports not connected, the server recovers it before answering, so after a drop the result shows the restored connection, not `isConnected: false`. If recovery fails, the result is `isConnected: false` with the recovery error.

## Added fields

| Field | Type | When present | Meaning |
|---|---|---|---|
| `reconnects` | integer ≥ 0 | always, including failure results | Successful reconnects this server process has made, in place or full. A first connect after a failed recovery counts as a full one. Never reset. |
| `lastReconnect` | object | when `reconnects` > 0 | The most recent successful reconnect. |
| `lastReconnect.atUtc` | string, ISO 8601 UTC | with `lastReconnect` | When it was published. |
| `lastReconnect.kind` | `"inPlace"` or `"full"` | with `lastReconnect` | Which step restored the connection. |

## Examples

```json
{ "isConnected": true, "managementServer": "<server>", "managementGroup": "<group>", "identity": "<DOMAIN\\user>", "reconnects": 0 }
```

```json
{ "isConnected": true, "managementServer": "<server>", "managementGroup": "<group>", "identity": "<DOMAIN\\user>",
  "reconnects": 1, "lastReconnect": { "atUtc": "2026-11-24T10:15:02.114Z", "kind": "inPlace" } }
```

```json
{ "isConnected": false, "error": "The SCOM connection was lost and could not be restored: <SCOM's reason>. It used the credential from <source>. The next call will try again.", "reconnects": 1,
  "lastReconnect": { "atUtc": "2026-11-24T10:15:02.114Z", "kind": "inPlace" } }
```

`identity` after a reconnect is the identity SCOM reported for the restored connection, which must equal the first one ([spec FR-011](../spec.md#functional-requirements)).
