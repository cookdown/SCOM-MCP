# Get SCOM overview

Call `scom_get_overview` with `{}` to count all visible open alerts, those raised in the last 24 hours, and those of severity 2 (Error). Supply `hours` from 1 to 168 to change the raised-time lookback. The result identifies the management group and echoes the inclusive UTC cutoff. The counts are separate reads. Check `unavailable` for any count SCOM could not read.

From a configured MCP client, call `scom_get_help` with `{"toolName":"scom_get_overview"}` for the installed input schema, examples and follow-up tools.

[Rerun instructions](../specs/021-get-scom-overview/proof.md) · [Specification and tool contract](../specs/021-get-scom-overview/spec.md)
