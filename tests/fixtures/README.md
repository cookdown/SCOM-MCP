# SCOM test fixtures

This guide is for the developer preparing a lab or rerunning a story's proof. Keep fixture definitions here and checkout-specific values in the git-ignored `tests/fixtures/local/` directory. The MCP client reads connection settings from its own profile.

To build a new lab, or rebuild part of this one, start with [the lab guide](lab/README.md): the machines, accounts and management packs the stories need, the exported fixture packs, and the setup scripts.

For a new proof, describe the **object**, the **criterion** that selects it, the **operator's request**, and the **result** that shows the request worked. Use an existing lab object when it meets the criterion. For example, select an alert raised on or after a known UTC time, ask for alerts raised since that time, and look for its ID in the structured result. Document likely mistakes in the spec for the later tuning pass.

## Local setup

Run this from the repository root to create the fixture directory.

```powershell
New-Item -ItemType Directory -Force -Path tests/fixtures/local | Out-Null
```

For a fresh lab, populate the file or files described below. For a checkout with older fixture files under `.claude/`, run the following once from the root after creating the directory. It copies only missing fixture files and preserves existing values at either location.

```powershell
foreach ($name in 'expected-resolution-state.json', 'expected-recent-alerts.json') {
    $old = Join-Path '.claude' $name
    $new = Join-Path 'tests/fixtures/local' $name
    if ((Test-Path -LiteralPath $old -PathType Leaf) -and !(Test-Path -LiteralPath $new)) {
        Copy-Item -LiteralPath $old -Destination $new
    }
}
```

Each checkout reads its own local values. For a second worktree using the same lab, copy the fixture JSON to the same relative path. Tools that honor `.worktreeinclude` can copy these inputs when creating a worktree. Story scripts live under `specs/<story>/tests/`. A passing run writes its summary to the ignored results directory.

## Run against the signed ZIP candidate

Verify the archive checksum and publisher, then extract the ZIP to a permanent lab directory.
Use the executable SHA-256 recorded when the signed release workflow verified both archives.
Use a local profile for the intended lab account and group. Keep the profile and logs out of
source control.

```powershell
$candidate = @{
    Profile = 'lab'
    HostExecutable = 'C:\ScomLab\candidate\cookdown-scom-mcp.exe'
    ExpectedSha256 = '<verified executable SHA-256>'
}
./tests/Invoke-McpStdio.ps1 @candidate -ListTools -DisableDataWarehouse
./tests/Invoke-McpStdio.ps1 @candidate -ExpectedManagementGroup '<expected group>' -DisableDataWarehouse
./specs/011-alert-actions/tests/test-alert-actions-happy.ps1 @candidate -DisableDataWarehouse
```

The local launcher checks the executable hash before starting it. Add `-EnableWrites` explicitly
for the alert update and action execution stories. The enabled discovery test checks the write
route and the default discovery test checks the console route. The production permissions of the
profile's SCOM account still apply.

```powershell
./specs/011-alert-actions/tests/test-alert-actions-happy.ps1 @candidate -EnableWrites -DisableDataWarehouse
./specs/010-update-alert/tests/test-update-alert-unknown-state.ps1 @candidate -EnableWrites -DisableDataWarehouse
./specs/010-update-alert/tests/test-update-alert-happy.ps1 @candidate -EnableWrites -DisableDataWarehouse
```

The happy update closes the disposable fixture alert. Run the action execution story only with
the documented fixture and the existing approval switch for the exact marker actions. Create its
frozen inventory from the verified extraction before the first run.

```powershell
$runtime = Split-Path -Parent $candidate.HostExecutable
$frozenManifest = 'C:\ScomLab\candidate.manifest.json'
$inventory = @(Get-ChildItem -LiteralPath $runtime -File -Recurse | ForEach-Object {
    @{ path = [IO.Path]::GetRelativePath($runtime, $_.FullName).Replace('\', '/'); sha256 = (Get-FileHash -LiteralPath $_.FullName).Hash }
})
ConvertTo-Json -InputObject $inventory | Set-Content -LiteralPath $frozenManifest -Encoding utf8
./specs/022-execute-scom-action/tests/test-execute-action-run.ps1 @candidate -FrozenManifest $frozenManifest `
    -EnableWrites -DisableDataWarehouse -ApproveExactFixtureActions
```

For remote stdio, stage the ZIP on the named lab server. Put `WinRmComputerName`, `Executable`,
`Sha256` and optional `SdkPath` in an ignored deployment JSON file. Pass that file with
`-WinRmDeployment` in place of the local executable and hash parameters. The WinRM relay verifies
the host and executable hash remotely. It applies the requested capability flags and keeps the
deployment's management server authoritative.

```powershell
./tests/Invoke-McpStdio.ps1 -Profile lab -WinRmDeployment 'tests/.out/candidate-deployment.json' `
    -ListTools -EnableWrites -DisableDataWarehouse
```

