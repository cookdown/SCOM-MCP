# 012 · List an object's performance counters

`scom_list_performance_counters` finds collected series on one monitored object or its computer. Each row identifies its owner, series ID and collecting rule. When available, `lastSample` and `samples24h` show collection activity over the last day. `nameFilter` matches text in the performance object, counter or instance name. `limit` defaults to 50 and accepts 1–200. Check `truncated` for omitted matches and `objectsCut` when computer scope reaches its 200-object cap.

## Run it

1. Set `SCOM_SDK_PATH` to the SCOM SDK folder, then run `dotnet build -c Release`.
2. Register the server as in [001](001-scom-connection-test.md#run-it), then call `scom_list_performance_counters` with `objectId`, for example an alert's `source.id`.

To run the tests in PowerShell 7.5 or later, record the fixture first with `specs/012-list-performance-counters/tests/Get-PerformanceCountersFixture.ps1`, inside `tools/scom/Invoke-ScomPowerShell.ps1`. It only reads SCOM. Run it again before each happy run, and not while story 006's windows hold SQL01 in maintenance. [Fixture criteria](../tests/fixtures/README.md#performance-counters)

```powershell
pwsh specs/012-list-performance-counters/tests/test-performance-counters-not-found.ps1 -Profile test-lab-mcp
pwsh specs/012-list-performance-counters/tests/test-performance-counters-happy.ps1 -Profile test-lab-mcp
```

## Caveats

- If object scope shows no machine counters, use `scope: computer` to include its operating system, disks and network adapters.
- SCOM stores no units, and per-process counters exist only where a management pack collects them.
- `performanceRulesTargeting` counts rules only. A rule may be disabled, overridden or not yet run.
- Sample times come back from SCOM without a zone and are read as UTC. A management server not at UTC+0 is unverified.
- Restricted roles, clusters, groups as targets, and large computers are unverified.

## Details

- [Rerun the checks](../specs/012-list-performance-counters/proof.md)
- [Spec](../specs/012-list-performance-counters/spec.md): the domain handoff and what's out of scope
- [Tool contract](../specs/012-list-performance-counters/contracts/scom_list_performance_counters.md)
- [Test-script contract](../specs/012-list-performance-counters/contracts/test-scripts.md)
