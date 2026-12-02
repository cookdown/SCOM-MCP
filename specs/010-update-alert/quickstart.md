# Quickstart: the story 010 lab runs

**Reader**: whoever runs this story's proof, by hand or as the agent running the build. This is the run procedure only. Keep run results local. See [verification guidance](proof.md) for the retained checks.

## Before you start

- **The lab**: it has what [`tests/fixtures/lab/README.md`](../../tests/fixtures/lab/README.md) lists, including the `Cookdown.Lab.Fixtures` pack 1.0.1.0 and its fixture connector.
- **Where to run**: SCOM steps run from the repository root on the test machine, inside `tools/scom/Invoke-ScomPowerShell.ps1`, with account B's `SCOM_USERNAME` and `SCOM_PASSWORD` set.
- **The MCP profile**: `test-lab-mcp`.
- **No overlap**: while this story's fixture alerts are being raised, and during the development checks, no other story's scripts run.
- **Other stories' alerts**: never written to (spec, Fixture rules).

## Step 0: read-only lab checks (L2, L3)

- **L2, the catalogue**: list the codes and names.

  ```powershell
  .\tools\scom\Invoke-ScomSdkProbe.ps1 -ManagementServer <server> -Probe {
      param($group)
      $group.OperationalData.GetMonitoringAlertResolutionStates() |
          Sort-Object ResolutionState | Select-Object ResolutionState, Name, IsSystem
  }
  ```

  Note the name for 255, and the absent code the fixture will use: 37 if it is absent, otherwise the lowest absent code from 2 to 246.
- **L3, the reset-on-close setting**: read `AlertMonitorReset`, using the prototype's D07 read as the reference. Read it only, never set it. Expect `False`.

