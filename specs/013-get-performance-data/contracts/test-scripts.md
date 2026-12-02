# Contract: story 013 test scripts

**Reader**: the implementer of the two test scripts and the recorder.

Both scripts follow [story 002's test-script contract](../../002-mcp-test-harness/contracts/test-scripts.md), as stories 005 and 007 to 012 do:
- `-Profile` is the only parameter, and it is required.
- They call `tests/Invoke-McpTest.ps1` unchanged, with the one tool `scom_get_performance_data`.
- Stdout is the summary, followed by one `PASS` or `FAIL` line per assertion.
- They exit 0 only when no line is `FAIL` and the harness exited 0.
- A passing run saves its result through `tests/Save-McpTestResult.ps1`, unchanged.

This page lists only what story 013 adds.

## Scripts

| Script | Prompt |
|---|---|
| `specs/013-get-performance-data/tests/test-performance-data-happy.ps1` | Call `scom_get_performance_data` once with `objectId` set to `<objectId>` and `seriesId` set to `<ssrsSeriesId>`, then report its result. |
| `specs/013-get-performance-data/tests/test-performance-data-wrong-owner.ps1` | Call `scom_get_performance_data` once with `objectId` set to `<objectId>` and `seriesId` set to `<osSeriesId>`, then report its result. |

Neither prompt passes `from`, `to` or `bucket`. Results go to `specs/013-get-performance-data/tests/results/<script name without .ps1>.json`.

## Configuration

- **Both scripts** read `tests/fixtures/local/expected-performance-counters.json`, story 012's record ([format](../../../tests/fixtures/README.md#performance-counters)): `objectId`, `ssrsSeriesId`, `operatingSystemId`, `osSeriesId`.
- **The happy path** also reads `tests/fixtures/local/expected-performance-data.json`, this story's record ([format](../../../tests/fixtures/README.md#performance-data)): `seriesId`, which must equal `ssrsSeriesId`, and `collection`.
- **Missing values**: a missing file, key or value of the right form, or a `seriesId` that doesn't match, is printed and exits 1 before the harness is called.
- **Before a happy run**: run story 012's recorder, then this story's ([quickstart step 1](../quickstart.md#step-1-the-fixture-records-read-only-l1-to-l3)).

## Happy path

1. exactly 1 call
2. no MCP errors
3. no `error`, `data` is present, and `data` has no `unavailable`
4. `series.seriesId` equals `ssrsSeriesId`, and `series.object.id` equals `objectId`
5. `state` is `samplesPresent`, and `source` is `operationalDatabase`
6. `window.from` and `window.to` parse as UTC times ending in `Z`; `window.to − window.from` is exactly 24 hours; `window.to` is within 60 seconds of the script's clock when it started the harness, or after it and before it ended
7. `points` has 1 to 200 entries, and every point with `n` above 0 has `min ≤ avg ≤ max`
8. `truncated` is false, and `summary.samples` equals the sum over `points` of `n` plus `nulls` (0 when absent)
9. `collection.intervalSeconds`, `collection.optimized` and `collection.overridden` equal the recorded `collection`

GUIDs are compared without regard to case. Values are not compared with any number, because they drift daily.

`notes`: `{ "samples": n, "nullSamples": n, "points": n, "bucket": "…", "medianIntervalSeconds": n, "gaps": n, "mayStillArrive": b }`. The proof uses these. They are not assertions.

## Wrong owner

1. exactly 1 call
2. no MCP errors
3. `error` is present and contains `operatingSystemId` in lower-case `D` format, and contains `osSeriesId` and `objectId`
4. `error` starts with `Series ` and contains `Call again with that objectId.`, so a generic failure that happens to mention the GUIDs doesn't pass
5. no `data`

The owner's display name is not asserted, so a lab whose operating system is named differently still passes.

## The recorder

`specs/013-get-performance-data/tests/Get-PerformanceDataFixture.ps1`, run inside `tools/scom/Invoke-ScomPowerShell.ps1`, with `-ManagementServer` as its only parameter. It connects as story 012's recorder does. It reads `ssrsSeriesId` and `objectId` from story 012's record, then from SCOM: the series by ID, its rule, the rule's overrideable parameters, and the resultant overrides on the object ([research R6](../research.md#r6-collection) and [R15](../research.md#r15-fixture-and-its-recorder)). It prints each value and writes `tests/fixtures/local/expected-performance-data.json`. It calls only reading members.

It stops with `FAIL <reason>` and writes nothing when story 012's record is missing, the series' owner isn't `objectId`, or the rule has no literal interval (L3).

## Development checks

Not committed scripts. Each runs once through `tests/Invoke-McpTest.ps1` directly ([quickstart step 4](../quickstart.md#step-4-development-checks-read-only)), and the proof records its outcome.

## Redaction

Nothing beyond story 002's rules and the [constitution's Redaction section](../../../.specify/memory/constitution.md#redaction).
