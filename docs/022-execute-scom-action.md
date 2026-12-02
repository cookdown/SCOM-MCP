# 022 · Execute a SCOM action

Use `scom_get_alert_actions` to select one installed task, standalone diagnostic or plain recovery and get the exact object ID. Call `scom_execute_action` to preview the action, object, task parameters, applicable monitor event and warnings. After the operator approves that exact preview, confirm with the same inputs and its unexpired token. Include the exact `stateChangeEventId` for a diagnostic or recovery.

SCOM applies the server account's permissions. Every diagnostic preview and confirmation checks the management group's installed recovery definitions. A known link or an unavailable catalogue stops the diagnostic. The tool also refuses resetting and chained recoveries and hidden tasks.

For a known run, pass `runId` with the same action and object to read its status. After `submissionUnknown`, leave out `confirm` and `previewToken` to look for a recent run. Check Task Status or Health Explorer before drawing a conclusion. Even an empty lookup leaves submission uncertain, so avoid resubmitting the action. [Specification](../specs/022-execute-scom-action/spec.md)

[Rerun instructions](../specs/022-execute-scom-action/proof.md)
