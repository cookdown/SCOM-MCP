# Contract: story 007 test scripts

**Reader**: the implementer of the two test scripts.

Both scripts follow [story 002's test-script contract](../../002-mcp-test-harness/contracts/test-scripts.md), as story 005's do:
- `-Profile` is the only parameter, and it is required.
- They call `tests/Invoke-McpTest.ps1` unchanged, with the one tool `scom_get_object`.
- Stdout is the summary followed by one `PASS` or `FAIL` line per assertion.
- They exit 0 only when no line is `FAIL` and the harness exited 0.
- A passing run saves its result through `tests/Save-McpTestResult.ps1`, unchanged.

This page lists only what story 007 adds.

## Scripts

| Script | Prompt |
|---|---|
| `specs/007-object-details/tests/test-object-details-happy.ps1` | Call `scom_get_object` once with `objectId` set to `<fixture object id>` and no other argument, then report its result. |
| `specs/007-object-details/tests/test-object-details-not-found.ps1` | Call `scom_get_object` once with `objectId` set to `<story 005 monitor alert id>`, then report its result. |

Results go to `specs/007-object-details/tests/results/<script name without .ps1>.json`.

## Configuration

Both scripts read `tests/fixtures/local/expected-object-details.json` ([format and criteria](../../../tests/fixtures/README.md#object-details)). The not-found script needs only `alertId`. If the file, a key, or a value of the right form is missing, print which and exit 1 before calling the harness.

## Happy path

1. exactly 1 call
2. no MCP errors
3. no `error`
4. `object.id` equals the fixture object's ID (case-insensitive)
5. `displayName` and `path` equal the recorded values
6. `classes` contains an entry whose `name` equals the recorded `className`
7. `host.displayName` equals the recorded `hostDisplayName`
8. `health.state` equals the recorded `healthState`
9. `health.stateLastModified` is present
10. for each recorded aggregate, `health.aggregates` has an entry with that `name` and its recorded `state` (one line per aggregate)
11. `maintenance.inMaintenance` is `false`
12. `history.changes` is non-empty and holds at most 10 entries
13. the first entry's `timeGenerated` equals the recorded `newestChange.timeGenerated` to the second
14. the first entry's `newState` equals the recorded `newestChange.newState`
15. no `unavailable`

Name and text comparisons are exact and case-sensitive, except GUIDs. `timeGenerated` is compared as an instant, ignoring fractional seconds, because the SDK returns more precision than the recorded value may carry.

`notes`: `{ "historyCount": <n>, "historyTruncated": <bool>, "aggregateCount": <n>, "isAvailable": <bool> }`. The proof uses these. They are not assertions.

## Not found

1. exactly 1 call
2. no MCP errors
3. `error` is present and non-empty
4. `error` equals `No object has ID <alert ID>.` exactly, with the ID in lower-case `D` format (FR-005), so that a generic failure that happens to mention the ID does not pass
5. no `object`

## Redaction

Nothing beyond story 002's rules and the [constitution's Redaction section](../../../.specify/memory/constitution.md#redaction). Object, class, host and monitor names and IDs are kept as they are.
