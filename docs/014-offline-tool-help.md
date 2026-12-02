# Offline help for installed SCOM tools

Call `scom_get_help({})` for the installed catalogue. Choose a name and pass it back, for example `scom_get_help({"toolName":"scom_list_recent_alerts"})`. The response includes the inputs, a worked example, result meanings, limitations and the next ID to use.

Use the name exactly as it appears in `tools[].name`. Some clients display a prefix such as `mcp__fastlab__`. For a client entry called `mcp__fastlab__scom_get_alert`, pass `scom_get_alert` as the help argument. The alert guide walks through the raising workflow, source object and hosting relationship. [Investigating a hosted alert](005-alert-details.md#explain-a-hosted-alert)

To check the investigation guides against a published host, run `tests/Test-OperatorToolHelp.ps1 -HostExecutable <path-to-cookdown-scom-mcp.exe>` in PowerShell 7.4 or later. This exercises discovery, examples, named help and recovery from a client-prefixed name without a lab profile.

[Rerun instructions](../specs/014-offline-tool-help/proof.md)

[Specification](../specs/014-offline-tool-help/spec.md)
