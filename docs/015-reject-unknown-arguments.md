# Reject unsupported tool arguments

Each installed tool rejects unsupported top-level keys before it runs. The MCP error identifies the offending and accepted names and points to the schema or help.

1. Call `scom_get_help` with `toolName` set to the installed tool's name to see its input schema.
2. Use only the published keys. For `scom_list_recent_alerts`, use `since` and `limit`. Requests that include `resolutionState` or `computer` return `unknown_argument`.

[Rerun instructions](../specs/015-reject-unknown-arguments/proof.md)

[Specification](../specs/015-reject-unknown-arguments/spec.md)
