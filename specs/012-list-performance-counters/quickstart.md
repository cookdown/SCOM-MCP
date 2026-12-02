# Quickstart: the story 012 lab runs

**Reader**: whoever builds story 012 and runs its checks. The rules are in the [spec](spec.md) and the [contracts](contracts/), and the reasons are in [research](research.md).

## Before you start

- **The lab**: it has what [`tests/fixtures/lab/README.md`](../../tests/fixtures/lab/README.md) lists, including SQL01 with SQL Server, Reporting Services, and the SQL Server and Reporting Services packs.
- **Where to run**: SCOM steps run from the repository root on the test machine, inside `tools/scom/Invoke-ScomPowerShell.ps1`, with account B's `SCOM_USERNAME` and `SCOM_PASSWORD` set.
- **The MCP profile**: `test-lab-mcp`.
- **The local files**: `tests/fixtures/local/` is git-ignored, and a fresh checkout has none of it.
  - Step 1 makes this story's file.
  - The not-found script also needs story 005's `expected-alert-details.json` ([Alert details](../../tests/fixtures/README.md#alert-details)).
  - Step 5 needs every earlier story's file, made as its story's quickstart says.
- **No maintenance on SQL01**: story 006 puts SQL01 into maintenance, and an open window stops its collection. Run steps 1 to 4 before step 5, and end any story 006 window first.
- **No lab writes**: steps 1 to 4 only read SCOM. Only step 5's earlier fixtures write to the lab.

