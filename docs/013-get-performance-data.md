# 013 · Read one counter's history

`scom_get_performance_data` reads one series from the operational database using its owner's `objectId` and its `seriesId`. The UTC window defaults to the last 24 hours. Its maximum duration is the retention SCOM reports, or seven days when `window.retentionSource` is `assumed`.

The result summarizes stored samples, lists gaps and returns up to 200 time buckets. Choose `auto`, `5m`, `15m`, `1h` or `1d`. Check `data.bucket` for the size actually used. Empty buckets are omitted.

## Run it

1. Set `SCOM_SDK_PATH` to the SCOM SDK folder, then run `dotnet build -c Release`.
2. Register the server as in [001](001-scom-connection-test.md#run-it), call `scom_list_performance_counters` to find a series, then call `scom_get_performance_data` with its owner's `objectId` and its `seriesId`. `scom_get_help` with `{ "toolName": "scom_get_performance_data" }` gives its usage and an example.

To run the tests in PowerShell 7.5 or later, record both fixtures first, inside `tools/scom/Invoke-ScomPowerShell.ps1`: story 012's `Get-PerformanceCountersFixture.ps1`, then `specs/013-get-performance-data/tests/Get-PerformanceDataFixture.ps1`. Both only read SCOM. Run them again before each happy run, and not while story 006's windows hold SQL01 in maintenance. [Fixture criteria](../tests/fixtures/README.md#performance-data)

```powershell
pwsh specs/013-get-performance-data/tests/test-performance-data-wrong-owner.ps1 -Profile test-lab-mcp
pwsh specs/013-get-performance-data/tests/test-performance-data-happy.ps1 -Profile test-lab-mcp
```

## Caveats

- Optimized collection can skip samples while the value stays within tolerance. The rule records a sample when the maximum sample separation is reached, even if the value is unchanged. For example, with a 10% tolerance, a move from 100 to 105 can go unrecorded between stored samples.
- A null sample is a gap, not a zero. SCOM stores no units.
- Each call refreshes the SDK's process-wide settings cache to read the retention; it must become per management group when the server serves more than one.
- Sample times come back from SCOM without a zone and are read as UTC. A management server not at UTC+0, and clock skew between it and the MCP host, are unverified.
- When a 24-hour read chunk hits the 9,999-sample cap, `truncated` is true, the summary, points and gaps cover only the samples read, and gaps leave out that chunk's time (a gap running past its end is listed from that end).
- Restricted roles, instance-scoped overrides, 1-minute counters and the 9,999-sample chunk cap are unverified in the lab. The rollup's gap ranking, the 200-point cap and widening, only-null buckets and the capped-chunk gap rule were checked offline only ([proof](../specs/013-get-performance-data/proof.md)).

## Details

- [Rerun the checks](../specs/013-get-performance-data/proof.md)
- [Spec](../specs/013-get-performance-data/spec.md): the domain handoff and what's out of scope
- [Tool contract](../specs/013-get-performance-data/contracts/scom_get_performance_data.md)
- [Test-script contract](../specs/013-get-performance-data/contracts/test-scripts.md)
