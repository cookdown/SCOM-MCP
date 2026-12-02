# 011 · List the actions for an alert

`scom_get_alert_actions` lists the fields you can update on an alert and the agent tasks for its source object. For monitor alerts it also reports reset and recalculation availability, the monitor's current state, diagnostics and recoveries. Each list defaults to 50 rows (maximum 200) and flags truncation.

Check `consoleHint` when `runWith` is `console`. For an eligible task, diagnostic or recovery, the hint also points to `scom_execute_action` for a preview. [Preview and execute an action](022-execute-scom-action.md)

## Run it

1. Set `SCOM_SDK_PATH` to the SCOM SDK folder, then run `dotnet build -c Release`.
2. Register the server as in [001](001-scom-connection-test.md#run-it), then call `scom_get_alert_actions` with `alertId`.

To run the tests in PowerShell 7.5 or later, import the pack with lab setup's `Install-LabFixturePacks.ps1`, then make the fixture with `specs/011-alert-actions/tests/Set-AlertActionsFixture.ps1`. Both are lab writes: run `-Phase Object` once, then `-Phase Alert` once the object is 15 minutes old, and again before each happy run. [Fixture criteria](../tests/fixtures/README.md#alert-actions)

```powershell
pwsh specs/011-alert-actions/tests/test-alert-actions-not-found.ps1 -Profile test-lab-mcp
pwsh specs/011-alert-actions/tests/test-alert-actions-happy.ps1 -Profile test-lab-mcp
```

## Caveats

- Listed is not permitted: SCOM's role decides at run time whether an action may run.
- `enabled` and `autoResolve` are the management pack's own settings. Overrides are not applied.
- Tasks are the alert's own object's only, not its host computer's. Console tasks are not listed.
- The alert's monitor and its type are cached for up to 30 minutes, so after a pack import this tool, `scom_get_alert` and `scom_update_alert` can show a monitor's old names or settings until the entry expires.
- Descriptions are cut at 1,000 characters, with `descriptionCut: true`.

## Details

- [Rerun the checks](../specs/011-alert-actions/proof.md)
- [Spec](../specs/011-alert-actions/spec.md): the domain handoff and what's out of scope
- [Tool contract](../specs/011-alert-actions/contracts/scom_get_alert_actions.md)
- [Test-script contract](../specs/011-alert-actions/contracts/test-scripts.md)
