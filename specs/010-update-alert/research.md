# Research — 010 Update one alert

**Reader**: the implementer of `scom_update_alert`, its fixture script and the re-runs of earlier stories. Each item gives the decision, the evidence and what was rejected.
- Items marked **lab check** (L1 to L4) are confirmed in [quickstart](quickstart.md) steps 0 to 2, under account B, before the write path is coded.
- L5 comes from the happy path.
- Scratch output stays local. The rerun procedure is summarized in [R14](#r14-lab-check-outcomes).

**Offline evidence (2026-11-19)**: reflection over the installed SCOM 2022 console SDK (`Microsoft.EnterpriseManagement.OperationsManager` and `.Core`, assembly version 7.0.5000.0), through `tools/scom/Invoke-ScomSdkProbe.ps1`, with no connection. It confirmed every member named below:

| Type | Members | Notes |
|---|---|---|
| `MonitoringAlert` | settable: `ResolutionState` (`byte`), `Owner`, `TicketId`, `CustomField1` to `CustomField10`, `TfsWorkItemId`, `TfsWorkItemOwner`, `ConnectorId` (`Guid?`) | This story sets only the first four kinds |
| `MonitoringAlert` | read-only: `LastModified`, `LastModifiedBy`, `TimeResolved` (`DateTime?`), `ResolvedBy`, `TimeResolutionStateLastModified`, `IsMonitorAlert`, `RuleId`, `ProblemId`, `MonitoringObjectId`, `RepeatCount` | — |
| `MonitoringAlert` | `Update(string)`, `Update(string, MonitoringConnector)`, `Refresh()`, and `GetMonitoringAlertHistory()`, which returns `ReadOnlyCollection<MonitoringAlertHistory>` | None is obsolete. Only `Update(string)` and `GetMonitoringAlertHistory()` are used |
| `MonitoringAlertHistory` | `Id` (`Guid`), `MonitoringAlertId`, `TimeModified`, `TimeModifiedOffset`, `TimeAdded`, `ModifiedBy`, `Comments`, `ResolutionState`, `Owner`, `TicketId`, `CustomField1` to `CustomField10`, the TFS fields, `ConnectorId`, `Context`, `TimeResolutionStateLastModified` | `Id` is the row ID that R5 snapshots |
| `OperationalData` | `GetMonitoringAlerts(MonitoringAlertCriteria, DateTime?)`, which returns `IList<MonitoringAlert>`; `GetMonitoringAlertResolutionStates()`; `UpdateMonitoringAlerts<T>(IList<T>, string)` | None is obsolete. The bulk update is not used |
| `MonitoringAlertProperty` | `Id`, `Name`, `Parameters`, `ResolutionState`, `Owner`, `TicketId`, `CustomField1` to `CustomField10`, `LastModified`, `LastModifiedBy`, `TimeResolved`, `ResolvedBy` | For the partial read-back |
| `Microsoft.EnterpriseManagement.Common` | `AlertMonitorUnhealthyException`, `ConcurrentUpdateException`, `ObjectNotFoundException` and `UnauthorizedAccessMonitoringException`, all derived from `EnterpriseManagementException`. `UnauthorizedAccessEnterpriseManagementException` derives from `UnauthorizedAccessMonitoringException` | — |
| `PartialMonitoringObject` | `GetMonitoringStates(IEnumerable<ManagementPackMonitor>)` | The `ICollection<ManagementPackMonitor>` overload is `[Obsolete]`, as story 009 found |

`ModelContextProtocol` 2.2.0's `McpServerToolAttribute` has `ReadOnly`, `Destructive`, `Idempotent` and `OpenWorld` (checked in the package's XML documentation).

**Prior validation**: the prototype's C21 UpdateAlert, C30 AlertHistory, C02 ResolutionStateCatalogue and D07 AlertMonitorResetSetting, proven against SCOM 2022 on 2026-11-13 to 15 as an Operations Manager Administrator, and listed in the spec's domain handoff. The fixture uses account B with that role.

## R1 Shape of the change

