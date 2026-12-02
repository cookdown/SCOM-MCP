# Proof: update one alert (story 010)

**Reader**: the developer, or the agent running the build, who needs to use `scom_update_alert` or re-run its tests. The [spec](spec.md) holds the domain handoff and the out-of-scope list.

## What you can now do

From an MCP client, call `scom_update_alert` with one alert's GUID (`alertId`) and any of:

- a `comment`, added to the alert's history;
- a `resolutionState` code from `scom_list_resolution_states` (255 closes, 0 reopens);
- an `owner`, a `ticketId`, and `customField1` to `customField10`;
- `clear`, a list of fields to empty.

The result is the alert as SCOM now holds it, read back after the write, the fields this call `changed`, and the `historyEntry` it wrote. Closing an alert raised by a monitor first returns `confirmationNeeded` with the monitor's current health. Call again with `confirmMonitorClose: true` to send the close, and SCOM then decides. A resolution state code that isn't in the catalogue returns an `error` naming it, and nothing is written. See [the tool contract](contracts/scom_update_alert.md).

## Setup

1. Make the fixture, a lab write ([quickstart steps 1 and 5](quickstart.md)), with `Set-UpdateAlertFixture.ps1`:
   - `-Phase Object` inserts the kept object `Cookdown.Lab.010.UpdateAlert` once. After a new insert, wait several minutes before the first event (L4).
   - `-Phase RuleAlert` raises a fresh rule alert before each happy run, because a happy run closes it.
   - `-Phase MonitorAlert` and `-Phase End` bracket the development checks.

   It writes `tests/fixtures/local/expected-update-alert.json` ([criteria and format](../../tests/fixtures/README.md#alert-update)).
2. Use the MCP test profile `test-lab-mcp` from story 002.

## Run it

```powershell
dotnet build -c Release
pwsh specs/010-update-alert/tests/test-update-alert-unknown-state.ps1 -Profile test-lab-mcp
pwsh specs/010-update-alert/tests/test-update-alert-happy.ps1 -Profile test-lab-mcp
```

The scripts need PowerShell 7.5 or later.

## Coverage limits

These were not exercised by the checks:

- custom fields 2 to 10, and the limits, clearing and Unicode of the ticket and custom fields;
- `clear`;
- reopening, and any state other than 0 and 255;
- a comment-only call, and the all-match `changed: []` path;
- closing a monitor's alert after the monitor recovers, with the reset-on-close setting on, or together with other changes;
- a concurrent change, and the one retry after it;
- restricted roles, and an alert a connector owns;
- a management server not at UTC+0, the SDK cache switched on, and histories over 1,000 rows;
- a resolution state added after the first catalogue read, which the second read should accept, marking the alerts area's cache dirty, and the same flag set by stories 004, 005 and 009's lookups when they meet such a state. The re-runs show those stories' results are unchanged, not that the flag is set;
- malformed and over-limit inputs;
- the missing-SDK failure, which story 003's proof also marks unverified.

## Verification

- [test-update-alert-happy.ps1](tests/test-update-alert-happy.ps1)
- [test-update-alert-unknown-state.ps1](tests/test-update-alert-unknown-state.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.
