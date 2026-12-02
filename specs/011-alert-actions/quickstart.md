# Quickstart: the story 011 lab runs

**Reader**: whoever runs this story's proof, by hand or as the agent running the build. This is the run procedure only. Keep run results local. See [verification guidance](proof.md) for the retained checks.

## Before you start

- **The lab**: it has what [`tests/fixtures/lab/README.md`](../../tests/fixtures/lab/README.md) lists, including the `Cookdown.Lab.Fixtures` pack and its fixture connector.
- **Where to run**: SCOM steps run from the repository root on the test machine, inside `tools/scom/Invoke-ScomPowerShell.ps1`, with account B's `SCOM_USERNAME` and `SCOM_PASSWORD` set.
- **The MCP profile**: `test-lab-mcp`.
- **The local files**: `tests/fixtures/local/` is git-ignored, and a fresh checkout has none of it. Before step 3, make story 007's `expected-object-details.json`. Before step 4, make story 005's `expected-alert-details.json`, from DC01's open DNS monitor alert and the Party Checkout rule alert ([Alert details](../../tests/fixtures/README.md#alert-details)). Before step 5, make every earlier story's file, as the lab README's table says ([research R11](research.md#r11-re-running-earlier-stories-sc-005)).
- **No overlap**: while this story's fixture is being made, no other story's scripts run.
- **Other stories' alerts**: never written to. The fixture alert is on this story's own object.

## Step 0: the fixture pack (lab write, L1)

Write `tests/fixtures/lab/management-packs/Cookdown.Lab.AlertActions.xml` as [research R10](research.md#r10-fixture) describes. Then import it:

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\tests\fixtures\lab\scripts\Install-LabFixturePacks.ps1 -ManagementServer <server> }
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\tests\fixtures\lab\scripts\Install-LabFixturePacks.ps1 -ManagementServer <server> -AllowLabWrite }
```

- **The plan run** must list `Cookdown.Lab.AlertActions` as the only import. If it lists any other pack, stop: importing over an older pack removes what was added to it in the lab, such as story 008's article.
- **L1**: after the import, read the fixture monitor's type and check that it has one on-demand detection:

  ```powershell
  .\tools\scom\Invoke-ScomSdkProbe.ps1 -ManagementServer <server> -Probe {
      param($group)
      # ManagementGroup.Monitoring hides a base-class property of the same name, so take the declared one.
      $monitoring = [Microsoft.EnterpriseManagement.ManagementGroup].GetProperty('Monitoring', [Reflection.BindingFlags]'Public, Instance, DeclaredOnly').GetValue($group)
      $m = $monitoring.GetMonitors([Microsoft.EnterpriseManagement.Configuration.ManagementPackMonitorCriteria]::new("Name = 'Cookdown.Lab.AlertActions.Monitor.SdkEventHealth'"))[0]
      @($monitoring.GetUnitMonitorType($m.TypeID.Id).OnDemandDetectionCollection).Count
  }
  ```

  Expect 1. If SCOM refuses the pack, stop and record `blocked` (spec stop condition).
- **The lab guide**: add the pack's row to `tests/fixtures/lab/README.md`.

Record L1 in [research R13](research.md#r13-lab-check-outcomes).

## Step 1: the object and the alert (lab writes, L2 to L5)

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\011-alert-actions\tests\Set-AlertActionsFixture.ps1 -ManagementServer <server> -Phase Object -AllowLabWrite }
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\011-alert-actions\tests\Set-AlertActionsFixture.ps1 -ManagementServer <server> -Phase Alert -AllowLabWrite }
```

- **`-Phase Object`** inserts `Cookdown.Lab.011.AlertActions` once, and later runs find it. That is **L2**.
- **`-Phase Alert`**:
  - **The object is too new**: under 15 minutes old, the script stops and says at what time to come back. Write the code in the meantime (step 2).
  - **The first alert**: once the object is old enough, the script sends event 9601 and waits for the alert, with the monitor Critical. That is **L3**: note how long the alert took after its event.
  - **No alert within 15 minutes** of that event is a blocking condition. Stop and record `blocked`.