## Step 1: the fixture record (read-only, L1 and L2)

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\012-list-performance-counters\tests\Get-PerformanceCountersFixture.ps1 -ManagementServer <management server> -ObjectId 74c4f1e5-b78f-f62a-c4c5-86e06d817335 }
```

The ID is SQL01\SSRS in SCOMLAB. In another lab, use its Reporting Services instance ([criteria](../../tests/fixtures/README.md#performance-counters)).

- **The record**: the script writes `tests/fixtures/local/expected-performance-counters.json`, and prints each value with how it found it.
- **L1**: both fixture series have a sample in the last 24 hours. If not, the script stops with `FAIL`. That is the spec's first blocking condition: stop and ask for a scope decision.
- **L2**: SQL01's computer is not in maintenance. If it is, the script stops with `FAIL`: end story 006's window, then run it again.

Record both outcomes in [research R15](research.md#r15-lab-check-outcomes). Run the script again before each happy run.

## Step 2: build

1. Set `SCOM_SDK_PATH`, then run `dotnet build -c Release`. Expect 0 warnings.
2. Check that the numbers in `scom_list_performance_counters`'s description and parameter descriptions equal `PerformanceCounterLimits`:
   - 24 is `FreshnessHours`;
   - 50 is `DefaultLimit`;
   - 1 to 200 is `MaximumLimit`;
   - 200 objects is `MaximumObjects`;
   - 256 is `MaximumNameFilterLength`.
3. Check that story 009's `TimelineObjectSet` reads its set through `ObjectSubtree.Read` and makes no relationship read of its own.
4. Search the solution for `GetMonitoringPerformanceDataReader(` and `GetValueReader(`. They must appear only in `PerformanceReads`.

## Step 3: the two checks

```powershell
pwsh specs/012-list-performance-counters/tests/test-performance-counters-not-found.ps1 -Profile test-lab-mcp
pwsh specs/012-list-performance-counters/tests/test-performance-counters-happy.ps1 -Profile test-lab-mcp
```

Run step 1 again just before the happy run. The assertions are in [contracts/test-scripts.md](contracts/test-scripts.md).

## Step 4: development checks (read-only)

Take `computerId` and `masterDatabaseId` from `tests/fixtures/local/expected-performance-counters.json`. On 2026-11-20 they were `682a12dc-9736-8765-4ae1-e58c8ad20749` and `db76b747-0199-2d0e-9dfa-7cbae06ebf7d`.

```powershell
pwsh tests/Invoke-McpTest.ps1 -Profile test-lab-mcp -Tool scom_list_performance_counters -Prompt "Call scom_list_performance_counters once with objectId set to <computerId>, then report its result."
pwsh tests/Invoke-McpTest.ps1 -Profile test-lab-mcp -Tool scom_list_performance_counters -Prompt "Call scom_list_performance_counters once with objectId set to <objectId>, scope set to computer, nameFilter set to memory and limit set to 1, then report its result."
pwsh tests/Invoke-McpTest.ps1 -Profile test-lab-mcp -Tool scom_list_performance_counters -Prompt "Call scom_list_performance_counters once with objectId set to <masterDatabaseId> and scope set to computer, then report its result."
```

| Check | Expect (spec SC-003) |
|---|---|
| The empty result | `objects` empty, `empty.performanceRulesTargeting` 0, and the computer note with its `scope: computer` hint |
| The cap | one row, `truncated` true, and `totals.seriesMatched` above 1; the probe found 22 |
| The engine step | `computer.id` is `computerId`, with `foundBy` `containment` |

Record each outcome in the proof.

## Step 5: re-run every earlier story (SC-005)

Run in this order, so that no two lab writes overlap ([research R13](research.md#r13-re-running-earlier-stories-sc-005)). Run each script as its story's quickstart or `docs/` overview says.

| Order | Story | Before the run | Scripts |
|---|---|---|---|
| 1 | 001 | — | `test-connection-happy.ps1`, which records the effective identity; `test-connection-wrong-password.ps1` |
| 2 | 003 | The custom resolution state is in place ([Custom resolution state](../../tests/fixtures/README.md#custom-resolution-state)) | `test-resolution-states-happy.ps1`, `test-resolution-states-wrong-password.ps1` |
| 3 | 004 | The roles still qualify ([Recent alerts](../../tests/fixtures/README.md#recent-alerts)) | `test-recent-alerts-happy.ps1`, `test-recent-alerts-over-limit.ps1` |
| 4 | 005 | DC01's monitor alert is open ([Alert details](../../tests/fixtures/README.md#alert-details)) | `test-alert-details-happy.ps1`, `test-alert-details-not-found.ps1` |
| 5 | 007 | The newest state change is still retained ([Object details](../../tests/fixtures/README.md#object-details)) | `test-object-details-happy.ps1`, `test-object-details-not-found.ps1` |
| 6 | 008 | Both knowledge articles are present ([Workflow details](../../tests/fixtures/README.md#workflow-details)) | `test-workflow-details-happy.ps1`, `test-workflow-details-not-found.ps1` |
| 7 | the harness | — | `tests/Test-SaveMcpTestResult.ps1` |
| 8 | 010 | `Set-UpdateAlertFixture.ps1 -Phase RuleAlert` raises a fresh rule alert ([Alert update](../../tests/fixtures/README.md#alert-update)) | `test-update-alert-unknown-state.ps1`, `test-update-alert-happy.ps1` |
| 9 | 011 | `Set-AlertActionsFixture.ps1 -Phase Alert` finds the open fixture alert, or raises it once the object is old enough ([Alert actions](../../tests/fixtures/README.md#alert-actions)) | `test-alert-actions-not-found.ps1`, `test-alert-actions-happy.ps1` |
| 10 | 006 | `Set-MaintenanceFixture.ps1` opens the windows. End them with `-End` after the runs ([Maintenance overview](../../tests/fixtures/README.md#maintenance-overview)) | `test-maintenance-happy.ps1`, `test-maintenance-over-limit.ps1` |
| 11 | 009 | `Set-TimelineFixture.ps1` Start, then Finish once its window ends ([Object timeline](../../tests/fixtures/README.md#object-timeline)) | `test-object-timeline-happy.ps1`, `test-object-timeline-not-found.ps1` |

- Each passing re-run overwrites its story's local result.
- A failing re-run, or a fixture that can't be brought up, is a blocking condition. Stop and ask for a scope decision.

## Record

`proof.md` records:
- the verdict from each script;
- the three development-check outcomes;
- the lab check outcomes, in research R15;
- each re-run's outcome;
- the model and the Claude Code version;
- the effective identity, from story 001's re-run;
- the SDK reads chosen, and how long the fixture call took against the client's tool timeout;
- what is unverified (spec SC-004);
- the secret search and the time record.

Then write `docs/012-list-performance-counters.md`.