The two story 014 offline-help checks take `-Deployment $runtime -ExpectedSha256 $candidate.ExpectedSha256`.
The story 028 service-stop and service-restart checks accept the same local candidate parameters as
the examples above. Use the designated lab window. Debugger-injected disposal checks need the
matching `CookdownCommunity.Scom.Mcp.Adapter.pdb` and debugger setup. The distribution ZIP omits
debug symbols. For the pre-rename candidate 2, use its matching scripts and symbols.
[SCOMLab acceptance matrix](../../docs/migration-plan.md#scomlab-acceptance-matrix)

## Custom resolution state

Stories 003 and 004 use `tests/fixtures/local/expected-resolution-state.json`. Select a custom state from the lab catalogue and record its integer code and exact display name. The code is between 1 and 254 and must be available for custom use. When asked to list resolution states, the tool should return this entry with `isSystem: false`.

```json
{ "code": 160, "name": "Example custom state" }
```

## Recent alerts

The existing story 004 scripts take `since` and four alert roles from `tests/fixtures/local/expected-recent-alerts.json`. Use the actual alert GUIDs and a UTC time ending in `Z`. For the original proof, choose a window containing at least three and fewer than 200 alerts.

```json
{
  "since": "2026-11-18T09:00:00Z",
  "alerts": {
    "customState": "<alert GUID>",
    "trapOlder": "<alert GUID>",
    "trapNewer": "<alert GUID>",
    "beforeWindow": "<alert GUID>"
  }
}
```

| Existing input key | Selection criterion |
|---|---|
| `customState` | Raised in the window and in the configured custom resolution state. It may share an ID with either alert in the ordering pair. |
| `trapOlder` | Raised in the window before `trapNewer`, modified after `trapNewer` was modified. |
| `trapNewer` | Raised after `trapOlder`, modified before `trapOlder` was modified. |
| `beforeWindow` | A distinct alert raised before `since` and modified after it. An open alert avoids the lab's grooming of closed alerts. |

The full-window request expects the qualifying roles in raised-time order. The request with `limit: 2` expects two ordered rows and `truncated: true`. A passing run alone cannot establish that the excluded alert still exists or that the truncated rows are the newest two in the entire window. The original scripts retain their input keys so existing fixture files work after copying. [Story 004 proof](../../specs/004-recent-alerts/proof.md)

## Alert details

Story 005 reads two alerts by ID from `tests/fixtures/local/expected-alert-details.json`. Record each value from SCOM itself, not from the tool under test: for example, run `.\tools\scom\Invoke-ScomPowerShell.ps1` and use `Get-SCOMAlert -Id` (for `PrincipalName` and `MonitoringClassId`), then `Get-SCOMMonitor -Id` or `Get-SCOMRule -Id` on the alert's workflow ID, `Get-SCOMClass -Id` on its class ID, and the workflow's `GetManagementPack()` for the pack name and `Sealed`. Use existing open alerts when they meet the criteria. Open alerts are not groomed.

```json
{
  "monitorAlert": {
    "id": "<alert GUID>",
    "workflowName": "<monitor Name>",
    "workflowDisplayName": "<monitor DisplayName>",
    "managementPackName": "<pack Name>",
    "managementPackSealed": true,
    "computer": "<alert PrincipalName>",
    "classDisplayName": "<class DisplayName>"
  },
  "ruleAlert": {
    "id": "<alert GUID>",
    "workflowName": "<rule Name>",
    "workflowDisplayName": "<rule DisplayName>",
    "managementPackName": "<pack Name>",
    "managementPackSealed": false,
    "computer": "<alert PrincipalName>",
    "classDisplayName": "<class DisplayName>",
    "description": "<the alert's Description, parameters filled in>"
  }
}
```

| Key | Selection criterion |
|---|---|
| `monitorAlert` | Open, raised by a monitor (`IsMonitorAlert` true), with non-empty context and a non-empty `PrincipalName`. Its monitor stays unhealthy, so the alert does not close before the run. |
| `ruleAlert` | Open, raised by a rule (`IsMonitorAlert` false), with non-empty context and a non-empty `PrincipalName`. Its raw description (`UnformattedDescription`) holds at least one `{n}` placeholder that its parameters fill. |

The sealed values in the example are illustrative: record what each pack actually is.

Asked for each ID, the tool should return `raisedBy` with the recorded kind, name and display name, `raisedBy.managementPack` with the recorded name and sealed flag, `source.computer` and `source.class.displayName` as recorded, non-empty `context.data`, and, for the rule alert, `description` equal to the recorded value with no `{n}` placeholder. Asked for a GUID that is no alert, it should return an `error` naming that GUID. [Story 005 spec](../../specs/005-alert-details/spec.md)

## Maintenance overview

Story 006 needs objects in maintenance, so its fixture is a **lab write**. The committed script [`Set-MaintenanceFixture.ps1`](../../specs/006-maintenance-overview/tests/Set-MaintenanceFixture.ps1) sets it up on demand. A build or test script never runs it.

**Sequencing**: the windows are open only while story 006 itself is being built or updated, and are ended before that work finishes. No other story's scripts run while they are open. Story 006's scripts are not part of other stories' re-runs, except when a later story changes the maintenance area: that story then sets up the fixture, runs story 006's scripts after its own, and ends the fixture within the same story (story 006 spec, FR-011). Other stories' fixture alerts are raised on these computers (story 004's on SQL01 and AGENT02), which is why this rule exists.

| Object | Selection criterion |
|---|---|
| Computer A (`recursiveComputer`, SQL01 in this lab) | A lab agent computer, not a management server or gateway, put into **Recursive** maintenance. Its hosted Windows operating system is recorded and must be flagged. |
| Computer B (`oneLevelComputer`, AGENT02 in this lab) | A second lab agent computer put into **OneLevel** maintenance with the comment `Cookdown story 006 fixture`. Its hosted Windows operating system is recorded and must stay **clear**. |

Name the two computers once, by hand, in `tests/fixtures/local/maintenance-fixture-targets.json`:

```json
{ "recursiveComputer": "SQL01.scomlab.test", "oneLevelComputer": "AGENT02.scomlab.test" }
```

Then run the script from the repository root inside the SCOM PowerShell launcher. It starts two-hour windows, or reuses this fixture's windows when they have at least 60 minutes left. It reads SCOM back, and only when every check holds does it write `tests/fixtures/local/expected-maintenance.json`, in the [contract's shape](../../specs/006-maintenance-overview/contracts/test-scripts.md#local-files-git-ignored-under-testsfixtureslocal). Credentials come from `SCOM_USERNAME` and `SCOM_PASSWORD` when both are set, otherwise from the Windows user. The script writes the file in this shape, with values read back from SCOM:

```json
{
  "comment": "Cookdown story 006 fixture",
  "windowsEndUtc": "<earlier scheduled end, UTC>",
  "recursive": { "computer": "SQL01.scomlab.test", "id": "<computer GUID>", "hostedObjectId": "<its operating system GUID>" },
  "oneLevel": {
    "computer": "AGENT02.scomlab.test", "id": "<computer GUID>", "clearObjectId": "<its operating system GUID>",
    "comments": "Cookdown story 006 fixture", "scheduledEndTime": "<scheduled end, UTC>"
  },
  "flaggedTotal": 34
}
```

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\006-maintenance-overview\tests\Set-MaintenanceFixture.ps1 -ManagementServer <management server> -AllowLabWrite }
```

End the windows when the story's runs are done. Only windows carrying the fixture comment are ended.

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\006-maintenance-overview\tests\Set-MaintenanceFixture.ps1 -ManagementServer <management server> -AllowLabWrite -End }
```

Asked to list what is in maintenance with `limit` 200, the tool should return:
- computer B with its recorded comment and scheduled end;
- computer A, and its hosted operating system as a separate row;
- no row for computer B's operating system;
- `truncated: false`, with `total` equal to the row count.

With `limit` 2 it should return 2 rows, `truncated: true` and the full `total`. [Story 006 spec](../../specs/006-maintenance-overview/spec.md)

## Object details

