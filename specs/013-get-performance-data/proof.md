# Proof: read one counter's history (story 013)

**Reader**: the developer, or the agent running the build, who needs to use `scom_get_performance_data` or re-run its tests. The [spec](spec.md) holds the domain handoff and the out-of-scope list.

## What you can now do

From an MCP client, call `scom_get_performance_data` with one object's GUID (`objectId`) and the series ID that `scom_list_performance_counters` lists for one of its counters (`seriesId`), and optionally:
- `from` and `to`: the window, ISO 8601 in UTC ending in `Z`; it defaults to the last 24 hours, `to` may not be later than now, and the window may be at most the performance retention SCOM reports (7 days in the lab);
- `bucket`: `auto` (the default), `5m`, `15m`, `1h` or `1d`. `auto` picks the smallest size of at least 3 × the rule's collection interval, or the median sample interval when the interval can't be read. A size that would give more than 200 points is widened.

The result gives the series and its owner, the window used with the retention and where it came from (`read` or `assumed`), the state (`samplesPresent`, `onlyNullSamples` or `noSamplesInWindow`), a summary (sample and null counts, min and max with their times, mean, last value and median interval), up to 200 buckets with `avg`, `min`, `max` and `n` (empty buckets left out, never filled), the partial buckets, the five longest gaps, the collecting rule's interval and optimized-collection settings (`collection`), `mayStillArrive` for a window ending in the last 15 minutes, and `truncated`. A series owned by another object is refused with an error that names the owner. A window over retention is refused before any sample is read. See [the tool contract](contracts/scom_get_performance_data.md).

Use `scom_get_help` with the performance tool name for its detailed contract.

## Setup

1. The lab has SQL01 with SQL Server, Reporting Services and their packs, as [`tests/fixtures/lab/README.md`](../../tests/fixtures/lab/README.md) lists. The fixture is existing lab content shared with story 012, and nothing is written to the lab.
2. Record story 012's fixture with `Get-PerformanceCountersFixture.ps1` (L1 and L2), then this story's with `Get-PerformanceDataFixture.ps1` (L3), both read-only, inside `tools/scom/Invoke-ScomPowerShell.ps1` as account B ([quickstart step 1](quickstart.md#step-1-the-fixture-records-read-only-l1-to-l3)). They write `tests/fixtures/local/expected-performance-counters.json` and `expected-performance-data.json` ([criteria and format](../../tests/fixtures/README.md#performance-data)). Run both again before each happy run, and not while story 006's windows hold SQL01 in maintenance.
3. Use the MCP test profile `test-lab-mcp` from story 002.

## Run it

```powershell
dotnet build -c Release
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\012-list-performance-counters\tests\Get-PerformanceCountersFixture.ps1 -ManagementServer <management server> -ObjectId <object ID> }
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\013-get-performance-data\tests\Get-PerformanceDataFixture.ps1 -ManagementServer <management server> }
pwsh specs/013-get-performance-data/tests/test-performance-data-wrong-owner.ps1 -Profile test-lab-mcp
pwsh specs/013-get-performance-data/tests/test-performance-data-happy.ps1 -Profile test-lab-mcp
```

The scripts need PowerShell 7.5 or later.

## Verification

- [test-performance-data-happy.ps1](tests/test-performance-data-happy.ps1)
- [test-performance-data-wrong-owner.ps1](tests/test-performance-data-wrong-owner.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.

Coverage gaps include restricted roles, non-UTC management servers, clock skew, retention-boundary grooming, instance-scoped overrides, capped chunks, null-only samples, wider rollups and configuration-read failures. The happy and wrong-owner tests cannot establish behaviour across these cases.
