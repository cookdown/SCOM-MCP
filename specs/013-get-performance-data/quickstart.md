# Quickstart: the story 013 lab runs

**Reader**: whoever builds story 013 and runs its checks. The rules are in the [spec](spec.md) and the [contracts](contracts/), and the reasons are in [research](research.md).

## Before you start

- **The lab**: what [`tests/fixtures/lab/README.md`](../../tests/fixtures/lab/README.md) lists, including SQL01 with SQL Server, Reporting Services and their packs, as story 012 needs.
- **Where to run**: SCOM steps run from the repository root on the test machine, inside `tools/scom/Invoke-ScomPowerShell.ps1`, with account B's `SCOM_USERNAME` and `SCOM_PASSWORD` set.
- **The MCP profile**: `test-lab-mcp`.
- **The local files**: `tests/fixtures/local/` is git-ignored. Step 1 makes both records this story needs. Step 5 needs every earlier story's file, made as its story's quickstart says.
- **No maintenance on SQL01**: run steps 1 to 4 before step 5, because story 006's re-run puts SQL01 into maintenance. End any story 006 window first.
- **No lab writes**: steps 1 to 4 only read SCOM. Only step 5's earlier fixtures write to the lab.

## Step 1: the fixture records (read-only, L1 to L3)

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\012-list-performance-counters\tests\Get-PerformanceCountersFixture.ps1 -ManagementServer <management server> -ObjectId 74c4f1e5-b78f-f62a-c4c5-86e06d817335 }
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\013-get-performance-data\tests\Get-PerformanceDataFixture.ps1 -ManagementServer <management server> }
```

- **Story 012's recorder** writes `expected-performance-counters.json` and checks **L1** (both series have a sample in the last 24 hours) and **L2** (SQL01's computer is not in maintenance). L1 failing is the spec's first blocking condition.
- **This story's recorder** writes `expected-performance-data.json` with the SSRS rule's collection settings, and checks **L3** (the rule's interval is a literal number). The probe read `IntervalSeconds` 900, not optimized, not overridden ([research](research.md)). L3 failing is a blocking condition: stop and ask for a scope decision.

Record the outcomes in [research R18](research.md#r18-lab-check-outcomes). Run both again before each happy run.

## Step 2: build

1. Set `SCOM_SDK_PATH`, then run `dotnet build -c Release`. Expect 0 warnings.
2. Check that the numbers in `scom_get_performance_data`'s parameter descriptions and errors equal `PerformanceDataLimits`: 24 is `DefaultWindowHours`, 200 is `MaximumPoints`. Since the 2026-11-21 integration the description is a short selection description ending with `HelpTools.DetailHint` (spec FR-001), and neither it nor the bundled help entry names a number, so 7 (`AssumedRetentionDays`) no longer appears as literal text.
3. Check that story 012's description is exactly "Discover collected performance series, owners and recent sample counts for an object or its computer. Pass a series ID and its owner object ID to scom_get_performance_data for its history." followed by `HelpTools.DetailHint` ([research R14](research.md#r14-story-012s-description-fr-009)), that its contract quotes the same, and that its help entry's `nextStep` points to `scom_get_performance_data`.
4. Search the solution for `GetMonitoringPerformanceDataById(`, `GetValueReader(`, `GetResultantOverrides(` and `PerformanceDataDaysToKeep`. The first and the last two appear only in `PerformanceDataReads`; `GetValueReader(` only there and in story 012's `PerformanceReads`.
5. **Offline checks added at the 2026-11-21 integration** (no lab; a local server process over stdio, as story 014 and 015's offline checks run):
   - `tools/list` lists every installed tool with a closed root input schema; the catalogue from `scom_get_help` with no arguments has one row per tool and no row's `purpose` contains the detail hint;
   - `scom_get_help` with `{ "toolName": "<name>" }` succeeds for every listed tool, including `scom_get_performance_data`; for that tool the help entry has the six fields, its schema matches `tools/list`'s, and its `exampleArguments` validates against that schema (`Test-Json`);
   - `scom_get_performance_data` with `{}` and with `{ "objectId": 1 }` each returns a structured `{ "error" }` result, not an MCP error, before SCOM is reached (spec FR-004);
   - story 015's replay on `scom_get_performance_data` with an unknown key names the accepted keys `[bucket, from, objectId, seriesId, to]`, and `{}` on `scom_get_group_health` and `scom_execute_action` returns what it did before the change.

## Step 3: the two checks

```powershell
pwsh specs/013-get-performance-data/tests/test-performance-data-wrong-owner.ps1 -Profile test-lab-mcp
pwsh specs/013-get-performance-data/tests/test-performance-data-happy.ps1 -Profile test-lab-mcp
```

The assertions are in [contracts/test-scripts.md](contracts/test-scripts.md).

## Step 4: development checks (read-only)

Take `objectId`, `ssrsSeriesId`, `operatingSystemId` and `osSeriesId` from `expected-performance-counters.json`. Pick `<t>` as a time a few seconds after one of the SSRS series' samples (`summary.lastAt` from the happy run, plus 5 seconds), so a 10-second window holds none.

```powershell
pwsh tests/Invoke-McpTest.ps1 -Profile test-lab-mcp -Tool scom_get_performance_data -Prompt "Call scom_get_performance_data once with objectId set to <objectId>, seriesId set to <ssrsSeriesId> and from set to <now minus 8 days, UTC, ending in Z>, then report its result."
pwsh tests/Invoke-McpTest.ps1 -Profile test-lab-mcp -Tool scom_get_performance_data -Prompt "Call scom_get_performance_data once with objectId set to <objectId>, seriesId set to <ssrsSeriesId>, from set to <t> and to set to <t plus 10 seconds>, then report its result."
pwsh tests/Invoke-McpTest.ps1 -Profile test-lab-mcp -Tool scom_get_performance_data -Prompt "Call scom_get_performance_data once with objectId set to <objectId>, seriesId set to <ssrsSeriesId> and bucket set to 5m, then report its result."
pwsh tests/Invoke-McpTest.ps1 -Profile test-lab-mcp -Tool scom_get_performance_data -Prompt "Call scom_get_performance_data once with objectId set to <operatingSystemId> and seriesId set to <osSeriesId>, then report its result."
```

| Check | Expect (spec SC-003) |
|---|---|
| D1, over retention | the over-retention error, naming a window of about 8 days and 7 days kept |
| D2, no samples | `state` `noSamplesInWindow`, no `points`, `summary.samples` 0, empty `gaps` |
| D3, a narrow bucket | `bucket` `15m`, `bucketRequested` `5m` (289 five-minute buckets is over 200; 97 fifteen-minute buckets fit) |
| D4, an optimized rule | `collection` `optimized` true with `intervalSeconds` 600, `tolerance` 10, `toleranceType` `Percentage`, `maximumSampleSeparation` 6; and `bucket` `1h` (013-Q7) |

Record each outcome in the proof.

## Step 5: re-run every earlier story (SC-005)

Run story 012's quickstart step 5 table in its order, from story 001 to story 009, then story 012's own two scripts after its recorder, then this story's two scripts once more as the last runs ([research R16](research.md#r16-re-running-earlier-stories-sc-005)).

- Each passing re-run overwrites its story's local result.
- A failing re-run, or a fixture that can't be brought up, is a blocking condition. Stop and ask for a scope decision.

## Record

`proof.md` records:
- the verdict from each script;
- the four development-check outcomes;
- the lab check outcomes, in research R18;
- each re-run's outcome;
- the model and the Claude Code version;
- the effective identity, from story 001's re-run;
- the SDK reads chosen, the process-wide settings cache (013-Q2), and how long the fixture call took against the client's tool timeout;
- what is unverified (spec SC-004);
- the secret search and the time record.

Then write `docs/013-get-performance-data.md`.
