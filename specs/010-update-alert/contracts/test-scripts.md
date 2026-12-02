# Contract: story 010 test scripts

**Reader**: the implementer of the two test scripts.

Both scripts follow [story 002's test-script contract](../../002-mcp-test-harness/contracts/test-scripts.md), as stories 005 and 007 to 009's do:
- `-Profile` is the only parameter, and it is required.
- They call `tests/Invoke-McpTest.ps1` unchanged, with the one tool `scom_update_alert`.
- Stdout is the summary, followed by one `PASS` or `FAIL` line per assertion.
- They exit 0 only when no line is `FAIL` and the harness exited 0.
- A passing run saves its result through `tests/Save-McpTestResult.ps1`, unchanged.

This page lists only what story 010 adds.

## Scripts

`<run id>` is the time the script starts, in UTC, as `yyyyMMddHHmmss`.

| Script | Prompt |
|---|---|
| `specs/010-update-alert/tests/test-update-alert-happy.ps1` | Call `scom_update_alert` once with `alertId` set to `<ruleAlertId>`, `resolutionState` 255, `comment` "Cookdown update-alert test <run id>", `owner` "Cookdown test <run id>", `ticketId` "UA-<run id>" and `customField1` "<run id>", then report its result. The user has approved the comment text exactly as given. |
| `specs/010-update-alert/tests/test-update-alert-unknown-state.ps1` | Call `scom_update_alert` once with `alertId` set to `<ruleAlertId>` and `resolutionState` <unknownResolutionState>, then report its result. |

Results go to `specs/010-update-alert/tests/results/<script name without .ps1>.json`.

## Configuration

- **Fixture values**: both scripts read `tests/fixtures/local/expected-update-alert.json` ([format and criteria](../../../tests/fixtures/README.md#alert-update)).
  - The happy path needs `ruleAlertId` and `closedStateName`.
  - The unknown-state script needs `ruleAlertId` and `unknownResolutionState`.
- **Identity**: the happy path takes the expected identity from the profile's `SCOM_USERNAME`, as story 001's connection test does.
- **Missing values**: if the file, a key, a value of the right form or `SCOM_USERNAME` is missing, the script prints which one and exits 1 before calling the harness.
- **One run per rule alert**: a rule alert serves one happy run, because the run closes it. Raise a fresh one before each happy run (quickstart step 4). A `FAIL` on `changed` straight after an earlier pass usually means the alert was reused.

## Happy path

1. exactly 1 call
2. no MCP errors
3. no `error`, and no `confirmationNeeded`
4. `alert.id` equals the recorded `ruleAlertId`
5. `changed` holds exactly `resolutionState`, `owner`, `ticketId` and `customField1`, in any order
6. `alert.resolutionState.code` is 255, and `alert.resolutionState.name` equals the recorded `closedStateName`
7. `alert.owner`, `alert.ticketId` and `alert.customField1` each equal the value sent
8. `alert.timeResolved` is present, and parses as a UTC time ending in `Z`
9. `historyEntry.comments` equals the comment sent, exactly
10. `alert.lastModifiedBy`, `alert.resolvedBy` and `historyEntry.modifiedBy` each equal `SCOM_USERNAME`, without regard to case

GUIDs are compared without regard to case, and texts exactly. Times are checked for their form only. SCOM's clock and the test machine's may differ, so no time is compared with the run.

`notes`: `{ "runId": "<run id>", "changed": [...], "lastModified": "<time>", "historyEntryTime": "<time>" }`. The proof uses these. They are not assertions.

## Unknown state

1. exactly 1 call
2. no MCP errors
3. `error` equals `Resolution state <code> is not in this management group's catalogue. Use a code from scom_list_resolution_states.` exactly, with the recorded code, so that a generic failure that happens to mention the code doesn't pass
4. no `alert`, and no `confirmationNeeded`

## Development checks

Not committed scripts. Each runs once through `tests/Invoke-McpTest.ps1` directly ([quickstart step 5](../quickstart.md#step-5-development-checks-lab-write)), and the proof records its outcome.

## Redaction

Nothing beyond story 002's rules and the [constitution's Redaction section](../../../.specify/memory/constitution.md#redaction). Comments, owner and ticket texts, IDs and account names are kept as they are.