- **L4**: run `-Phase Alert` again. It must find the open alert, print that it made no lab write, and record the same values.
- **L5** (lab write): in the Operations console, open Health Explorer on `Cookdown.Lab.011.AlertActions`, select `Cookdown.Lab.AlertActions.Monitor.SdkEventHealth` and choose Recalculate Health, once. Wait 3 minutes, then run `-Phase Alert` again. It must find the same open alert with the monitor still Critical, and make no lab write. If the state changed or the alert closed, the on-demand detection doesn't leave the alert in place: stop and record `blocked` (spec stop condition).
- **The record**: the script writes `tests/fixtures/local/expected-alert-actions.json` ([format](../../tests/fixtures/README.md#alert-actions)).
- **The lab guide**: add the story's object to `tests/fixtures/lab/README.md`.

Record L2 to L5 in R13.

## Step 2: build

1. Set `SCOM_SDK_PATH`, then run `dotnet build -c Release`. Expect 0 warnings.
2. Check that the numbers in `scom_get_alert_actions`'s description and its `limit` parameter description (50 and 200) equal `AlertActionLimits.DefaultLimit` and `MaximumLimit`.
3. Check that `AlertUpdateRequest.ChangeInputs` names `scom_update_alert`'s parameters in order, except `alertId` and `confirmMonitorClose`.
4. Search the solution for `GetMonitoringStates(`. It must appear only in `MonitorStateRead` and in story 009's `TimelineStateChanges`.

## Step 3: the two checks

```powershell
pwsh specs/011-alert-actions/tests/test-alert-actions-not-found.ps1 -Profile test-lab-mcp
pwsh specs/011-alert-actions/tests/test-alert-actions-happy.ps1 -Profile test-lab-mcp
```

Run step 1's `-Phase Alert` just before the happy run. It changes nothing while the alert is open.

## Step 4: development checks (read-only)

Take story 005's two alert IDs from `tests/fixtures/local/expected-alert-details.json`. For each alert, use the same SCOM identity to load its source object independently through the SDK. Enumerate `TaskConfiguration.GetTasks(object, ManagementPackTaskCriteria.Empty)` and exclude each task with a `System.Library.HiddenElement` category. Count the remaining SDK rows before applying the limit, including inherited, disabled and uncategorized tasks. Apply no additional deduplication. The monitor fixture needs more than one visible task to exercise truncation. If it does not qualify, record the cap check as unverified until a qualifying fixture is available. [Task selection](research.md#r3-the-object-and-its-tasks)

```powershell
pwsh tests/Invoke-McpTest.ps1 -Profile test-lab-mcp -Tool scom_get_alert_actions -Prompt "Call scom_get_alert_actions once with alertId set to <monitorAlert.id>, then report its result."
pwsh tests/Invoke-McpTest.ps1 -Profile test-lab-mcp -Tool scom_get_alert_actions -Prompt "Call scom_get_alert_actions once with alertId set to <monitorAlert.id> and limit 1, then report its result."
pwsh tests/Invoke-McpTest.ps1 -Profile test-lab-mcp -Tool scom_get_alert_actions -Prompt "Call scom_get_alert_actions once with alertId set to <ruleAlert.id>, then report its result."
```

| Check | Expect (spec SC-003) |
|---|---|
| Real content | `tasks.total` equals the independent monitor-object count, with hidden tasks excluded; `diagnostics.items` and `recoveries.items` empty, with no `unavailable`; `reset.available` true at Warning; `recalculate.available` false |
| The cap | `tasks.items` holds 1 row, `tasks.truncated` is true, and `tasks.total` still equals the full monitor-object count |
| A rule alert | `update` and `tasks` only. `tasks.total` equals the independent rule-object count, including zero when no visible task qualifies |

Keep these counts and outcomes in ignored local run output.

## Step 5: re-run every earlier story (SC-005)

Run in this order, so that no two lab writes overlap ([research R11](research.md#r11-re-running-earlier-stories-sc-005)). Run each script as its story's quickstart or `docs/` overview says.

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
| 9 | 010 | `-Phase MonitorAlert`. Then run [story 010's unconfirmed-close check](../010-update-alert/quickstart.md#step-5-development-checks-lab-write), item 3 only, and expect `confirmationNeeded` with `monitorState` Critical. Then `-Phase End` | the development check |
| 10 | 006 | `Set-MaintenanceFixture.ps1` opens the windows. End them after the runs ([Maintenance overview](../../tests/fixtures/README.md#maintenance-overview)) | `test-maintenance-happy.ps1`, `test-maintenance-over-limit.ps1` |
| 11 | 009 | `Set-TimelineFixture.ps1` Start, then Finish once its window ends ([Object timeline](../../tests/fixtures/README.md#object-timeline)) | `test-object-timeline-happy.ps1`, `test-object-timeline-not-found.ps1` |

- Each passing re-run overwrites its story's local result.
- A failing re-run, or a fixture that can't be brought up, is a blocking condition. Stop and ask for a scope decision.

## Record

Keep the run verdicts, independently counted tasks, SDK observations, effective identity, timings and client version in ignored local output. The [verification guide](proof.md) records the prerequisites, checks and coverage limits.
