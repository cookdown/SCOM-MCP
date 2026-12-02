# Proof: list an object's performance counters (story 012)

**Reader**: the developer, or the agent running the build, who needs to use `scom_list_performance_counters` or re-run its tests. The [spec](spec.md) holds the domain handoff and the out-of-scope list.

## What you can now do

From an MCP client, call `scom_list_performance_counters` with one monitored object's GUID (`objectId`), and optionally:
- `scope`: `object` (the default) for that object alone, or `computer` for its computer and every object on it;
- `nameFilter`: 1 to 256 characters, kept when the object, counter or instance name contains it, ignoring case;
- `limit`: 1 to 200, default 50.

The result lists the performance counters SCOM has collected, each under the object that owns it (`relation` `requested`, `computer` or `onComputer`), with its series ID, its rule, its newest sample in the last 24 hours (`lastSample`) and its sample count in that time (`samples24h`). With `scope: computer`, `computer` names the computer and how it was found (`hosting` or `containment`). `totals` and `truncated` say how much matched, and a computer's object set is capped at 200 (`objectsCut`). A `scope: object` call with no series returns an `empty` block that counts the performance-collection rules targeting the object's classes. A GUID that is no object returns `No object has ID <id>.` See [the tool contract](contracts/scom_list_performance_counters.md).

## Setup

1. The lab has SQL01 with SQL Server, Reporting Services and their packs, as [`tests/fixtures/lab/README.md`](../../tests/fixtures/lab/README.md) lists. The fixture is existing lab content, and nothing is written to the lab.
2. Record the fixture with `Get-PerformanceCountersFixture.ps1`, read-only, inside `tools/scom/Invoke-ScomPowerShell.ps1` as account B ([quickstart step 1](quickstart.md#step-1-the-fixture-record-read-only-l1-and-l2)). It checks L1 and L2 and writes `tests/fixtures/local/expected-performance-counters.json` ([criteria and format](../../tests/fixtures/README.md#performance-counters)). Run it again before each happy run.
3. The not-found script also needs story 005's `expected-alert-details.json` ([Alert details](../../tests/fixtures/README.md#alert-details)).
4. Use the MCP test profile `test-lab-mcp` from story 002.

## Run it

```powershell
dotnet build -c Release
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\012-list-performance-counters\tests\Get-PerformanceCountersFixture.ps1 -ManagementServer <management server> -ObjectId <object ID> }
pwsh specs/012-list-performance-counters/tests/test-performance-counters-not-found.ps1 -Profile test-lab-mcp
pwsh specs/012-list-performance-counters/tests/test-performance-counters-happy.ps1 -Profile test-lab-mcp
```

The scripts need PowerShell 7.5 or later.

## Coverage limits

These were not exercised by the checks:
- restricted roles;
- a management server not at UTC+0, since sample times come back without a zone;
- the cost on a large computer, an object set cut at 200, and a series read over more objects than SQL01's 32, which only the planning probe made;
- clusters and virtual servers, which the lab lacks, and so the `severalHosts`, `noComputer` and `severalComputers` reasons;
- a series read or a freshness read that reaches its 9,999 cap (`seriesCut`, `samplesCut`), and a counter with no sample in 24 hours: every returned fixture row had samples;
- groups as targets;
- a part failing into `unavailable`, including the empty path's failed `System.Computer` test, which gives the object note and lists `computer`;
- clock skew: freshness counts samples up to the MCP host's clock, so a management server clock running ahead would leave its newest samples uncounted;
- malformed inputs: a bad `objectId`, `scope`, `nameFilter` or `limit`;

## Verification

- [test-performance-counters-happy.ps1](tests/test-performance-counters-happy.ps1)
- [test-performance-counters-not-found.ps1](tests/test-performance-counters-not-found.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.
