# 010 · Update one alert

**What it does**: `scom_update_alert` changes one alert, given its GUID (`alertId`). It can add a `comment` to the alert's history and set its `resolutionState` (255 closes, 0 reopens), `owner`, `ticketId` and `customField1` to `customField10`. `clear` empties fields. It returns the alert as SCOM now holds it, the fields it `changed`, and the history row it wrote. Closing an alert raised by a monitor first returns `confirmationNeeded` with the monitor's health. Call again with `confirmMonitorClose: true` to send the close, and SCOM then decides. A resolution state code that isn't in the catalogue returns an `error`, with nothing written. It is the server's first tool that changes SCOM.

## Run it

1. Set `SCOM_SDK_PATH` to the SCOM SDK folder, then run `dotnet build -c Release`.
2. Register the server as in [001](001-scom-connection-test.md#run-it), then call `scom_update_alert` with `alertId` and the changes.

To run the tests in PowerShell 7.5 or later, make the fixture with `specs/010-update-alert/tests/Set-UpdateAlertFixture.ps1`. This is a lab write: run `-Phase Object` once, wait several minutes after a new insert, then run `-Phase RuleAlert` before each happy run. [Fixture criteria](../tests/fixtures/README.md#alert-update)

```powershell
pwsh specs/010-update-alert/tests/test-update-alert-unknown-state.ps1 -Profile test-lab-mcp
pwsh specs/010-update-alert/tests/test-update-alert-happy.ps1 -Profile test-lab-mcp
```

## Caveats

- A comment is permanent once stored. The description asks the client to show the user the exact text first.
- Before confirming a monitor-generated alert closure, check **Administration → Settings**. SCOM can refuse closure while the monitor is unhealthy, or reset its health when the alert closes. The setting also applies to programmatic closes. [Microsoft’s alert closure settings](https://learn.microsoft.com/en-us/system-center/scom/manage-alert-created-by-monitor?view=sc-om-2025#changes-in-alert-closure-experience)
- `owner` is free text that SCOM doesn't check, so "assign it to me" needs the user's name.
- Limits: comment 2,000 characters, owner 255, ticket ID 150, custom fields 255. Text over a limit is refused, never truncated.
- Every write moves the alert's last-modified time.

## Details

- [Rerun the checks](../specs/010-update-alert/proof.md)
- [Spec](../specs/010-update-alert/spec.md): the domain handoff and what's out of scope
- [Tool contract](../specs/010-update-alert/contracts/scom_update_alert.md)
- [Test-script contract](../specs/010-update-alert/contracts/test-scripts.md)
