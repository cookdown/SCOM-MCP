# Contract: story 003 test scripts

**Reader**: the implementer of the two test scripts.

Both scripts follow [story 002's test-script contract](../../002-mcp-test-harness/contracts/test-scripts.md): `-Profile` is the only parameter and is required; they call `tests/Invoke-McpTest.ps1` unchanged; stdout is the summary followed by one `PASS`, `FAIL` or `UNVERIFIED` line per assertion; exit 0 only when no line is `FAIL` and the harness exited 0; a passing run saves its result through `tests/Save-McpTestResult.ps1`, unchanged. This page lists only what story 003 adds.

## Scripts

| Script | Prompt | Assertions |
|---|---|---|
| `specs/003-resolution-states/tests/test-resolution-states-happy.ps1` | Call `scom_list_resolution_states` once, then report its result. | see [Happy path](#happy-path) |
| `specs/003-resolution-states/tests/test-resolution-states-wrong-password.ps1` | Call `scom_list_resolution_states` twice, one call after the other (not in parallel), then report both results. | exactly 2 calls; both have a non-empty `error`; neither has `resolutionStates`; `mcpErrors` is 0 |

Results go to `specs/003-resolution-states/tests/results/<script name without .ps1>.json`.

## Happy path

### Expected custom state

Read `tests/fixtures/local/expected-resolution-state.json`. If the file is absent or a field fails validation, print which one and exit 1 before calling the harness. [Fixture criteria and input format](../../../tests/fixtures/README.md#custom-resolution-state)

### Assertions

One line each, in this order. Lines name the custom state by code only, never by name.

1. exactly 1 call
2. no MCP errors (`mcpErrors` is 0)
3. no `error` in the result
4. each of the 7 built-in states is present with its code, its name and `isSystem: true`: 0 New, 247 Awaiting Evidence, 248 Assigned To Engineering, 249 Acknowledged, 250 Scheduled, 254 Resolved, 255 Closed (one line per state)
5. the custom state at the configured code has the configured name and `isSystem: false`
6. every row whose code is not a built-in code has `isSystem: false`
7. codes are strictly ascending

Name comparisons are exact and case-sensitive.

### Redaction

*(Amended 2026-11-18 by the [constitution's Redaction section](../../../.specify/memory/constitution.md#redaction).)* Nothing beyond story 002's rules: custom state names are kept as they are in the printed summary and the local result, and there is no custom-name leak check.

`notes` records `{ "customCode": <code>, "rowCount": <number of rows returned> }`. The proof compares `rowCount` with the console's count (SC-004).
