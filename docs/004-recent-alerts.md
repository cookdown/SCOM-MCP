# 004 · Recent alerts

`scom_list_recent_alerts` returns visible alerts raised at or after `since`, newest first, including Closed alerts. Each row gives the resolution state code and its name when known. `truncated` means more alerts qualified than fit the limit.

The checks do not independently confirm that the excluded alert existed or that truncation always selected the newest two rows.

## Run it

1. Set `SCOM_SDK_PATH` to the SCOM SDK folder, then run `dotnet build -c Release`.
2. Register the server as in [001](001-scom-connection-test.md#run-it), then call `scom_list_recent_alerts`. Both arguments are optional:
   - `since` accepts an ISO 8601 timestamp ending in `Z` or an explicit offset. It defaults to 24 hours ago.
   - `limit` accepts 1 to 200 rows and defaults to 25.

To run the tests in PowerShell 7.5 or later, record the recent-alert and custom-state fixtures in `tests/fixtures/local/`. [Fixture setup and migration](../tests/fixtures/README.md)

```powershell
pwsh specs/004-recent-alerts/tests/test-recent-alerts-happy.ps1 -Profile test-lab-mcp
pwsh specs/004-recent-alerts/tests/test-recent-alerts-over-limit.ps1 -Profile test-lab-mcp
```

## Details

- [Rerun the checks](../specs/004-recent-alerts/proof.md)
- [Spec](../specs/004-recent-alerts/spec.md): the domain handoff and what's out of scope
- [Tool contract](../specs/004-recent-alerts/contracts/scom_list_recent_alerts.md)
- [Test-script contract](../specs/004-recent-alerts/contracts/test-scripts.md)
