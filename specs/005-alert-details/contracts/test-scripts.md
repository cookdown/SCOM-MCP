# Contract: story 005 test scripts

**Reader**: the implementer of the two test scripts.

Both scripts follow [story 002's test-script contract](../../002-mcp-test-harness/contracts/test-scripts.md), as story 004's do: `-Profile` is the only parameter and is required; they call `tests/Invoke-McpTest.ps1` unchanged with the one tool `scom_get_alert`; stdout is the summary followed by one `PASS` or `FAIL` line per assertion; exit 0 only when no line is `FAIL` and the harness exited 0; a passing run saves its result through `tests/Save-McpTestResult.ps1`, unchanged. This page lists only what story 005 adds.

## Scripts

| Script | Prompt |
|---|---|
| `specs/005-alert-details/tests/test-alert-details-happy.ps1` | Call `scom_get_alert` with `id` set to `<monitor alert id>`, then call it again with `id` set to `<rule alert id>`, then report both results. |
| `specs/005-alert-details/tests/test-alert-details-not-found.ps1` | Call `scom_get_alert` once with `id` set to `<fixed GUID>`, then report its result. |

The fixed GUID is committed in the not-found script. Results go to `specs/005-alert-details/tests/results/<script name without .ps1>.json`.

## Configuration

The happy path reads `tests/fixtures/local/expected-alert-details.json` ([format and criteria](../../../tests/fixtures/README.md#alert-details)). If the file, a key, or a value of the right form is missing, or the rule alert has no recorded `description`, print which and exit 1 before calling the harness. The not-found script needs no fixture file.

## Happy path

Results are matched to roles by `alert.id`, compared case-insensitively, not by call order.

1. exactly 2 calls
2. no MCP errors
3. no `error` in either result
4. one result's `alert.id` is the monitor alert and the other's is the rule alert

Then, for each role (lines name the role):

5. `raisedBy.kind` is `monitor` for the monitor alert and `rule` for the rule alert
6. `raisedBy.name` and `raisedBy.displayName` equal the recorded `workflowName` and `workflowDisplayName`
7. `raisedBy.managementPack.name` and `.sealed` equal the recorded `managementPackName` and `managementPackSealed`
8. `source.computer` equals the recorded `computer`
9. `source.class.displayName` equals the recorded `classDisplayName`
10. `context.data` is non-empty
11. `resolutionState.name` is present

And for the rule alert only:

12. `description` equals the recorded `description`
13. `description` contains no `{n}` placeholder (regex `\{\d+\}`)

Name and text comparisons are exact and case-sensitive, except GUIDs.

`notes`: `{ "contextLength": { "monitorAlert": <n>, "ruleAlert": <n> }, "contextTruncated": { "monitorAlert": <bool>, "ruleAlert": <bool> } }`. The proof uses these to say whether the cap was exercised. They are not assertions.

## Not found

1. exactly 1 call
2. no MCP errors
3. `error` is present and non-empty
4. `error` contains the fixed GUID (case-insensitive)
5. no `alert`

## Redaction

Nothing beyond story 002's rules and the [constitution's Redaction section](../../../.specify/memory/constitution.md#redaction). Alert, object, workflow, pack and class names, IDs and context are kept as they are.