Record both outcomes in [research R14](research.md#r14-lab-check-outcomes).

## Step 1: the fixture object and a rule alert (lab writes, L4)

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\010-update-alert\tests\Set-UpdateAlertFixture.ps1 -ManagementServer <server> -Phase Object -AllowLabWrite }
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\010-update-alert\tests\Set-UpdateAlertFixture.ps1 -ManagementServer <server> -Phase RuleAlert -AllowLabWrite }
```

- **`-Phase Object`** inserts `Cookdown.Lab.010.UpdateAlert` once. Later runs find it and leave it alone. After a new insert, wait several minutes before `-Phase RuleAlert`: in L4, an event 11 seconds after the insert raised no alert, and one 16 minutes after it did.
- **`-Phase RuleAlert`** sends event 9001 with a message unique to the run and waits for the alert. It then writes `ruleAlertId`, `ruleAlertRaisedAt`, `unknownResolutionState` and `closedStateName` to `tests/fixtures/local/expected-update-alert.json`.
- **For L4**, note how long the alert took to appear after the event.
- **The lab guide**: add the story's object to `tests/fixtures/lab/README.md`.

## Step 2: the setter limits (L1, read-only)

1. Load the rule alert with `GetMonitoringAlerts` and its `Id` criteria.
2. On that local copy, set `Owner` to 256 characters, `TicketId` to 151 and `CustomField1` to 256, one at a time, each in its own `try`/`catch`. Note which throw.
3. Then set each to its limit (255, 150 and 255) and expect no exception.

Never call `Update`. Record the outcome in R14. If a limit differs, correct `AlertUpdateLimits` and the spec's FR-002.

## Step 3: build

1. Set `SCOM_SDK_PATH`, then run `dotnet build -c Release`. Expect 0 warnings.
2. Check that each number in the parameter descriptions equals its `AlertUpdateLimits` constant.

## Step 4: the two checks

```powershell
pwsh specs/010-update-alert/tests/test-update-alert-unknown-state.ps1 -Profile test-lab-mcp
pwsh specs/010-update-alert/tests/test-update-alert-happy.ps1 -Profile test-lab-mcp
```

Just before and just after the unknown-state run, read the rule alert's `LastModified`, `ResolutionState` and history row IDs with `Get-SCOMAlert` and `Get-SCOMAlertHistory`. All three must be unchanged; the proof records both reads as the evidence that nothing was written.

A happy run closes its rule alert. Before any further happy run, repeat step 1's `-Phase RuleAlert`.

## Step 5: development checks (lab write)

1. Read L3 again, and expect `False`.
2. Run `-Phase MonitorAlert`. Event 9101 makes the monitor Critical and raises its alert, and the script records `monitorAlertId`. This is the first monitor event, so record the monitor half of L4 here.
3. **Unconfirmed close**:

   ```powershell
   pwsh tests/Invoke-McpTest.ps1 -Profile test-lab-mcp -Tool scom_update_alert -Prompt "Call scom_update_alert once with alertId set to <monitorAlertId>, resolutionState 255 and comment 'Cookdown update-alert dev check <run id>', then report its result. The user has approved the comment text exactly as given."
   ```

   Expect `confirmationNeeded` with `monitorState` Critical. Then check with `Get-SCOMAlertHistory` that no history row was added.
4. **Confirmed close**: the same prompt with `confirmMonitorClose` set to true. Expect the error saying SCOM refused because the monitor is still unhealthy. SCOM adds its own history row.
5. Run `-Phase End`. Event 9100 makes the monitor Healthy, and the alert auto-resolves.

Record both outcomes in the proof (spec SC-003).

## Step 6: re-run every earlier story (SC-005)

Run in this order, so that no two lab writes overlap ([research R12](research.md#r12-re-running-earlier-stories-sc-005)). Run each script as its story's quickstart or `docs/` overview says.

| Order | Story | Before the run | Scripts |
|---|---|---|---|
| 1 | 001 | — | `test-connection-happy.ps1`, which records the effective identity; `test-connection-wrong-password.ps1` |
| 2 | 003 | The custom resolution state is in place ([Custom resolution state](../../tests/fixtures/README.md#custom-resolution-state)) | `test-resolution-states-happy.ps1`, `test-resolution-states-wrong-password.ps1` |
| 3 | 004 | The roles still qualify ([Recent alerts](../../tests/fixtures/README.md#recent-alerts)) | `test-recent-alerts-happy.ps1`, `test-recent-alerts-over-limit.ps1` |
| 4 | 005 | DC01's monitor alert is open ([Alert details](../../tests/fixtures/README.md#alert-details)) | `test-alert-details-happy.ps1`, `test-alert-details-not-found.ps1` |
| 5 | 007 | The newest state change is still retained ([Object details](../../tests/fixtures/README.md#object-details)) | `test-object-details-happy.ps1`, `test-object-details-not-found.ps1` |
| 6 | 008 | Both knowledge articles are present ([Workflow details](../../tests/fixtures/README.md#workflow-details)) | `test-workflow-details-happy.ps1`, `test-workflow-details-not-found.ps1` |
| 7 | the harness | — | `tests/Test-SaveMcpTestResult.ps1` |
| 8 | 006 | `Set-MaintenanceFixture.ps1` opens the windows. End them after the runs ([Maintenance overview](../../tests/fixtures/README.md#maintenance-overview)) | `test-maintenance-happy.ps1`, `test-maintenance-over-limit.ps1` |
| 9 | 009 | `Set-TimelineFixture.ps1` Start, then Finish once its window ends ([Object timeline](../../tests/fixtures/README.md#object-timeline)) | `test-object-timeline-happy.ps1`, `test-object-timeline-not-found.ps1` |

- Each passing re-run overwrites its story's local result.
- A failing re-run, or a fixture that can't be brought up, is a blocking condition. Stop and ask for a scope decision.

## Record

`proof.md` records:
- the verdict from each script;
- the two development-check outcomes;
- the lab check outcomes, in research R14;
- each re-run's outcome;
- the model and the Claude Code version;
- the effective identity, from story 001's re-run;
- the SDK calls chosen, and how long each call took;
- what is unverified (spec SC-004);
- the secret search and the time record.

Then write `docs/010-update-alert.md`.
