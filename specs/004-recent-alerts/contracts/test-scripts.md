# Contract: story 004 test scripts

**Reader**: the implementer of the two test scripts.

Both scripts follow [story 002's test-script contract](../../002-mcp-test-harness/contracts/test-scripts.md): `-Profile` is the only parameter and is required; they call `tests/Invoke-McpTest.ps1` unchanged with the one tool `scom_list_recent_alerts`; stdout is the summary followed by one `PASS`, `FAIL` or `UNVERIFIED` line per assertion; exit 0 only when no line is `FAIL` and the harness exited 0; a passing run saves its result through `tests/Save-McpTestResult.ps1`, unchanged. This page lists only what story 004 adds.

## Scripts

| Script | Prompt | Assertions |
|---|---|---|
| `specs/004-recent-alerts/tests/test-recent-alerts-happy.ps1` | Call `scom_list_recent_alerts` once with `since` set to `<since>` and `limit` set to 200, then report its result. | see [Happy path](#happy-path) |
| `specs/004-recent-alerts/tests/test-recent-alerts-over-limit.ps1` | Call `scom_list_recent_alerts` once with `since` set to `<since>` and `limit` set to 2, then report its result. | see [Over limit](#over-limit) |

`<since>` is the configured value, written exactly as in the file. Results go to `specs/004-recent-alerts/tests/results/<script name without .ps1>.json`.

## Configuration

Both scripts read `tests/fixtures/local/expected-recent-alerts.json`. The happy path also reads `expected-resolution-state.json` in the same directory and applies story 003's validation. [Fixture criteria and input formats](../../../tests/fixtures/README.md)

If a file, a key, or a value of the right form is missing, print which and exit 1 before calling the harness.

## Happy path

One line each, in this order. Lines name fixture alerts by role.

1. exactly 1 call
2. no MCP errors (`mcpErrors` is 0)
3. no `error` in the result
4. `limit` is 200
5. `since` ends in `Z`, is at or after the configured `since`, and is less than 4 ms after it
6. `truncated` is `false`
7. the custom-state, trap older and trap newer alerts are present (one line each)
8. the before-window alert is absent
9. every row's `timeRaised` ends in `Z` and is at or after the echoed `since`
10. `timeRaised` is non-increasing down the list
11. trap newer comes before trap older
12. trap older's `lastModified` is later than trap newer's (fixture armed; if this fails the fixture is wrong, not the tool, and the run fails)
13. every row whose `resolutionState.code` is a built-in code has that code's built-in name (story 003's seven)
14. the custom-state alert has the configured custom code and name

Times are compared as `DateTimeOffset` values parsed from the strings, not as text. Name comparisons are exact and case-sensitive.

`notes`: `{ "rowCount": <rows>, "sinceEchoed": "<since>" }`.

## Over limit

1. exactly 1 call
2. no MCP errors
3. no `error` in the result
4. `limit` is 2
5. exactly 2 alerts
6. `truncated` is `true`
7. the first alert's `timeRaised` is at or after the second's

`notes`: `{ "rolesReturned": ["<role or id>", "<role or id>"] }`: each row's fixture role (for example `trapNewer`) when its `id` is a fixture GUID, otherwise its `id`. The proof uses this to say, where it can, whether the 2 rows are the newest 2 from the happy-path run. It is not an assertion.

## Redaction

*(Amended 2026-11-18 by the [constitution's Redaction section](../../../.specify/memory/constitution.md#redaction).)* Nothing beyond story 002's rules. The summary is printed and saved as it is: alert names, sources, IDs, fixture GUIDs and the custom state name are kept. `Save-McpTestResult.ps1` redacts only passwords and secret keys and refuses to write the profile's password.