Story 007 reads one object by ID from `tests/fixtures/local/expected-object-details.json`. Record each value from SCOM itself, not from the tool under test: use the probe in [story 007's quickstart](../../specs/007-object-details/quickstart.md#step-0-record-the-fixture-and-run-the-lab-checks-before-any-code). Health states are recorded in the console's words: `Healthy`, `Warning`, `Critical` or `Not monitored`.

```json
{
  "objectId": "<object GUID>",
  "displayName": "<object DisplayName>",
  "path": "<object Path>",
  "className": "<a most-derived class Name>",
  "hostDisplayName": "<hosting object's DisplayName>",
  "healthState": "Warning",
  "aggregates": [
    { "name": "System.Health.AvailabilityState", "state": "Healthy" },
    { "name": "System.Health.ConfigurationState", "state": "Warning" },
    { "name": "System.Health.PerformanceState", "state": "Healthy" },
    { "name": "System.Health.SecurityState", "state": "Healthy" }
  ],
  "newestChange": { "timeGenerated": "2026-11-14T18:04:41Z", "newState": "Warning" },
  "alertId": "<story 005 monitor alert GUID>"
}
```

| Key | Selection criterion |
|---|---|
| `objectId` | The object story 005's `monitorAlert` was raised on (its `source.id`). It is unhealthy, not in maintenance, hosted by another object, and its top monitor has at least one retained state change. Its unhealthy monitor stays unhealthy, so its state does not change before the run. |
| `newestChange` | The newest retained state change of the object's top monitor (`System.Health.EntityState`), with its time generated as UTC ending in `Z`. State changes are groomed from the operational database (7 days by default), so check it is still retained just before the run. |
| `alertId` | Story 005's `monitorAlert` ID. It is an alert, not an object, so the tool must return an error naming it. |

The aggregate states in the example are illustrative: record what SCOM holds.

Asked for `objectId`, the tool should return the recorded display name, path, class, host, health and aggregate states, `inMaintenance` false, and a non-empty history whose newest entry matches `newestChange`, with no `unavailable` parts. Asked for `alertId`, it should return an `error` naming that GUID. [Story 007 spec](../../specs/007-object-details/spec.md)

## Workflow details

Story 008 reads two workflows by ID from `tests/fixtures/local/expected-workflow-details.json`. Do not fill it in by hand or from the tool under test. The fixture script `specs/008-workflow-details/tests/Set-KnowledgeFixture.ps1` writes it from SCOM after adding the fixture's knowledge articles ([story 008 quickstart, step 1](../../specs/008-workflow-details/quickstart.md#step-1-the-knowledge-fixture-lab-write-l3)). The script is a lab write, run on demand only, and it reads story 005's `expected-alert-details.json` to find the two workflows.

```json
{
  "monitor": {
    "id": "<monitor GUID>",
    "name": "<monitor Name>",
    "displayName": "<monitor DisplayName>",
    "monitorType": "unit",
    "category": "<Category>",
    "managementPackName": "<pack Name>",
    "managementPackVersion": "<pack Version>",
    "managementPackSealed": true,
    "targetName": "<target class Name>",
    "parentName": "<parent monitor Name>",
    "productPhrase": "<up to 60 characters from the product article>",
    "companyPhrase": "<the script's fixed company phrase>"
  },
  "rule": {
    "id": "<rule GUID>",
    "name": "<rule Name>",
    "displayName": "<rule DisplayName>",
    "category": "<Category>",
    "managementPackName": "<pack Name>",
    "managementPackVersion": "<pack Version>",
    "managementPackSealed": false,
    "targetName": "<target class Name>",
    "rulePhrase": "<the script's fixed rule phrase>"
  },
  "alertId": "<story 005 monitor alert GUID>"
}
```

| Key | Selection criterion |
|---|---|
| `monitor` | The monitor that raised story 005's `monitorAlert`. It is in a sealed pack, holds a visible `ENU` MAML product article stored in that pack, and gets the company article the script adds to the unsealed `Cookdown.Lab.Knowledge`. |
| `rule` | The rule that raised story 005's `ruleAlert`. It is in its unsealed lab pack, holds the one `ENU` article the script adds to that same pack, and has no other visible English article. |
| `productPhrase` | Up to 60 characters, ending at a word boundary, from the first paragraph without a link in the monitor's product article, with whitespace collapsed. |
| `alertId` | Story 005's `monitorAlert` ID. It is an alert, not a workflow, so the tool must return an error naming it. |

The values in the example are illustrative: the script records what SCOM holds. `Cookdown.Lab.Knowledge` and the rule's article stay in the lab. Deleting the pack removes the company article. Rebuilding `Cookdown.Lab.Party.Checkout` from its source removes the rule's article, and the script must then be run again.

Asked for each workflow ID, the tool should return the recorded kind, names, category, pack and target, and for the monitor its monitor type and parent. The monitor's knowledge should hold the product article and the company article, and the rule's knowledge only the rule's company article, with no `unavailable` parts. Asked for `alertId`, it should return an `error` naming that GUID. [Story 008 spec](../../specs/008-workflow-details/spec.md)

## Object timeline

Story 009 reads one alert's timeline from `tests/fixtures/local/expected-object-timeline.json`. Do not fill it in by hand or from the tool under test. The owner makes the five fixture entries in the lab, then the read-only script `specs/009-object-timeline/tests/Get-TimelineFixture.ps1` reads them back from SCOM and writes the file ([story 009 quickstart, step 1](../../specs/009-object-timeline/quickstart.md#step-1-make-and-record-the-fixture-lab-writes-l1-l4-l5)). SCOM grooms these entries (7 days by default), and the happy path needs them in its 24-hour window, so they are made again within 12 hours before each run.

```json
{
  "fixtureMadeAt": "2026-11-20T09:00:00Z",
  "alertId": "<fixture alert GUID>",
  "targetObjectId": "<the alert's object GUID>",
  "firstAdded": "<the target's TimeAdded, UTC ending in Z>",
  "entries": [
    { "source": "alerts", "kind": "alertRaised", "time": "<TimeRaised>", "objectId": "<GUID>", "alertId": "<fixture alert GUID>" },
    { "source": "stateChanges", "kind": "healthChange", "time": "<TimeGenerated>", "objectId": "<GUID>", "newState": "Healthy" },
    { "source": "maintenance", "kind": "maintenanceStarted", "time": "<StartTime>", "objectId": "<GUID>" },
    { "source": "maintenance", "kind": "maintenanceEnded", "time": "<EndTime>", "objectId": "<GUID>" },
    { "source": "tasks", "kind": "taskRun", "time": "<TimeScheduled>", "objectId": "<GUID>" },
    { "source": "events", "kind": "event", "time": "<TimeGenerated>", "objectId": "<GUID>", "number": 0, "publisher": "<PublisherName>" }
  ],
  "notFoundAlertId": "<story 005 monitor alert GUID>"
}
```

Every time is UTC ending in `Z`, recorded as SCOM returns it. Health states are in the console's words.

| Key | Selection criterion |
|---|---|
| `fixtureMadeAt` | When the owner started making the entries. Every entry is at or after it. |
| `alertId`, `targetObjectId` | The fixture alert, raised on AGENT01's Windows Computer or an object it hosts, or on `Cookdown.Lab.Fixtures.Computer01` (the route used on 2026-11-19), and the object it was raised on. That object is the timeline's target, so every other entry is on it or an object it hosts. Its 24-hour event read stops short of the 2,000-event scan cap ([story 009 quickstart, step 1](../../specs/009-object-timeline/quickstart.md#step-1-make-and-record-the-fixture-lab-writes-l1-l4-l5)). |
| `healthChange` | The newest change of the target's own top monitor (`System.Health.EntityState`) at or after `fixtureMadeAt`. The fixture maintenance makes at least two. |
| `maintenanceStarted`, `maintenanceEnded` | The target's own row of the window with the comment `Cookdown story 009 fixture`, put on the target (AGENT01's computer, or `Cookdown.Lab.Fixtures.Computer01`) with its contained objects and left to reach its scheduled end. |
| `taskRun` | The run with the batch ID the owner noted, on the target or an object it hosts. |
| `event` | The newest collected event at or after `fixtureMadeAt` with the number and publisher the owner noted, on the target or an object it hosts. |
| `notFoundAlertId` | Story 005's `monitorAlert` ID, from `expected-alert-details.json`. It is an alert, not an object, so the tool must return an error naming it when it is passed as `objectId`. |

The values in the example are illustrative: the script records what SCOM holds.

Asked for `alertId` with no other input, the tool should return a 24-hour window ending at the call, the recorded target and `firstAdded`, and every recorded entry at its recorded time, with no source `failed` or `timedOut`. Given `notFoundAlertId` as `objectId`, it should return an `error` naming that GUID. [Story 009 spec](../../specs/009-object-timeline/spec.md)

## Alert update

Story 010 writes to alerts, so its fixture is a **lab write** on the story's own kept object.
- The script `specs/010-update-alert/tests/Set-UpdateAlertFixture.ps1`, added by the build, makes it on demand. A build or test script never runs it.
- The script records each value from SCOM, not from the tool under test, in `tests/fixtures/local/expected-update-alert.json` ([story 010 quickstart, step 1](../../specs/010-update-alert/quickstart.md#step-1-the-fixture-object-and-a-rule-alert-lab-writes-l4)).
- The story never writes to the shared fixture alerts, or to the alerts stories 004, 005, 007 and 009 use.

```json
{
  "objectId": "<Cookdown.Lab.010.UpdateAlert object GUID>",
  "ruleAlertId": "<rule alert GUID>",
  "ruleAlertRaisedAt": "<TimeRaised, UTC ending in Z>",
  "monitorAlertId": "<monitor alert GUID>",
  "unknownResolutionState": 37,
  "closedStateName": "Closed"
}
```

| Key | Selection criterion |
|---|---|
| `objectId` | The story's own `Cookdown.Lab.Fixtures.Workbench` object, `Cookdown.Lab.010.UpdateAlert`, inserted once through the fixture connector and kept. Never a shared `Cookdown.Lab.Fixtures.*` object. |
| `ruleAlertId` | An open rule alert raised on that object by SDK event 9001, with a message unique to the run. A happy run closes it, so each happy run needs a fresh one. |
| `ruleAlertRaisedAt` | That alert's raise time, for the proof. |
| `monitorAlertId` | The alert that `Cookdown.Lab.Fixtures.Monitor.SdkEventHealth` raised on that object after SDK event 9101, with the monitor still Critical. Only the development checks use it, and event 9100 ends it. |
| `unknownResolutionState` | A code from 2 to 246 that is absent from the catalogue when the fixture is made: 37 if it is absent, as in the prototype. |
| `closedStateName` | The catalogue's name for 255. |

The values in the example are illustrative: the script records what SCOM holds.

Asked to close the rule alert with a comment, an owner, a ticket ID and a custom field, the tool should return:
- those values as stored;
- state 255 with the recorded name, and a resolved time;
- a new history entry holding the comment;
- each written by the profile's `SCOM_USERNAME`.

Asked to set the alert to `unknownResolutionState`, it should return an `error` naming the code. [Story 010 spec](../../specs/010-update-alert/spec.md)

## Alert actions

Story 011 needs one open monitor alert with a task, a diagnostic and recoveries, which no product alert in the lab has. So its fixture is a **lab write**: a fixture pack, and an alert on the story's own kept object.
- **The pack**: `Cookdown.Lab.AlertActions`, in [`lab/management-packs/`](lab/management-packs/), imported by lab setup's `Install-LabFixturePacks.ps1`. It is a copy of the prototype's Q09 recovery pack, with one harmless task, and an on-demand detection that never changes the state ([story 011 research, R10](../../specs/011-alert-actions/research.md#r10-fixture)).
- **The script**: `specs/011-alert-actions/tests/Set-AlertActionsFixture.ps1`, added by the build, makes the object and the alert on demand. A build or test script never runs it.
  - `-Phase Object` inserts the object once.
  - `-Phase Alert` raises the alert once the object is at least 15 minutes old, or finds it when it is still open.
- **The record**: the script records each value from SCOM, not from the tool under test, in `tests/fixtures/local/expected-alert-actions.json` ([story 011 quickstart, step 1](../../specs/011-alert-actions/quickstart.md#step-1-the-object-and-the-alert-lab-writes-l2-to-l5)).
- **The alert stays open** from run to run, because the tool changes nothing. Run `-Phase Alert` before each happy run: it records the open alert, or raises a new one if it was closed.

```json
{
  "objectId": "<Cookdown.Lab.011.AlertActions object GUID>",
  "objectAddedAt": "<TimeAdded, UTC ending in Z>",
  "alertId": "<monitor alert GUID>",
  "monitorName": "Cookdown.Lab.AlertActions.Monitor.SdkEventHealth",
  "monitorState": "Critical",
  "diagnosticId": "<diagnostic GUID>",
  "diagnosticEnabled": false,
  "resettingRecoveryId": "<recovery GUID>",
  "chainedRecoveryId": "<recovery GUID>",
  "resettingRecoveryEnabled": false,
  "chainedRecoveryEnabled": false,
  "taskId": "<task GUID>",
  "taskName": "Cookdown.Lab.AlertActions.Task.Marker"
}
```

| Key | Selection criterion |
|---|---|
| `objectId`, `objectAddedAt` | The story's own `Cookdown.Lab.AlertActions.Target` object, `Cookdown.Lab.011.AlertActions`, inserted once through the fixture connector and kept, and its insert time. Never a shared `Cookdown.Lab.Fixtures.*` object. |
| `alertId` | The open alert that the pack's monitor raised on that object after SDK event 9601, sent once the object was at least 15 minutes old. |
| `monitorName`, `monitorState` | The pack's monitor, and its state on the object in the console's words. It stays Critical while the alert is open. |
| `diagnosticId`, `diagnosticEnabled` | The pack's diagnostic, and its declared `Enabled`, false as `false`. |
| `resettingRecoveryId`, `chainedRecoveryId`, `resettingRecoveryEnabled`, `chainedRecoveryEnabled` | The pack's recovery that resets the monitor, and the one chained to the diagnostic, with each one's declared `Enabled`, false as `false`. |
| `taskId`, `taskName` | The pack's harmless task. Story 011 lists it. Story 022 runs it on the kept fixture after exact confirmation. |

Story 007's `objectId` from [Object details](#object-details) serves the named failure, and story 005's two alerts from [Alert details](#alert-details) serve the development checks.

Asked for `alertId`, the tool should return:
- the update option naming `scom_update_alert`;
- reset available at the recorded state, for a unit monitor with auto-resolve on;
- recalculate available;
- the diagnostic and both recoveries, with their recorded flags and chain;
- the task, with none of the three hidden `System.Health` tasks;
- no list cut short, and no `unavailable` part.

Asked for story 007's object ID, it should return an `error` naming that GUID. [Story 011 spec](../../specs/011-alert-actions/spec.md)

## Execute a SCOM action

Story 022 uses the kept object and alert above. The provider owns the Fast Lab mutation lease and imports `Cookdown.Lab.AlertActions` 1.0.2.0 with the shared installer. The pack's disabled, non-resetting plain recovery collects event 9608. The new standalone diagnostic emits fixed event data 9609 and has no linked recoveries. The two original 011 diagnostic and chained recovery definitions remain intact. Keep the 011 alert open and its monitor in Error with a retained latest Error event. If that event must be renewed, the provider alone cycles the fixture monitor with 9600 and 9601 and records the new open alert using the 011 fixture script.

Only the kept marker task, new standalone diagnostic and plain marker recovery are authorized for the happy check. For each one, verify the live preview against the independently named action, object and applicable event before sending the operator-approved confirmation. The script's approval switch requires the operator's prior authorization for those exact calls. The test does not run arbitrary catalogue actions or supply task parameter values. The task repeat, two unsupported recovery previews and original linked-diagnostic preview must add no result rows. Preserve the historical linked diagnostic result, chained recovery result and collected event 9604.

The provider creates one uniquely named `Cookdown.Lab.022.Recovered.<suffix>` object using `specs/022-execute-scom-action/tests/Set-ExecuteActionFixture.ps1`. Run the setup script in the repository SCOM PowerShell launcher with the explicit management group and existing lab role.

- `-Phase CreateSecond -AllowLabWrite` creates one new connector-owned object of the fixture class. Record its exact object ID and wait up to 15 minutes for its first monitor state.
- `-Phase RaiseSecond -ExpectedObjectId <id> -AllowLabWrite` sends event 9601 once, after the object has its monitor state. Qualify its retained Error event and zero diagnostic rows.
- After the client's preview, `-Phase RecoverSecond -ExpectedObjectId <id> -ExpectedErrorEventId <id> -ExpectedDiagnosticId <standalone-id> -PreviewExpiresUtc <time> -AllowLabWrite` sends event 9600 to this exact second object. Verify Success on a newer event while the original Error event remains retained and the preview is current.
- After the client's refusal check, `-Phase RemoveSecond -ExpectedObjectId <id> -AllowLabWrite` removes discovery ownership for that single temporary object. Verify its absence independently and check that the kept object remains Error with its open alert. Leave pack 1.0.2.0 installed.

Use the read-only `specs/022-execute-scom-action/tests/Get-ExecuteActionFixture.ps1` in Windows PowerShell 5.1 with `-Profile <lab>` to record `tests/fixtures/local/expected-execute-action.json` from SCOM. Its snapshot includes the profile, group, effective identity, pack version, action IDs and definitions, the kept object and monitor events, task/diagnostic/recovery result IDs, the task location ID when recorded, and the event 9604 and 9608 results. `diagnosticId` is the original linked definition. `standaloneDiagnosticId` is the new eligible definition. Use `-QualifyRecoveryCatalogue` during provider qualification to compare unpaged IDs with IDs read from each installed pack. Pass `-SecondObjectName <name>` for the temporary object. After recovery, add `-OriginalSecondEventId <id>` to compare standalone diagnostics on both the old event and the entire second object. The retained tests take independent snapshots around calls.

Use PowerShell 7.5 for the two reference-client checks. Pass the explicit profile and frozen full-deployment manifest. The manifest path must end in `.manifest.json` alongside the immutable deployment directory. The drift check uses separate Preview and Confirm sessions, with an encrypted phase receipt in the ignored `tests/.out` directory. Keep the same Windows deployment principal, endpoint and SCOM account for both sessions. Only the provider gets the object and event identifiers and expiry for the handoff. The test wrapper guards the exact arguments before forwarding one request through the unchanged harness. Its private raw capture is transient and passing summaries contain identifiers, lengths, counts and timing only. [Story 022 spec](../../specs/022-execute-scom-action/spec.md) · [Plan](../../specs/022-execute-scom-action/plan.md)

## Performance counters

Story 012 reads one object's performance counters from `tests/fixtures/local/expected-performance-counters.json`. The fixture is read-only: it uses existing lab content on SQL01 and writes nothing to the lab. Do not fill the file in by hand or from the tool under test. The read-only script `specs/012-list-performance-counters/tests/Get-PerformanceCountersFixture.ps1`, added by the build, reads each value from SCOM and writes the file ([story 012 quickstart, step 1](../../specs/012-list-performance-counters/quickstart.md#step-1-the-fixture-record-read-only-l1-and-l2)). Story 013 shares it.

```json
{
  "recordedAt": "2026-11-20T09:00:00Z",
  "objectId": "<the Reporting Services instance's GUID>",
  "computerId": "<its computer's GUID>",
  "operatingSystemId": "<the computer's operating system's GUID>",
  "masterDatabaseId": "<the computer's master database's GUID>",
  "ssrsSeriesId": "<series GUID>",
  "osSeriesId": "<series GUID>"
}
```

| Key | Selection criterion |
|---|---|
| `objectId` | A Reporting Services instance, class `Microsoft.SQLServer.ReportingServices.Windows.Instance`, hosted by a Windows computer. It is given to the script as `-ObjectId`. In SCOMLAB it is SQL01\SSRS, `74c4f1e5-b78f-f62a-c4c5-86e06d817335`. |
| `computerId` | The top of `objectId`'s hosting chain, which must be a `System.Computer`. |
| `operatingSystemId` | The one `Microsoft.Windows.OperatingSystem` object that the computer hosts. |
| `masterDatabaseId` | The one `Microsoft.SQLServer.Windows.Database` object named `master` in the computer's containment subtree. Its host is the SQL Server engine, which the computer contains but doesn't host. |
| `ssrsSeriesId` | `objectId`'s series with performance object `SQL RS Instance` and counter `Memory Used By Other Processes (%)`. |
| `osSeriesId` | `operatingSystemId`'s series with performance object `Memory` and counter `Available MBytes`. |
| `recordedAt` | When the script ran, UTC ending in `Z`. |

The script stops with `FAIL <reason>`, and writes nothing, in these cases:
- a value is missing;
- either series has no sample in the last 24 hours (lab check L1, the spec's first blocking condition);
- the computer is in maintenance (lab check L2). SQL01 is one of story 006's maintenance targets, so end that story's windows first.

Run it before each happy run. Series IDs last while the rule and the object exist; grooming removes samples after 7 days and leaves the series. Values drift daily, so the checks test presence and structure, never numbers.

The named failure takes story 005's `monitorAlert.id` from [Alert details](#alert-details). The development checks use `computerId` and `masterDatabaseId`.

Asked for `objectId` with `scope` computer and `nameFilter` memory, the tool should return:
- `computerId`, found by hosting;
- `ssrsSeriesId` under `objectId`, and `osSeriesId` under `operatingSystemId`, each with a `lastSample` and `samples24h` above 0.

Given story 005's monitor alert ID as `objectId`, it should return an `error` naming that GUID. [Story 012 spec](../../specs/012-list-performance-counters/spec.md)

## Performance data

Story 013 reads one counter's history for the series of [Performance counters](#performance-counters), and checks the collecting rule's settings against `tests/fixtures/local/expected-performance-data.json`. The fixture is read-only. Do not fill the file in by hand or from the tool under test. The read-only script `specs/013-get-performance-data/tests/Get-PerformanceDataFixture.ps1`, added by the build, reads `ssrsSeriesId` and `objectId` from `expected-performance-counters.json`, then the series' rule and its resultant overrides from SCOM, and writes the file ([story 013 quickstart, step 1](../../specs/013-get-performance-data/quickstart.md#step-1-the-fixture-records-read-only-l1-to-l3)).

```json
{
  "recordedAt": "2026-11-20T12:30:00Z",
  "seriesId": "<ssrsSeriesId>",
  "objectId": "<objectId>",
  "collection": { "intervalSeconds": 900, "optimized": false, "overridden": false }
}
```

| Key | Selection criterion |
|---|---|
| `seriesId`, `objectId` | Copied from `expected-performance-counters.json`. The series' owner must be `objectId`. |
| `collection.intervalSeconds` | The rule's overrideable `IntervalSeconds` or `Frequency`: the effective value when an override wins on `objectId`, otherwise the literal pack default. In SCOMLAB, `IntervalSeconds` 900. |
| `collection.optimized` | True when the same module also has overrideable `MaximumSampleSeparation` and `Tolerance`. False in SCOMLAB. |
| `collection.overridden` | True when any of those parameters has a winning override on `objectId`. False in SCOMLAB. |
| `recordedAt` | When the script ran, UTC ending in `Z`. |

The script stops with `FAIL <reason>`, and writes nothing, when `expected-performance-counters.json` is missing, the series' owner isn't `objectId`, or the rule's interval isn't a literal number (lab check L3). Run it after story 012's recorder, before each happy run.

Asked for `objectId` and `ssrsSeriesId` with no window, the tool should return `state` `samplesPresent`, a 24-hour window, at most 200 points with `min ≤ avg ≤ max`, `summary.samples` equal to the sum of each point's `n` and `nulls`, and `collection` matching the record. Asked for `objectId` and `osSeriesId`, it should return an `error` naming `operatingSystemId`. [Story 013 spec](../../specs/013-get-performance-data/spec.md)

## MCP usability fixtures

- [014 — Offline help](014-offline-tool-help.md)
- [015 — Unsupported arguments](015-reject-unknown-arguments.md)
- [016 — Find alerts](016-active-alert-discovery.md)

## Management pack catalogue

Story 017 reads `tests/fixtures/local/expected-management-packs.json`. On the assigned lab, use the same profile and SCOM identity as the client. Record more than 100 distinct visible packs, including a pack with no display name. Confirm these lookup roles before editing or proving the tool:

| Request | Required catalogue evidence |
| --- | --- |
| `01c8b236-3bce-9dba-6f1c-c119bcdc2972` | The GUID identifies `System.Library`. |
| `cookdown.lab.fixtures` | The exact system name `Cookdown.Lab.Fixtures` and at least one distinct pack matching only by substring. |
| `System Center Core Monitoring` | A visible pack with this exact display name and at least one distinct pack matching only by substring. |
| `Windows Server` | At least one system- or display-name substring match and no exact match. |
| `Cookdown.Lab.NoSuchPack` | No visible match. |

If the exact system-name query has no additional substring-only match, have a fixture administrator create an empty, unsealed management pack in the assigned lab. Set the unsealed pack’s manifest `Identity/ID` to `Cookdown.Lab.Fixtures.Story017.ExactMatch`, `Identity/Version` to `1.0.0.0` and its name to a distinct label. Leave it empty of monitoring elements. Import the pack in the Operations console under **Administration → Management Packs** and verify its system name in the SDK catalogue. Record the new pack’s ID in the ignored local fixture notes. If an existing pack already qualifies, use it as-is.

Refresh the independent catalogue and verify both exact-precedence roles before running the checks. Keep the additional pack through dependent reruns. Afterwards the fixture administrator removes only the pack they created, after matching its ID and system name, and verifies its absence in a fresh catalogue.

Record the catalogue through the SDK independently of the MCP tool. In 64-bit Windows PowerShell, with `SCOM_SDK_PATH` set, run from the repository root. Set the assigned profile and expected group for the session. The profile uses the same environment-based settings as the host.

```powershell
$profile = 'test-lab-fast-mcp'
$expectedGroup = 'ScomLabFast'
$settings = Get-Content -Raw -LiteralPath ".claude/scom-$profile.json" | ConvertFrom-Json
$server = @($settings.mcpServers.PSObject.Properties.Value)[0]
$previousUser = $env:SCOM_USERNAME
$previousPassword = $env:SCOM_PASSWORD
try {
    $env:SCOM_USERNAME = $server.env.SCOM_USERNAME
    $env:SCOM_PASSWORD = $server.env.SCOM_PASSWORD
    $catalogue = .\tools\scom\Invoke-ScomSdkProbe.ps1 -ManagementServer $server.env.SCOM_Scom__ManagementServer -Probe {
        param($group)
        if ($group.Name -cne $expectedGroup) { throw 'The profile resolved to an unexpected group.' }
        [pscustomobject]@{
            profile = $profile
            group = $group.Name
            identity = $group.GetUserName()
            recordedAtUtc = [DateTime]::UtcNow.ToString('o')
            packs = @(foreach ($pack in $group.ManagementPacks.GetManagementPacks()) {
                [pscustomobject]@{
                    id = $pack.Id.ToString('D')
                    name = $pack.Name
                    displayName = if ($pack.DisplayName) { $pack.DisplayName } else { $null }
                    version = $pack.Version.ToString()
                    sealed = [bool]$pack.Sealed
                }
            })
        }
    }
    New-Item -ItemType Directory -Force -Path tests/fixtures/local | Out-Null
    $catalogue | ConvertTo-Json -Depth 5 |
        Set-Content -LiteralPath tests/fixtures/local/expected-management-packs.json -Encoding UTF8
}
finally {
    $env:SCOM_USERNAME = $previousUser
    $env:SCOM_PASSWORD = $previousPassword
}
```

Record immediately before each acceptance script. After the script, take an independent second reading under the same profile into another ignored file and compare the sorted IDs and all four copied fields. Use each script's optional `-ResultPath` to stage the summary under ignored `tests/.out/`. Move it to the story's `tests/results/` only after the bracket agrees. A difference invalidates the result. The pack catalogue is a read-only fixture. If any role is missing, report the missing criterion to the coordinator and stop before product edits or proof.

## Group health

Story 018 uses `tests/fixtures/local/expected-group-health.json`. Use the same authorized identity for the independent fixture read and MCP client. Select a group with two to 25 list-eligible direct members, including at least two in Warning or Error, and at least one in another state. Use a group with both Error and Warning when available to check state ordering. Select the `Party Checkout Scope Parent` with the failed Checkout API and its nested group as its two direct members, and the `Party Checkout` service as the named non-group.

Record `profile`, `group` (SDK management group name), `identity`, `recordedAtUtc`, `primary` and `parent` (each with a group `id`, `displayName` and `members` array), and `nonGroupId`. For each member record `id`, `displayName`, `state`, `isAvailable` and `inMaintenance`, with `path` and `stateLastModified` when present. Use SDK state names, and UTC ISO 8601 with `Z` for times. Independently derive the members from the group's one-level `System.Containment` relationships, including derived classes and excluding deleted rows. Compare them by ID and fields with the SDK one-level object read. Recheck immediately before and after the client scripts and stop on drift.

From the story worktree, record the qualified group and run the three checks using the same profile:

```powershell
$story = 'specs/018-get-group-health/tests'
$profile = '<assigned-profile>'
$groupId = '<qualified-group-guid>'
$fixture = & powershell.exe -NoProfile -NonInteractive -File "$story/Get-GroupHealthFixture.ps1" -Profile $profile -PrimaryId $groupId
if ($LASTEXITCODE -ne 0) { throw 'Group health fixture qualification failed.' }
$fixture | Set-Content -Encoding utf8 tests/fixtures/local/expected-group-health.json
```

Pass `-Profile $profile` to each retained script. For an independent review, use `-ResultPath` to select a separate ignored output path.

Coordinate endpoint registration and the temporary failure with the fixture provider. The provider checks that any failure marker belongs to this run before cleanup, then confirms the endpoint recovers and the associated alert closes. See the [story plan](../../specs/018-get-group-health/plan.md#fixture-gate-and-proof).

## Object effective monitoring

Use the assigned lab profile for recording and the normal client checks.
Select a management server health service and a computer control by class and
name. The health service must have more than 200 applicable workflows, both
known opposite override outcomes and both monitoring-level winners. Use the
current story 005 monitor alert for the named failure.

The fixture provider owns the unsealed `Cookdown.Lab.Story019.EffectiveMonitoring`
pack. Run `Install-EffectiveMonitoringFixture.ps1` via
`tools/scom/Invoke-ScomPowerShell.ps1` with the profile, selected health-service
ID and lab group. The installer renders two instance overrides with that ID and
refuses to replace an existing pack. Verify both context-instance IDs and
reversed resultant values. Record the installed identity and leave the approved
pack with its named owner. For cleanup, use the Operations console with the
same lab and account to remove only the recorded unsealed name, ID and version.
Verify the two rules are then absent.

Run `Get-EffectiveMonitoringFixture.ps1` via the same SDK wrapper with the
profile and health-service and computer IDs. Write its JSON to ignored
`tests/fixtures/local/expected-effective-monitoring.json`. The recorder reads
each workflow independently, verifies selected order and projects the rows
unreached after the later monitoring-level read. Re-record and compare the
healthy fixture immediately before and after each retained check.

For the timing check, create a local MCP profile with command `pwsh` and
arguments `-NoProfile -NonInteractive -File` followed by the path to
`tests/fixtures/lab/scripts/Start-EffectiveMonitoringTimingHost.ps1` and its
`-Profile`, `-FixturePath` and `-FrozenManifest` arguments. The manifest lists the
relative path and SHA-256 for every file under the Release deployment,
including Adapter DLL and PDB. Set the timing profile server environment value
`SCOM_EFFECTIVE_MONITORING_TIMING_RECEIPT` to a fresh absolute ignored path.
Supply the same path with
`-TimingProfileReceipt` when you run the unestablished check. The launcher
verifies the manifest, owns the fresh host and forwards initialization. It
holds the single agreed tool call until the isolated Visual Studio desktop
CLR debugger is armed. The debugger checks the stopped workflow, resumes
after the real elapsed budget and detaches. Verify the exact structured
response, both owned process exits and healthy recovery. If this standard
debugger cannot bind or the client times out, record the concrete fixture
blocker and hand back the lab.

## Management group status

Use a local profile for the assigned lab's Release host. The profile's SCOM
identity needs to enumerate management servers and the Administration agent
inventory. With the [maintenance fixture](#maintenance-overview) active, record
the available, Uninitialized Agent in the recursive computer window and the
Agent outside the one-level window. Confirm the computer and Agent IDs
independently. End the two owned windows after the primary checks and verify
recovery before running earlier checks.

`Get-ManagementGroupStatusFixture.ps1` under the story's `tests/` runs in
64-bit Windows PowerShell. It loads each server health service and Agent
object by ID. It retrieves open alerts on the server computer recursively and
on its watcher one level deep, then counts distinct alert IDs by severity.
The recorder checks the Administration agent's stored state against its Agent
object and counts availability and maintenance independently. The retained
checks re-record and compare the bracket around each Claude call. The default
before-record path is ignored `tests/fixtures/local/expected-management-group-status.json`.

For the selective failure, supply the independently established SDK lookup error as
`-ExpectedFailureReason` and the Release file manifest (including the Adapter
PDB) as `-FrozenManifest`. The check launches a manifest-verified host and uses
the Visual Studio managed .NET Framework debugger to substitute a missing class
name at the Agent lookup. Server and alert reads must still succeed. The
optimized Release host has refused this assignment. If the controller cannot
establish the substitution, report the selective check as unverified. Disposing
the management group invokes connection recovery and does not isolate the
Agent lookup. [Story 020 verification](../../specs/020-get-management-group-status/proof.md)

## SCOM overview

[Story 021](../../specs/021-get-scom-overview/spec.md) uses retained alert rows from the same management group and effective identity as the MCP profile. Run [Get-ScomOverviewFixture.ps1](lab/scripts/Get-ScomOverviewFixture.ps1) under `tools/scom/Invoke-ScomPowerShell.ps1` with the assigned `-Profile` and `-ExpectedGroup`. The success scripts run the recorder before and after each client session. The before record is `tests/fixtures/local/expected-scom-overview.json`. Both records contain the SDK group and identity, observation times, and each retained alert's ID, resolution state, severity, priority, raised time and modification time.

| Alert role | Selection criterion |
|---|---|
| Older open and recently modified | Raised before the 24-hour cutoff, modified within it, with a resolution state other than 255. |
| Recent custom state | A Warning raised within the 24-hour window in state 160. |
| Open Error | Severity 2 with a resolution state other than 255, at any age. |
| Recent Closed and Closed Error | A Closed alert raised within 24 hours, and a Closed severity-2 alert of any age. The roles may use one alert. |
| Crossing alert | Open, raised between adjacent whole-hour lookbacks in 1–168, more than five minutes from each hour boundary. No other open alert is aged between the shorter lookback minus five minutes and the longer lookback at recording. Its last modification is inside the shorter echoed window. A Closed alert was raised after both echoed cutoffs. |

Ask `scom_get_overview` with no arguments for the default window, then use the selected crossing alert's longer and shorter whole-hour lookbacks. At each echoed cutoff, count the open rows, their subset raised at or after the cutoff, and their severity-2 subset. The shorter lookback excludes exactly the crossing ID from its raised-since subset. The open and Error counts agree in both calls.

Use existing qualifying alerts first. Under an assigned write lease, raise a Warning with a unique message using [Send-LabFixtureEvent.ps1](lab/scripts/Send-LabFixtureEvent.ps1). Use [Set-ScomOverviewCustomState.ps1](lab/scripts/Set-ScomOverviewCustomState.ps1) with the exact assigned group, alert ID, target object ID and event message to verify its provenance and set state 160 with `-AllowLabWrite`. Close generated alerts owned by the lease at handback. If the coordinator approves changing a shared alert's owner, record and restore its exact original owner and report the persistent history and modification time. Recompute the crossing against current observations after any wait.

## Object health tree

[Story 023](../../specs/023-get-object-health-tree/spec.md) uses the synthetic
Cookdown.Lab.Fixtures Computer02 and its uniquely related operating system.
Use the [read-only recorder](lab/scripts/Get-ObjectHealthTreeFixture.ps1) in
64-bit Windows PowerShell with the assigned profile and SDK management group.
Pass the exact Computer and OS IDs and select Baseline, Error or Restored.
The recorder checks the class and name roles, unique hosting relationship,
stored states, the independent story 005 monitor alert and the availability
and maintenance flags. It emits JSON. Keep run observations in
`tests/fixtures/local/`.

Own a Success baseline and confirm no open SdkEventHealth alert on the OS
before sending one 9101 to that OS through the existing guarded lab event
writer. In Error, require the stored path from Computer EntityState through
AvailabilityState and ComputerFromOperatingSystem to OS AvailabilityState
and SdkEventHealth. The dependency is WorstOf. The recorder reports the
independent graph, order, cut position, member counts and exact open alert.
Pass that alert ID to the before/after recordings and to Restored. After proof,
send one 9100 to the same OS, verify the original states and flags and confirm
the owned alert reached resolution 255. Event and audit history remain in SCOM.

Ask `scom_get_object_health_tree` with the Computer ID, first without a limit
and then with the recorded dependency position. The first call follows the
entire observed Error path. The second stops at the unread dependency with
a `nodeLimit` cut and no member count. Separately send the known story 005
monitor alert ID and expect the structured object-not-found error.

## Monitoring inventory discovery

Story 024 uses existing visible objects in the assigned management group. Keep the reference values, observation time and effective identity in the checkout's ignored local fixture record. Use the SCOM console as the operator reference.

| Input to qualify | Selection criterion and expected evidence |
| --- | --- |
| WEB01 and its C: disk | Select a unique Windows server computer by short name. Record its qualified name and ID. From the operating-system, disk, network-adapter and IIS website views, record instances belonging to that computer, their IDs, names, classes and stored states. Include a healthy object. Where available, identify a healthy object with no alert and a same-name instance on another host to exclude by ID. Use controlled development data for either distinction the live fixture lacks. An empty visible website view is valid if its scope and completeness are established. |
| Selected disk's configuration | Before the conversation, use the existing effective-monitoring read for the independently identified disk. Record named enabled rules and monitors, totals, truncation and unresolved settings. This baseline tests the new tool's handoff to a known object. The console observations above verify inventory membership. |
| Default server population | Select a small stable estate that spans at least two small pages. Record visible computer identities by Windows, Linux and UNIX platform and one same-name non-server role. Document which class families are installed and readable. For a missing live platform, use representative class and instance data with the expected IDs recorded independently. Identify that coverage as a mapping check. |
| Invalid inventory root | Select a visible alert's own ID and independently establish that it resolves to no monitored object. Passing this GUID as the root must produce a lookup error. |

Use the operator wording and the three client checks in the [inventory specification](../../specs/024-find-monitoring-inventory/spec.md#user-scenarios--testing). Refresh the reference before proof. Role views can establish the objects in the checked roles without establishing the full population of every custom class.

## Credential Manager connection

Story 025 uses lab account B, the account the profile's `SCOM_USERNAME` already names, saved as a generic Windows Credential Manager entry. It needs no SCOM object. Keep the target names and the observed identity in the checkout's ignored local fixture record.

| Input to qualify | Selection criterion and expected evidence |
| --- | --- |
| Saved account | The test saves B under the story-owned target `cookdown-scom-mcp-story025`, which is fixed in the script. It uses `CredWrite` with the password from the profile passed as `-Profile`, running as the Windows account A that launches the reference client, and deletes the entry afterwards. A must differ from B. Store the username in a letter case that differs from B's directory form, so an echo can be told apart from SCOM's answer. Use the default target `cookdown-scom-mcp` only for a development check, so the test never overwrites an operator's own entry. |
| Wrong saved password | The test saves B under a second story-owned target, `cookdown-scom-mcp-story025-wrong`, with the `scom-lab-wrong-password` profile's password, and deletes it afterwards. Before the run, confirm that `cmdkey /list:<target>` shows neither story target, so a leftover entry is never reused. |

Launch the server with `SCOM_CREDENTIAL_TARGET` set to the fixture target, with `SCOM_USERNAME` and `SCOM_PASSWORD` set to empty in its MCP config (the server treats empty as unset), and with both cleared from the test's own process. Use the two client checks in the [credential specification](../../specs/025-credential-manager-connection/spec.md#user-scenarios--testing).

## Setup script

Story 026 uses lab account B, the account the profile's `SCOM_USERNAME` already names, and a copy of the lab management server's `SDK Binaries` folder. It needs no SCOM object. Keep the paths, names and observed identity in the checkout's ignored local fixture record.

| Input to qualify | Selection criterion and expected evidence |
| --- | --- |
| Account B | Build the `PSCredential` from the profile inside the test process only. Store the username in a letter case that differs from B's directory form, so an echo can be told apart from SCOM's answer. The Windows account that runs the test must differ from B. |
| SDK copy | Copy the management server's `SDK Binaries` folder to a local path. Confirm it holds the three `Microsoft.EnterpriseManagement` assemblies, that they are not `X86` builds and that they have no `Zone.Identifier` stream. Record the Core file version. |
| Broken SDK copy | Copy the same folder without `Microsoft.EnterpriseManagement.Runtime.dll`. |
| Story-owned names | Use a client entry name and a credential target such as `cookdown-scom-mcp-story026`. Before each run, confirm that `claude mcp get <name>` and `cmdkey /list:<target>` find nothing, so a run never replaces an operator's `cookdown-scom-mcp` entries. |

Use the two checks and the manual observation in the [setup script specification](../../specs/026-setup-script/spec.md#user-scenarios--testing).

## Package script

Story 027 uses the [setup script](#setup-script) inputs and sets both the client entry name and the credential target to `cookdown-scom-mcp-story027`. Pass the lab profile to the checks with `-Profile`. No SCOM object is needed.

Create `tests/fixtures/local/package-script.json` with the SDK copy's path and the expected SCOM management group name for that profile. Replace both example values with your lab's values. The ZIP install check compares the `managementGroup` returned by `scom_test_connection` with this fixture value.

```json
{
  "sdkPath": "C:/SCOM/SDK Binaries",
  "managementGroup": "ExampleManagementGroup"
}
```

Use the two checks in the [package script specification](../../specs/027-package-script/spec.md#user-scenarios--testing).

## Connection recovery

[Story 028](../../specs/028-connection-recovery/spec.md) writes no SCOM object. Its faults are the System Center Data Access Service (`OMSDK`) on the assigned lab's management server, and a debugger disposing the SDK group of the owned MCP process. Run them only in the story's build slot, with no other session on the lab: stopping `OMSDK` interrupts every SDK client of the lab.

Write ignored `tests/fixtures/local/connection-recovery.json` with `profile`, `winRmComputer` (the management server's DNS name, for Kerberos), `winRmUserPrincipal` (the profile's account as `user@DOMAIN`) and `identity` (the identity SCOM reports for the profile). The password comes from the profile. WinRM must be able to read, stop, start and restart `OMSDK` as that account.

The canary is an independent SDK connect through `tools/scom/Invoke-ScomSdkProbe.ps1`. Handback: `OMSDK` and `cshost` running, the canary connecting, and no `devenv` left by the disposal check. Each check does this in its own `finally`, and its saved result records it. The disposal check needs Visual Studio with the managed .NET Framework debugger, as story 020's does. [Quickstart](../../specs/028-connection-recovery/quickstart.md)
