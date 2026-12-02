# Contract: story 012 test scripts

**Reader**: the implementer of the two test scripts.

Both scripts follow [story 002's test-script contract](../../002-mcp-test-harness/contracts/test-scripts.md), as the scripts of stories 005 and 007 to 011 do:
- `-Profile` is the only parameter, and it is required.
- They call `tests/Invoke-McpTest.ps1` unchanged, with the one tool `scom_list_performance_counters`.
- Stdout is the summary, followed by one `PASS` or `FAIL` line per assertion.
- They exit 0 only when no line is `FAIL` and the harness exited 0.
- A passing run saves its result through `tests/Save-McpTestResult.ps1`, unchanged.

This page lists only what story 012 adds.

## Scripts

| Script | Prompt |
|---|---|
| `specs/012-list-performance-counters/tests/test-performance-counters-happy.ps1` | Call `scom_list_performance_counters` once with `objectId` set to `<objectId>`, `scope` set to computer and `nameFilter` set to memory, then report its result. |
| `specs/012-list-performance-counters/tests/test-performance-counters-not-found.ps1` | Call `scom_list_performance_counters` once with `objectId` set to `<story 005 monitorAlert.id>`, then report its result. |

Neither prompt passes `limit`, so the default applies. Results go to `specs/012-list-performance-counters/tests/results/<script name without .ps1>.json`.

## Configuration

- **Happy path**: it reads `tests/fixtures/local/expected-performance-counters.json` ([format and criteria](../../../tests/fixtures/README.md#performance-counters)). It needs `objectId`, `computerId`, `operatingSystemId`, `ssrsSeriesId` and `osSeriesId`.
- **Not found**: it reads `monitorAlert.id` from story 005's `tests/fixtures/local/expected-alert-details.json` ([Alert details](../../../tests/fixtures/README.md#alert-details)).
- **Missing values**: if a file, a key or a value of the right form is missing, the script prints which one and exits 1 before calling the harness.
- **Before a happy run**: run `Get-PerformanceCountersFixture.ps1` ([quickstart step 1](../quickstart.md#step-1-the-fixture-record-read-only-l1-and-l2)). It is read-only, and it checks that both series have a sample in the last 24 hours and that SQL01's computer is not in maintenance.

## Happy path

1. exactly 1 call
2. no MCP errors
3. no `error`, `counters` is present, and `counters` has no `unavailable`
4. `counters.objectId` equals `objectId`, `counters.scope` is `computer`, and `counters.nameFilter` is `memory`
5. `computer.id` equals `computerId`, and `computer.foundBy` is `hosting`
6. the first entry in `objects` has `id` `objectId` and `relation` `requested`. Its `counters` hold a row whose `seriesId` is `ssrsSeriesId`, with a `lastSample` that parses as a UTC time ending in `Z` and `samples24h` above 0
7. `objects` holds an entry with `id` `operatingSystemId` and `relation` `onComputer`. Its `counters` hold a row whose `seriesId` is `osSeriesId`, with a `lastSample` that parses as a UTC time ending in `Z` and `samples24h` above 0
8. every returned row has `memory`, ignoring case, in its `objectName`, `counterName` or `instanceName`
9. `totals.returned` equals the number of rows across `objects`, and `truncated` is true exactly when `totals.seriesMatched` exceeds `totals.returned`

GUIDs are compared without regard to case, and texts exactly. Times are checked for their form only. No count is asserted, because the lab's values drift.

`notes`: `{ "objectsRead": n, "seriesRead": n, "seriesMatched": n, "returned": n, "ssrsSamples24h": n, "osSamples24h": n }`. The proof uses these. They are not assertions.

## Not found

1. exactly 1 call
2. no MCP errors
3. `error` equals `No object has ID <alertId>.` exactly, with the GUID in lower-case `D` format, so that a generic failure that happens to mention the GUID doesn't pass
4. no `counters`

## Development checks

Not committed scripts. Each runs once through `tests/Invoke-McpTest.ps1` directly ([quickstart step 4](../quickstart.md#step-4-development-checks-read-only)), and the proof records its outcome.

## Redaction

Nothing beyond story 002's rules and the [constitution's Redaction section](../../../.specify/memory/constitution.md#redaction). Names, labels, IDs and account names are kept as they are.
