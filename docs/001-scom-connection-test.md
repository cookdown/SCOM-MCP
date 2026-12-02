# 001 · SCOM connection test

`scom_test_connection` reports whether the host is connected, the management server and group, and the account SCOM sees.

## Run it

[Set up the host](https://github.com/squaredup/cookdown-mcp-for-scom/wiki/Getting-Started) with your management server and sign-in method. Restart the client and call `scom_test_connection` with `{}`. Check `isConnected`, `managementGroup` and `identity` before asking for live data. [Connection tool](https://github.com/squaredup/cookdown-mcp-for-scom/wiki/Test-Connection)

Since [story 028](028-connection-recovery.md), a lost connection is repaired on the next call, and the result also reports `reconnects` and `lastReconnect`.

[Rerun guidance and caveats](../specs/001-mcp-studio-base/proof.md) · [Specification](../specs/001-mcp-studio-base/spec.md) · [Tool contract](../specs/001-mcp-studio-base/contracts/scom_test_connection.md)
