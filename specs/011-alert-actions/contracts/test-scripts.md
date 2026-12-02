# Contract: story 011 test scripts

**Reader**: the implementer of the two test scripts.

Both scripts follow [story 002's test-script contract](../../002-mcp-test-harness/contracts/test-scripts.md), as the scripts of stories 005 and 007 to 010 do:
- `-Profile` is the only parameter, and it is required.
- They call `tests/Invoke-McpTest.ps1` unchanged, with the one tool `scom_get_alert_actions`.
- Stdout is the summary, followed by one `PASS` or `FAIL` line per assertion.
- They exit 0 only when no line is `FAIL` and the harness exited 0.
- A passing run saves its result through `tests/Save-McpTestResult.ps1`, unchanged.

This page lists only what story 011 adds.

## Scripts

| Script | Prompt |
|---|---|
| `specs/011-alert-actions/tests/test-alert-actions-happy.ps1` | Call `scom_get_alert_actions` once with `alertId` set to `<alertId>`, then report its result. |
| `specs/011-alert-actions/tests/test-alert-actions-not-found.ps1` | Call `scom_get_alert_actions` once with `alertId` set to `<story 007 objectId>`, then report its result. |

Neither prompt passes `limit`, so the default applies. Results go to `specs/011-alert-actions/tests/results/<script name without .ps1>.json`.

## Configuration

- **Happy path**: it reads `tests/fixtures/local/expected-alert-actions.json` ([format and criteria](../../../tests/fixtures/README.md#alert-actions)). It needs:
  - `alertId`, `monitorName` and `monitorState`;
  - `diagnosticId` and `diagnosticEnabled`;
  - `resettingRecoveryId` and `chainedRecoveryId`, and `resettingRecoveryEnabled` and `chainedRecoveryEnabled`;
  - `taskId`.
- **Not found**: it reads `objectId` from story 007's `tests/fixtures/local/expected-object-details.json` ([Object details](../../../tests/fixtures/README.md#object-details)).
- **Missing values**: if a file, a key or a value of the right form is missing, the script prints which one and exits 1 before calling the harness.
- **Before a happy run**: run `Set-AlertActionsFixture.ps1 -Phase Alert` (quickstart step 1). It finds the open fixture alert, or raises a new one, and records it.

## Happy path

1. exactly 1 call
2. no MCP errors
3. no `error`, and no `actions.unavailable`
4. `alert.id` equals `alertId`; `alert.raisedBy.kind` is `monitor`; `alert.raisedBy.name` equals `monitorName`
5. `update.runWith` is `scom_update_alert`, and `update.fields` holds exactly these 15 entries, in this order: `comment`, `resolutionState`, `owner`, `ticketId`, `customField1`, `customField2`, …, `customField10`, `clear`
6. `reset`, `recalculate`, `diagnostics`, `recoveries` and `tasks` each have `runWith` `console` and a non-empty `consoleHint`
7. `reset.available` is true; `reset.currentState` equals `monitorState`; `reset.monitor.name` equals `monitorName`; `reset.monitor.kind` is `unit`; `reset.autoResolve` is true; `reset.stateLastModified` parses as a UTC time ending in `Z`
8. `recalculate.available` is true
9. `diagnostics.items` holds a row whose `id` is `diagnosticId`, with `executeOnState` Critical and `enabled` equal to `diagnosticEnabled`
10. `recoveries.items` holds a row whose `id` is `resettingRecoveryId`, with `resetsMonitor` true, `executeOnState` Critical and `enabled` equal to `resettingRecoveryEnabled`. It also holds a row whose `id` is `chainedRecoveryId`, with `afterDiagnostic` equal to `diagnosticId`, no `executeOnState`, and `enabled` equal to `chainedRecoveryEnabled`.
11. `tasks.items` holds a row whose `id` is `taskId`, and no row whose `name` is `System.Health.GetMonitorState`, `System.Health.ResetState` or `System.Health.TriggerState`
12. `diagnostics`, `recoveries` and `tasks` each have `truncated` false and `total` equal to the number of their `items`

GUIDs are compared without regard to case, and texts exactly. Times are checked for their form only.

`notes`: `{ "taskTotal": n, "diagnosticTotal": n, "recoveryTotal": n, "stateLastModified": "<time>" }`. The proof uses these. They are not assertions.

## Not found

1. exactly 1 call
2. no MCP errors
3. `error` equals `No alert has ID <objectId>.` exactly, with the GUID in lower-case `D` format, so that a generic failure that happens to mention the GUID doesn't pass
4. no `actions`

## Development checks

Not committed scripts. Each runs once through `tests/Invoke-McpTest.ps1` directly ([quickstart step 4](../quickstart.md#step-4-development-checks-read-only)), and the proof records its outcome.

## Redaction

Nothing beyond story 002's rules and the [constitution's Redaction section](../../../.specify/memory/constitution.md#redaction). Names, descriptions, IDs and account names are kept as they are.