**Decision**: a new tool, `scom_update_alert`, on the existing `AlertTools` class in the Host. It calls one new method on the alerts area: `UseManagementGroup(c => c.Alerts.UpdateAlert(request))`.
- `IAlertOperations` and `AlertOperations` gain `UpdateAlert(AlertUpdateRequest)`, which returns an `AlertUpdateOutcome` ([contract](contracts/scom_update_alert.md#types)).
- The new Core types go in `src/Cookdown.Scom.Mcp.Core/Alerts/`, beside story 004's `ResolutionStateRef`, which is reused.
- `BaseManagementGroupOperation` and `IOperations` gain the cache-dirty flag (R3).
- Stories 004, 005 and 009's catalogue lookups set the flag (R3). Nothing else in them changes.

**Reuse**:
- story 005's `IdEquals` criterion and the partial reader's `Required` helper, both in `AlertOperations`;
- story 003's catalogue, `GetResolutionStates()`, and its private loader `LoadResolutionStates()`;
- story 007's `ObjectOperations.Words`, `internal` since story 009, for the monitor's health words;
- `ScomValues.AsScomUtc` and `ScomValues.NullIfEmpty`.

**Rejected**:
- A separate write area: it would add an area for one method, when the alerts area already owns the catalogue and the alert reads.
- Calling story 005's `GetAlert` for the monitor and object: it reads the whole alert explanation, far more than the gate needs.

## R2 Loading the alert, and the comparison

**Decision**:
- **Load**: `OperationalData.GetMonitoringAlerts(new MonitoringAlertCriteria(IdEquals(id)), null)`. It returns full `MonitoringAlert` objects, because only the full object has the setters and `Update`.
  - No row means not found.
  - More than one row is an error, "SCOM returned <n> alerts for ID <id>.", which no lab has shown.
- **Compare** each requested value with the stored one:
  - Text is compared ordinally, so changing the owner from `bob` to `Bob` is a change.
  - `null` and `""` both mean empty. A field never written reads back `null`, and a cleared one reads back `""` (prototype lab). So clearing an empty field is no change.
  - The resolution state is compared as a number.
- **`changed`** lists the changed fields in the input table's order: `resolutionState`, `owner`, `ticketId`, then `customField1` to `customField10`.
- **A comment alone** still writes, and adds a history row (FR-004).

**Rejected**: `GetMonitoringAlert(Guid)` and `MonitoringAlert.Refresh()`, which go through an SDK cache keyed on the alert ID when it is enabled. `Refresh()` also discards unsaved changes.

## R3 The resolution-state check, the fresh read and the cache-dirty flag

**Decision**:
- **The check**: look the code up in `GetResolutionStates()`, the cached catalogue. On a miss, call `LoadResolutionStates()` once for a fresh copy.
  - The fresh copy is used for this call only and is not stored (owner, clarify round).
  - If the fresh copy holds a code the cached copy lacks, mark the alerts area's cache dirty.
  - If the requested code is still missing, return the unknown-code error.
- **The state's name**: the read-back names the state from whichever copy the check used.
- **The flag**:
  - `BaseManagementGroupOperation` gains `IsCacheDirty`, which nothing reads in this story, and `MarkCacheDirty()`.
  - `ClearCache()` empties the cache and clears the flag.
  - The flag is an `int` updated with `Interlocked` and read with `Volatile`, because the timeline reads its sources in parallel.
  - `MarkCacheDirty()` goes on `IOperations`, so code in one area can mark another area's cache.
- **Where the flag is set** (owner, clarify round):
  1. this story's check;
  2. story 004's recent-alerts mapping in `AlertOperations`, when a row's code is not in `stateNames`;
  3. story 005's `GetAlert`, when its loop finds no name for the code;
  4. story 009's `TimelineAlerts`, when `stateNames` lacks a code. It marks the alerts area through `Connection.Alerts.MarkCacheDirty()`, because the catalogue belongs to that area. `TimelineOperations` already reads the catalogue there.
- **What the flag means**: the cache *may* be out of date. SCOM stores codes the catalogue lacks: the prototype stored 37 without an error. So an alert in such a state marks the flag on every read. A later cache story should treat the flag as a hint, not proof.

**Rejected**:
- Replacing the cached copy, which the owner declined.
- An expiry on the catalogue, which would change story 003's cache for every tool.

**Earlier stories**: stories 004, 005 and 009's code changes, and so does every area's `ClearCache()`. So SC-005 re-runs every earlier story's scripts (R12).

## R4 Setting values, clearing, and the limits

**Decision**:
- **Setting**: set only the fields that differ. The resolution state is cast from `int` to `byte` after the range check. The custom fields are set through a `switch` on their number, not reflection. Clearing a field writes `""`.
- **Limits**: one named definition each, in Core's `AlertUpdateLimits`.

  | Field | Limit | Source |
  |---|---|---|
  | `comment` | 2,000 | Verified live: 2,001 made `Update` throw `ArgumentOutOfRangeException` before sending |
  | `owner` | 255 | The decompiled setter. **Lab check L1** |
  | `ticketId` | 150 | Older product code. **Lab check L1** |
  | `customField1` to `customField10` | 255 | The decompiled setter. **Lab check L1** |

  L1 sets over-long values on a loaded copy of the story's own rule alert and never calls `Update`. If SCOM's limits differ, the constants follow SCOM, and the spec's FR-002 is corrected in the same change.
- **How length is counted**: in UTF-16 code units (`string.Length`), as SCOM counts them. The prototype's lab stored a 2,000-unit comment holding 489 surrogate pairs.
- **The comment** must hold at least one character that isn't whitespace. Other fields are stored exactly as sent, whitespace included.

**Rejected**: truncating over-long text (the spec refuses it).

## R5 The write, the history snapshot and the read-back

**Decision**:
- **Snapshot**: before writing, take the `Id` of every row from `alert.GetMonitoringAlertHistory()`.
- **Write**: set the fields, then `alert.Update(comment)`, with `null` when there is no comment. There is one call site, as the prototype's IL test kept it.
- **Read-back**:
  - One partial read by ID, `GetPartialMonitoringAlertReader(criteria, null, properties)`.
  - The properties are `Id`, `Name`, `Parameters`, `ResolutionState`, `Owner`, `TicketId`, `CustomField1` to `CustomField10`, `LastModified`, `LastModifiedBy`, `TimeResolved` and `ResolvedBy`. SCOM refuses a partial read without `LastModified` (story 004). `Parameters` makes `Name` the formatted name, as in stories 004, 005 and 009's partial reads, and is not returned.
- **History**:
  - Call `GetMonitoringAlertHistory()` again and keep the rows whose `Id` was not in the snapshot. With more than one, for example after another writer slipped in, return the newest by `TimeModified`.
  - With none, `historyEntry` is left out. That happens only if SCOM wrote no row, which the lab never showed.

**Rejected**:
- Trusting the local copy after `Update`, which copies back only `LastModified`.
- Finding the new row by its comment text, which fails when there is no comment.

## R6 The monitor-close confirmation and the monitor's state

**Decision**:
- **The gate**: the request asks for 255, the stored state isn't 255, `IsMonitorAlert` is true, and `confirmMonitorClose` isn't true. Then the tool writes nothing and returns `confirmationNeeded`.
- **The monitor**: `Monitoring.GetMonitor(alert.RuleId)`. `RuleId` holds the monitor's ID on a monitor's alert (story 005's research R2).
  - `displayName` is the monitor's display name, or its name when that is empty.
  - `ObjectNotFoundException` gives `monitor` with its `id` only.
- **The state**:
  - Load the alert's object with `EntityObjects.GetObject<PartialMonitoringObject>(alert.MonitoringObjectId, new ObjectQueryOptions())`.
  - Then call `GetMonitoringStates` with the one monitor, in an argument typed `IEnumerable<ManagementPackMonitor>` so that the current overload binds (story 009's compile check).
  - Map the `HealthState` through `ObjectOperations.Words`.
  - Any failure leaves `monitorState` out, and the tool still asks.
- **When**: the monitor and its state are read only when the question is about to be asked.
- **`message`**: fixed text, in two forms, with and without a known state ([contract](contracts/scom_update_alert.md#confirmation)).

**Evidence**: the alert-actions proposal's lab check ran `GetMonitoringStates` on DC01's DNS monitor on 2026-11-19 and read Warning.

## R7 Errors, and the one retry

**Decision**: the Adapter turns SDK exceptions into outcomes inside the area, so SDK types never reach the Host.

| SDK exception | Outcome |
|---|---|
| `ObjectNotFoundException` at the load or the write | Not found |
| `AlertMonitorUnhealthyException` | Refused, with the monitor-close text |
| `ConcurrentUpdateException`, the first time | Reload, then repeat the comparison, the confirmation, the snapshot and the write once |
| `ConcurrentUpdateException` on that retry | Refused, with the concurrent-change text |
| `UnauthorizedAccessMonitoringException`, which also catches the derived `UnauthorizedAccessEnterpriseManagementException` | Refused, with the permission text |
| Anything else | Not caught. The Host returns `ex.Message`, as the other tools do |

**Evidence**: the prototype's lab showed that a stale write is refused with `ConcurrentUpdateException` and stores nothing, so the retry can't write twice. The console retries once in the same way.

**Rejected**: retrying any other failure, because that write may have landed.

## R8 Input validation

**Decision**: the Host checks every input before reaching SCOM, in this order:
1. `alertId` is a GUID.
2. No value input is an empty string. The value inputs are `owner`, `ticketId` and `customField1` to `customField10`. `comment` is not one: an empty or whitespace-only comment gets step 3's whitespace error.
3. Each text is within its limit, and the comment has a character that isn't whitespace.
4. `resolutionState` is from 0 to 255.
5. Every `clear` entry names a field that can be cleared, and no field is both set and cleared.
6. At least one change is given; a comment counts.

The first failure is returned. Each error says what is allowed ([contract](contracts/scom_update_alert.md#errors)).

## R9 The listing and the description

**Decision**:
- The listing: `ReadOnly = false`, `Destructive = true`, `Idempotent = false`, `OpenWorld = false` and `UseStructuredContent = true`. The description is the fixed text in the contract.
- The parameter descriptions state the text limits. A `[Description]` must be constant text, so they repeat `AlertUpdateLimits` as literal text, as stories 006 to 009's descriptions do (plan, Complexity Tracking).

**Claude Code**:
- Claude Code asks for permission on the first use of each MCP tool.
- The harness passes `--allowedTools mcp__<server key>__scom_update_alert` (`tests/Invoke-McpTest.ps1` builds it as `mcp__${key}__$Tool`) with `--permission-prompts none`, so the tests run unattended.
- If Claude Code still refuses the write tool, that is a blocking condition (spec).

## R10 Times and identities

**Decision**:
- `LastModified`, `TimeResolved` and each history row's `TimeModified` go through `AsScomUtc`. Story 009's lab check L5 found that SCOM returns times as UTC ticks with `Kind` `Unspecified`. `TimeModifiedOffset` is not used.
- Identities are returned as SCOM wrote them, including domain and user name. The test compares them with the profile's `SCOM_USERNAME` without regard to case.

## R11 Fixture

**Decision**:
- **The object**: one `Cookdown.Lab.Fixtures.Workbench` object named `Cookdown.Lab.010.UpdateAlert`, inserted once and kept.
  - It is inserted through the fixture connector `Cookdown.Lab.Fixtures.Connector` (`3c6b9d2e-8f41-4a57-b0c2-6d1e0f7a9b13`) as one `IncrementalDiscoveryData` item, as `Add-LabFixtureObjects.ps1` inserts the shared objects.
  - It is named `Cookdown.Lab.010.*` because names under `Cookdown.Lab.Fixtures.*` are reserved for the shared objects.
- **The alerts**, raised with `tests/fixtures/lab/scripts/Send-LabFixtureEvent.ps1`:
  - `-Kind Warning`, event 9001, with a message unique to the run, for each happy run's rule alert;
  - `-Kind Unhealthy`, event 9101, for the monitor alert the development checks use;
  - `-Kind Healthy`, event 9100, at the end, so the monitor alert auto-resolves.
- **The script**: `specs/010-update-alert/tests/Set-UpdateAlertFixture.ps1`.
  - Phases:
    - `-Phase Object` inserts the object if it is missing.
    - `-Phase RuleAlert` raises a fresh rule alert and records it.
    - `-Phase MonitorAlert` raises the monitor alert and records it.
    - `-Phase End` sends event 9100.
  - It runs as account B inside `tools/scom/Invoke-ScomPowerShell.ps1`, and dot-sources `LabSetup.Common.ps1` for `Connect-LabGroup`.
  - It prints its plan and writes only with `-AllowLabWrite`, like the lab setup scripts.
  - It records each value from SCOM, not from the tool, in `tests/fixtures/local/expected-update-alert.json` ([format](../../tests/fixtures/README.md#alert-update)).
- **Lab check L4**:
  - that `Send-LabFixtureEvent.ps1` finds the story's object, since it searches `Cookdown.Lab.Fixtures.Entity` instances by display name;
  - that the pack's rule and monitor act on the object;
  - how long the first alert takes. The proposal saw 4 to 11 minutes on a new object, and story 009 saw about 24 seconds on one that already existed.
- **The absent code**: **lab check L2** reads the catalogue. The script uses 37, the prototype's code, if it is absent; otherwise the lowest code from 2 to 246 that is absent. It records the code, and the catalogue's name for 255.
- **The setting**: **lab check L3** reads the reset-on-close setting (`AlertMonitorReset`, prototype D07) before the confirmed-close development check, and expects `false` (spec stop condition).

**Rejected**:
- A new object for each run (owner, clarify round): a first alert on a new object is slow, and removing the object can fail.
- The shared `Cookdown.Lab.Fixtures.*` objects: story 009's fixture lives on `Computer01`.

## R12 Re-running earlier stories (SC-005)

**Decision**:
- **What is re-run**: every `specs/00N-*/tests/test-*.ps1` script of stories 001 and 003 to 009 (16 scripts), and `tests/Test-SaveMcpTestResult.ps1`.
- **Fixtures first**: each story's fixture is brought up as `tests/fixtures/README.md` and `tests/fixtures/lab/README.md` describe:
  - 004: the roles still qualify;
  - 005: DC01's monitor alert is open;
  - 006: `Set-MaintenanceFixture.ps1` opens the windows, and they are ended after its runs;
  - 007: the newest state change is still retained;
  - 008: both knowledge articles are present. `Set-KnowledgeFixture.ps1` runs again if a pack import removed one;
  - 009: `Set-TimelineFixture.ps1` runs its Start and Finish phases within 12 hours before the run.
- **Order**: everything runs after the build, and lab writes never overlap.
  1. This story's own runs.
  2. The read-only re-runs: 001, 003, 004, 005, 007, 008, and the harness check.
  3. Story 006 with its windows.
  4. Story 009 with its fixture.
- **Results**: each passing re-run overwrites its story's local result. A failing re-run, or a fixture that can't be brought up, blocks (spec stop condition).

## R13 Evidence carried from the proposal

The proposal `alert-tool-update-alert.md` was deleted with this plan, as the owner decided on 2026-11-19. This section holds the evidence from it that the spec, plan and research don't already state. The labels are the proposal's: *Lab* is a run recorded by the prototype against this lab, *Docs* is Microsoft Learn read on 2026-11-19, and *Console* is the prototype's decompile of console build 7.1.10226.1360.

**The console** (*Console*):
- **The properties dialog** reloads the alert first. It sets only the values on tabs the user opened, then calls `Update(comment)`. With no comment typed, it sends a localised default comment.
- **Bulk "Set resolution state" and "Close alert"** use `UpdateMonitoringAlerts(alerts, comment)`, which returns a list of per-alert failures. The console retries once after a `ConcurrentUpdateException`, and catches `ConcurrentUpdateException` and `ObjectNotFoundException` by reloading.
- **Who can edit**: the fields are editable only for Operators and above.

**PowerShell**, listed from the local module, none run:
- `Set-SCOMAlert -Alert -ResolutionState -TicketId -CustomField1..10 -Comment`, with `-Owner`, `-TfsWorkItemId`, `-TfsWorkItemOwner` and `-Connector`.
- `Resolve-SCOMAlert`, which does what `Set-SCOMAlert -ResolutionState 255` does.
- `Get-SCOMAlertHistory`.
- *Docs*: New is 0 and Closed is 255. Custom states use 2 to 254.

**Closing a monitor's alert while the monitor is unhealthy, by SCOM version** (*Docs*: [Close an alert generated by a monitor](https://learn.microsoft.com/en-us/system-center/scom/manage-alert-created-by-monitor?view=sc-om-2025)):

| Version | Behaviour |
|---|---|
| 2016 | The close succeeds. The monitor stays unhealthy and raises no new alert until someone resets it |
| 2019 | Refused, with `AlertMonitorUnhealthyException`. The web console's Alert Closure Failure dashboard lists the alert, with Reset Health for Alert |
| 2022, 2025 | Refused by default. The setting "Close alert(s) generated by monitor by resetting underlying monitor health" makes a close reset the monitor and close the alert |

- **The setting in the SDK**: the likely counterpart is `Settings.ManagementGroup.AlertResolution.AlertMonitorReset`.
  - It reads `false` in the lab.
  - A flip-and-undo run proved it is a stored value (prototype D07).
  - That it *is* the console option, and what an SDK close does when it is `true`, were never verified. The two prototype tests were written but never run.
  - The prototype's `alert-operations-sdk-usage.md` row D07 describes the setting the other way round ("whether resetting a monitor closes its alert"), which shows the mapping is unproven.
  - Learn doesn't give its default.
  - The raw `AlertMonitorReset` value is not shown to users (prototype, ratified 2026-11-15).
- **After a reset**: the alert closes by itself only when the monitor's auto-resolve setting is on.
- **Rule alerts** close freely.

**What the prototype's lab showed** (*Lab*, as an Operations Manager Administrator on SCOM 2022):
- **Writes and history**:
  - One `Update` that changed the owner and the state and added a comment wrote one history row carrying all three.
  - Every `Update` writes a row and moves `LastModified`, even with an empty comment and no change.
  - `LastModifiedBy` and the row's `ModifiedBy` are the connection identity, with a lower-case domain.
  - A 2,000-unit Chinese comment with CRLF, LF and tabs was stored exactly.
  - A repeat-count increment adds no row but moves `LastModified`.
- **Closing and reopening a rule alert**:
  - A close sets `ResolvedBy` to the identity, and `TimeResolved`, `LastModified` and `TimeResolutionStateLastModified` are equal.
  - Three closes and two reopens on one alert all worked, and its ID stayed the same.
  - A reopen (255 to 0) clears `TimeResolved` and `ResolvedBy`.
  - A comment on a closed alert adds one row and leaves the alert closed, including on a monitor's alert that SCOM auto-resolved (`ResolvedBy` `System`).
  - An owner change on a closed alert is accepted.
- **The refused close of an unhealthy monitor's alert**, two raw runs:
  - `AlertMonitorUnhealthyException`. The state stayed 0, the monitor stayed Error for the 180 seconds watched, and neither `ResolvedBy` nor `TimeResolved` was set.
  - SCOM still added its own row, with state 0, by the identity, carrying its own 60-character comment, and moved `LastModified`. The caller's comment was not stored.
  - Whether other changes sent in the same call are kept is untested.
- **Concurrency**:
  - A write from a copy loaded before another change is refused with `ConcurrentUpdateException`. The other change is kept, and the stale comment is not stored. This held for owner, state, ticket, `CustomField1` and comment-only changes, on rule and monitor alerts, including inside the window between the tool's own read and its write.
  - In bulk, `UpdateMonitoringAlerts` returned the stale alert as a failure and updated the other.
- **Fields**:
  - 2,001 comment characters made `Update` throw before sending.
  - The unknown code 37 was stored without an error.
  - `CustomField1` written as `""` reads back `""`, a field never written reads back `null`, and whitespace and apostrophes are stored exactly. Clearing the owner writes `""`.
- **Connector ownership**: setting `ConnectorId` and calling `Update` makes the alert connector-owned (`ConnectorStatus` Pending) and adds a row, and setting it to `null` releases it. This story never sets it.
- **Cost**: reading one alert and its history took 18 to 68 ms, in a lab of 35 alerts with one or two history rows each. That is not a bound. The prototype refused alerts with more than 1,000 history rows.

**The SDK alert cache**: `GetMonitoringAlert(Guid)` and `MonitoringAlert.Refresh()` go through a `MemoryCacheHandler` keyed on the alert ID. It is switched on by the HKCU value `CacheEnabled` and has a 320-minute sliding expiry. `Refresh()` also throws away unsaved local changes. The cache was off in the prototype's test process, so a stale cached read was never seen.

**Author**: SCOM records the connection's identity. The requester's name is never written into SCOM comments (prototype rule, kept).

**Side effects beyond the alert**:
- Every write moves `LastModified`, so the alert jumps to the top of anything ordered by last change.
- Notification subscriptions can fire on a change of resolution state.
- Connectors, Cookdown's Connection Center included, read and write the same fields, and the last writer wins.
- Auto-resolve in the lab: alerts in state New close after 30 days, and alerts whose source is healthy close after 7. So moving an alert out of New takes it out of the 30-day clean-up.
- A rule that fires again after its alert closed, and each new unhealthy cycle of a monitor, raise a new alert ID.
- History is permanent until the alert is groomed, about 7 days after closing in the lab.

**Prototype decisions** that this story departs from or keeps:
- **Closing a monitor's alert**: the prototype refused it. This story asks first and then lets SCOM decide (owner). Neither resets health to make a close succeed (RD19).
- **Comments**: the prototype required one at first, then made it optional, refusing over-long text and never truncating. Its rule "never post text the assistant drafted unless the operator approved that exact text" is now in the tool's description (owner).
- **Stale guard**: the prototype's writer required the caller's last-seen `LastModified`. That refuses busy alerts, so this story has no such input.
- **Connector-owned alerts**: the prototype refused them. This story treats them like any other alert (owner).

**Claude Code** (docs read 2026-11-19: mcp, headless, hooks and permissions):
- `readOnlyHint` and `idempotentHint` affect parallel calls and retries. Nothing documented ties `destructiveHint` to prompts.
- `_meta["anthropic/requiresUserInteraction"]` would force a prompt on every call and would most likely be denied in `claude -p`. MCP elicitation would be cancelled under `--permission-prompts none` unless a hook answers it.
- Both are out of scope, as the spec says.

**Sources**:
- prototype design notes (`alert-actions-research.md`).
- The prototype's `validated-operations`: C21, C22, C30, C02 and D07.
- The prototype's `src/Cookdown.Scom.Adapter/Alerts/UpdateAlert.cs`, its integration tests `OwnLabAlert.cs` and `OwnerResolutionProbeTests.cs`, specs 011 and 012, `research/decisions.md` (RD19, RD45, RD62, RD81) and `resources/lab-fixtures/README.md`.
- prototype design notes (`alert-operations-sdk-usage.md`), rows C21, C22, C30 and D07.
- Learn: `Set-SCOMAlert`; Set alert resolution states; Operations associated with user role profiles; Close an alert generated by a monitor.

## R14 Lab check outcomes

Check setter limits on an in-memory alert before sending any update. Read the configured resolution catalogue to select an absent code. Check the monitor-reset setting and confirm the fixture rule and monitor act on the intended object. Only use the designated fixture alert for the write test, then read back its fields and history. Follow the [quickstart](quickstart.md) and keep the outputs local.
