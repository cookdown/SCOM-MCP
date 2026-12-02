# Research — 011 List the actions for an alert

**Reader**: the implementer of `scom_get_alert_actions`, its fixture pack and script, and the re-runs of earlier stories. Each item gives the decision, the evidence and what was rejected.
- Items marked **lab check** (L1 to L5) are confirmed during the build, in [quickstart](quickstart.md) steps 0 and 1, under account B.
- Scratch output stays local. Only the outcomes are recorded here, in [R13](#r13-lab-check-outcomes).

**Offline evidence (2026-11-19)**: reflection over the installed SCOM 2022 console SDK (assembly version 7.0.5000.0), through `tools/scom/Invoke-ScomSdkProbe.ps1`, with no connection. It confirmed every member named below:

| Type | Members | Notes |
|---|---|---|
| `ITaskConfigurationManagement` (`ManagementGroup.TaskConfiguration`) | `GetTasks(EnterpriseManagementObject, ManagementPackTaskCriteria)` | The instance overload: SCOM resolves the object's classes and their bases |
| `IMonitoringConfigurationManagement` (`ManagementGroup.Monitoring`) | `GetMonitor(Guid)`, `GetUnitMonitorType(Guid)`, `GetDiagnostics(EnterpriseManagementObject, ManagementPackDiagnosticCriteria)`, `GetRecoveries(EnterpriseManagementObject, ManagementPackRecoveryCriteria)` | None is obsolete |
| `ManagementPackTaskCriteria`, `ManagementPackDiagnosticCriteria`, `ManagementPackRecoveryCriteria` | a `string` constructor, and `Empty` from their base class | The prototype's C17 code uses `ManagementPackTaskCriteria.Empty` |
| `ManagementPackTask` | `Id`, `Name`, `DisplayName`, `Description`, `Target` (a class reference), `Enabled` (`bool`), `Timeout` (`int`, seconds), `Category` (the old `ManagementPackCategoryType`), `GetCategories()`, `GetManagementPack()` | — |
| `ManagementPackCategory` | `Value`, a reference to a `ManagementPackEnumeration` | The hidden-task test reads it (R3) |
| `ManagementPackDiagnostic` | `Monitor` (a reference), `ExecuteOnState` (`HealthState`), `Enabled` (`ManagementPackMonitoringLevel`), `Timeout`, `Description` | — |
| `ManagementPackRecovery` | as the diagnostic, with `ExecuteOnState` nullable, `ExecuteOnDiagnostic` (a reference) and `ResetMonitor` (`bool`) | — |
| `ManagementPackMonitoringLevel` | `false`, `onAdvancedMonitoring`, `onStandardMonitoring`, `onEssentialMonitoring`, `true` | R6 maps it to `enabled` |
| `ManagementPackMonitor` | `AlertSettings` (`AutoResolve` `bool`, `AlertOnState`) | Unit, aggregate and dependency monitors derive from it |
| `ManagementPackUnitMonitor`, `ManagementPackUnitMonitorType` | `TypeID` (a reference to the type); `OnDemandDetectionCollection` (`IList<ManagementPackMonitorTypeDetection>`) | R5 |
| `MonitoringState` | `Id` (`Guid?`), `HealthState`, `LastTimeModified` (`DateTime?`), `MonitorId`, `MonitoringObjectId` | R5 |

The read-only checks use the current monitor and rule alert IDs from story 005’s local fixture. Some objects have no visible tasks after hidden built-ins are removed.

The hidden category's enumeration is `System.Library.HiddenElement` (`34877357-cade-2903-e379-01ea7d43ed26`). The console's server-side criterion, `Category IS NULL OR Category <> '<that ID>'`, included tasks with no category. `Category <> '<that ID>'` alone returned none, because a task with no category fails the comparison.

**Prior validation**: the prototype's C17 ApplicableTasks, ApplicableDiagnostics and ApplicableRecoveries, C13 MonitorStatesForObjects and C06 MonitorById, proven against SCOM 2022 on 2026-11-13 and 14 as an Operations Manager administrator (spec, domain handoff). Its C17 recovery test also showed that `Monitor = '<guid>'` returns a monitor's recoveries and that an unknown monitor returns none. Use a lab identity with the required role.

## R1 Shape of the change

**Decision**: a new tool, `scom_get_alert_actions`, on the existing `AlertTools` class in the Host. It calls one new method on the alerts area: `UseManagementGroup(c => c.Alerts.GetAlertActions(id, limit))`.
- `IAlertOperations` and `AlertOperations` gain `GetAlertActions(Guid alertId, int limit)`, which returns `AlertActions`, or null when SCOM has no such alert ([contract](contracts/scom_get_alert_actions.md#types)).
- The three list reads and their mapping go in a new internal static class, `Operations/Alerts/AlertActionReads.cs`, as story 009 splits its sources out of `TimelineOperations`. `AlertOperations` keeps the order of the reads and the monitor cache (R4).
- The new Core types go in `src/Cookdown.Scom.Mcp.Core/Alerts/`, beside story 005's `AlertWorkflow`, `AlertSource`, `AlertClassRef` and `ManagementPackRef` and story 004's `ResolutionStateRef`, which are reused.
- Shared code, at the owner's request (spec, clarify round): story 010's state read and story 008's kind mapping become one definition each (R5), and story 005's alert read and story 010's monitor-close question use the monitor cache (R4).

**Rejected**:
- A new operations area for actions. The alert, its monitor and the monitor cache already belong to the alerts area.
- Reading tasks for several objects. The spec lists the alert's own object only.

## R2 The alert, and rule alerts

**Decision**:
- **The read**: story 005's `GetAlert(id)`, unchanged apart from its monitor lookup (R4). Null gives the not-found error. One partial read gives the alert's name, resolution state, object and class, and the monitor or rule that raised it.
- **The `alert` block**: `id`, `name`, `resolutionState`, `raisedBy` and `source`, taken from that `AlertDetail` in story 005's types. So `raisedBy` also carries the workflow's `managementPack`, and `source` its `path` and `computer` when SCOM has them, as `scom_get_alert` returns them. The spec's FR-003 says so.
- **Monitor or rule**: `raisedBy.kind`. A rule alert gets `update` and `tasks` only. A monitor alert also gets `reset`, `recalculate`, `diagnostics` and `recoveries`.
- **The monitor's ID** is `raisedBy.id`, which is the alert's `RuleId` (story 005's research R2).
- **The resolution state's name** comes from story 003's cached catalogue, through story 005's lookup, which already sets the alerts area's cache-dirty flag on a miss (story 010). This story adds nothing there.

**Rejected**: a separate partial alert read with fewer properties. It would be a second copy of story 005's read for a saving of a few columns.

## R3 The object and its tasks

**Decision**:
- **The object**: `EntityObjects.GetObject<PartialMonitoringObject>(source.id, new ObjectQueryOptions())`, as story 007 reads it. A `PartialMonitoringObject` is an `EnterpriseManagementObject`, so it goes straight into the instance overloads below. A failure, `ObjectNotFoundException` included, lists `object` in `unavailable` (R8).
- **The tasks**: `TaskConfiguration.GetTasks(object, ManagementPackTaskCriteria.Empty)`. SCOM includes base-class tasks and leaves out tasks of the host computer's class, as the console does (prototype C17).
- **The hidden filter**: a task is dropped when one of its `GetCategories()` has a `Value` whose enumeration is named `System.Library.HiddenElement`. That drops the three `System.Health` tasks every object has.
- **Disabled tasks** are kept, with `enabled: false` (owner).
- **Each task**:
  - `id`, `name`, `displayName` and `description`, with the description cut as in R7;
  - `managementPack` from `GetManagementPack()`, as story 005's `ManagementPackRef`;
  - `target`, the task's target class, as story 005's `AlertClassRef` with its display name. A class that can't be read gives its ID only, as story 005's `ReadClass` does;
  - `enabled` and `timeoutSeconds`.

**Evidence**: the probe above. On DC01, 25 tasks became 22, and the 22 are the Active Directory tasks the spec's SC-003 expects. On Checkout API, 3 became 0. `GetCategories()` on 25 tasks took 6 ms in all, so it adds no visible cost.

**Rejected**:
- The console's server-side criterion, `Category IS NULL OR Category <> '<hidden ID>'`. It returned the same 22 tasks, but it needs the enumeration's fixed GUID, or one more read to look it up, where the name test needs neither.
- Dropping tasks by `Accessibility`. `System.Health.GetMonitorState` is `Internal`, but the other two built-ins are not, and the console hides by category.

## R4 The monitor, the monitor cache and the cache-dirty flag

**Decision** (owner, clarify round, questions 6 and 6a):
- **What is cached**: plain values, never SDK objects, so the area's cache keeps its rule of immutable values that are safe to share between callers.
  - Per monitor ID: a `MonitorFacts` record in the Adapter, holding the monitor's ID, name, display name, `ManagementPackRef`, kind (R5), `AlertSettings?.AutoResolve`, and, for a unit monitor, its type's ID.
    - A monitor with no `<AlertSettings>`, which is optional in pack XML, gives `AutoResolve` false, because it has no alert to auto-resolve. An open alert can outlive a pack version that removed its monitor's alerting, so the facts build reads no member that can be null without a null check, and a monitor without alert settings never fails `scom_get_alert`.
    - Two facts are compared member by member, with ordinal string comparison. `ManagementPackRef` has no `Equals` override, so the pack is compared by its `Name`, `Sealed` and `DisplayName`, never by reference. A reference comparison would differ on every fresh read and mark the cache dirty on every warm call.
  - Per unit monitor type ID: whether `GetUnitMonitorType(id).OnDemandDetectionCollection` is non-empty.
- **For how long**: each entry is stamped with the time it was read and served for at most 1,800 seconds. After that it is read again and replaced, which is expiry, not staleness.
  - The value is the constitution's default for configuration. Story 009's timeline holds the same value privately for task names. This story moves it to one shared constant, `ConfigurationCacheSeconds` on `BaseManagementGroupOperation`, which both use.
  - It also moves story 009's private `Timed<T>`, a value with the time it was read, to `Operations/Timed.cs` for both to use.
- **Not cached**: a failed read, or a monitor SCOM doesn't find. The next call reads again, as the area already does for the catalogue.
- **Who uses it** (question 6a):
  - story 005's `ReadMonitor`, which builds `raisedBy` for `scom_get_alert` and for this tool's `alert` block;
  - story 010's monitor-close question, for the monitor's display name;
  - this tool's `reset` and `recalculate`.

  Story 008's `scom_get_workflow` is in the workflows area, and keeps its own uncached read.
- **The fresh read**: the state read (R5) needs SCOM's own monitor object, which the cache doesn't hold. So this tool and story 010's question read the monitor once more with `GetMonitor`.
  - On a miss, that same read fills the cache.
  - On a hit, the fresh monitor's facts are compared with the cached ones. When any differ, or when SCOM no longer finds the monitor, the call marks the alerts area's cache dirty, and doesn't refresh the cache. That is the convention story 010 set (its FR-010).
  - The call reports the cached facts, so `raisedBy` and `reset.monitor` agree within one result. A pack import can leave them old until the entry expires (spec FR-006).
  - When the fresh read fails, it returns no facts, so the parts that need it are left out. Its callers don't fall back to a cached entry.
  - The monitor type has no fresh read. Its entry is served until it expires, so a changed on-demand detection sets no flag (spec FR-006).
- **Clearing**: `ClearCache()` drops both kinds of entry and the flag. Connection recovery also clears the cache ([story 028](../../docs/028-connection-recovery.md)).

**Evidence**: the probe's second `GetMonitor` took 15 ms, and the prototype measured 7 to 20 ms after the first. On a warm cache, one call of this tool makes one monitor read where it would otherwise make two, and makes no type read. `scom_get_alert` makes none.

**Behaviour that changes in earlier stories**:
- `scom_get_alert` serves `raisedBy` from the cache, so after a pack import it can show a monitor's old names for up to 30 minutes. A rule's lookup is unchanged.
- In story 010's question, the monitor's display name comes from the cache entry that the fresh read fills or compares against. When the fresh read fails, the display name is left out, as before, even if an entry exists. So story 010's re-run (SC-005) expects what it expected before.

**Rejected**:
- Caching SCOM's monitor object, which would save the fresh read. The constitution doesn't assume cached SDK objects are thread-safe, calls can run at the same time, and the area's cache rule would have to change. It would also leave no fresh read to show when an entry is out of date.
- Refreshing an entry found out of date. The owner's convention is to mark the cache dirty and leave the refresh to a later cache story.
- A cache key that includes the object, or caching tasks, diagnostics and recoveries. Those are read for one object at a time (owner, question 6).

## R5 The state, reset and recalculate

**Decision**:
- **The state read**, one definition shared with story 010 (owner, question 5): `MonitorStateRead.Read(PartialMonitoringObject, ManagementPackMonitor)` in `Operations/Objects/`.
  - It calls `GetMonitoringStates` with an argument typed `IEnumerable<ManagementPackMonitor>`, so that the current overload binds, and returns the first row or null.
  - Story 010's monitor-close question calls it in place of its own lines.
  - Story 009's health-changes source reads many objects through its own reader, and stays as it is.
- **A stored row**: a row that is not null and whose `Id` is set. A monitor that applies but has no stored row reads `Uninitialized` with a null `Id` (prototype C13, and story 009's code).
- **`reset`**:
  - `currentState`: the row's `HealthState` through story 007's `ObjectOperations.Words`. With no row, it is Not monitored.
  - `stateLastModified`: `LastTimeModified` through `AsScomUtc`, left out when there is no stored row. The probe saw `Kind` `Unspecified`, as story 009 found for every SCOM time.
  - `available`: a stored row whose state isn't Not monitored. That is the console's rule for Reset Health and Recalculate Health.
  - `autoResolve` and `monitor` come from the cached facts (R4). `autoResolve` is the pack's own value: an override can change a monitor's auto-resolve, and overrides are not read, as for `enabled` (R12).
- **No `NoState` or `MonitorNotFound` outcome**: those were the prototype's C13 outcome names. Here, no stored row (a null row or a null `Id`, including a monitor that doesn't apply to the object) makes `available` false. A monitor SCOM no longer finds makes the fresh read throw, which lists `monitor` in `unavailable` and leaves out `reset` and `recalculate` (R8).
- **The kind**: story 008's mapping, from the monitor's SDK type to `unit`, `aggregate` or `dependency`, moves to `ScomValues.MonitorKind` (owner, question 5). Story 008's `WorkflowOperations` and this story call it. The words stay as Core's `WorkflowDetail.UnitMonitorType`, `AggregateMonitorType` and `DependencyMonitorType`.
- **`recalculate.available`**: the kind is `unit`, the type declares on-demand detection (R4), and reset is available. The type is read only for a unit monitor.

**Evidence**: the probe read a stored Warning row on DC01's DNS monitor in 40 ms, with 0 on-demand detections on its type. The prototype found that a recalculate with no on-demand detection reports `Succeeded` and changes nothing.

**Rejected**: `EntityObjects.GetStateForObjects`, which C13 used. It reads several objects at once, and here there is one object, already loaded.

## R6 Diagnostics and recoveries

**Decision**:
- **The reads**: `Monitoring.GetDiagnostics(object, criteria)` and `GetRecoveries(object, criteria)`, with `Monitor = '<monitor id>'`. They are filtered on the server, so only the alert's monitor's rows come back. A recovery chained to a diagnostic comes back in the same call.
- **Each diagnostic**:
  - `id`, `name`, `displayName`, the cut `description` and `managementPack`;
  - `executeOnState` through story 007's words, so `Error` reads Critical;
  - `enabled`: true unless the pack says `false`, so any monitoring level counts as true (owner, question 3). The pack's own value; overrides are not read.
- **Each recovery**: as a diagnostic, plus:
  - `resetsMonitor`, from `ResetMonitor`;
  - `afterDiagnostic`, the ID of `ExecuteOnDiagnostic` when it is set;
  - `executeOnState` left out when it is null, which it is on a chained recovery.

**Evidence**: the probe's criteria read returned 0 and 0 on DC01, not an error, in 53 and 56 ms. The prototype's C17 test showed that the same criteria return a monitor's recoveries. A read-only query on 2026-11-19 found only `true` and `false` on the lab's 20 diagnostics and 24 recoveries (spec, clarify round).

**Rejected**: reading every diagnostic and recovery on the object with `Empty` and filtering by monitor in memory. It returns rows for other monitors only to drop them.

## R7 Caps, order and descriptions

**Decision**:
- **`limit`**: 50 when omitted, 1 to 200 when given, applied to each of the three lists on its own. Core's `AlertActionLimits` holds the one definition of each (owner, spec FR-002).
- **Filters first**: the hidden-task filter and the monitor criteria run before the cap. `total` counts the rows left after them, and `truncated` is true when `total` exceeds `limit`. SCOM has no paging, so the cap limits what is returned, not what is read.
- **Order**: each list by display name, or by name when the display name is empty, ignoring case, then by name. Both comparisons are ordinal.
- **Descriptions**: an empty description is left out. A longer one is cut at `AlertActionLimits.MaximumDescriptionLength`, 1,000 characters (owner, question 4), with one fewer when the last kept character would be a high surrogate. A description that was cut carries `descriptionCut: true`, as story 009's `messageCut` does. Story 005's `CapContext` and story 008's `KnowledgeText.Cut` use the same surrogate rule.

**Evidence**: the lab's longest task, diagnostic or recovery description has 417 characters (spec, clarify round), so no description in the lab is cut today.

## R8 Failures and unavailable parts

**Decision**:
- **Before SCOM**: the Host checks `alertId` and `limit` first, and returns an `error` with the contract's text.
- **No alert**: `No alert has ID <id>.`, as story 005 says it.
- **Before the alert is read**: a connection failure, a missing SDK or any other failure is an `error`, as `scom_get_alert` handles it.
- **After the alert is read**: each later read is guarded. A failure adds `{ part, reason }` to `unavailable`, with SCOM's message as `reason`, and leaves out the kinds that need that read:

  | Part | Read | Left out |
  |---|---|---|
  | `object` | the alert's object | `tasks`, `reset`, `recalculate`, `diagnostics`, `recoveries` |
  | `tasks` | the task read | `tasks` |
  | `monitor` | the fresh monitor read | `reset`, `recalculate` |
  | `state` | the state read | `reset`, `recalculate` |
  | `monitorType` | the unit monitor type | `recalculate` |
  | `diagnostics` | the diagnostic read | `diagnostics` |
  | `recoveries` | the recovery read | `recoveries` |

  `alert` and `update` are always returned once the alert is read. An empty list is a list with `total` 0, never an `unavailable` part, and a read SCOM refused is never shown as an empty list.
- **MCP errors**: none. Every failure is in the result.

These part names join `UnavailablePart`'s constants. `monitorType` is new to the spec's list, because reset can still be given when only the type's read fails. The spec's FR-005 says so.

## R9 The listing, the description and the console hints

**Decision**:
- **The listing**: `ReadOnly = true`, `Idempotent = true`, `OpenWorld = false` and `UseStructuredContent = true`. The title is "List the actions for an alert", and the description is the fixed text in the contract.
- **The numbers**: the description and the `limit` parameter's description state 50 and 200. A `[Description]` must be constant text, so they repeat `AlertActionLimits` as literal text, as the descriptions of stories 006 to 010 do (plan, Complexity Tracking).
- **`runWith`**: `scom_update_alert` on `update`, and `console` on every other kind, one constant each on Core's `AlertActions`.
- **`consoleHint`**: one fixed text per kind, written by this server, as the contract gives them. Each says where in the Operations console the action is, and that this server has no tool to run it.
- **`update.fields`**: the change inputs of `scom_update_alert`, in its input table's order, from one Core list. That list is `AlertUpdateRequest.ChangeInputs`, built from story 010's field-name constants plus two new ones, `CommentField` and `ClearField`. Quickstart step 2 checks the list against the tool's parameters.

## R10 Fixture

**Decision**:
- **The pack**: `Cookdown.Lab.AlertActions` 1.0.0.0, unsealed and lab-only, in `tests/fixtures/lab/management-packs/Cookdown.Lab.AlertActions.xml` (owner, question 2). It is the prototype's `Cookdown.Lab.Q09.392.Recovery`, under this repo's names. Like Q09's, it references only `System.Library`, `Microsoft.SystemCenter.Library` and `System.Health.Library`, and nothing in it starts a process or runs a script.
  - **The class**: `Cookdown.Lab.AlertActions.Target`, unhosted, based on `System.LogicalEntity`, with the key `TargetName`.
  - **The monitor type**: SDK events on the object drive it, through `Microsoft.SystemCenter.TargetEntitySdkEventProvider`: event **9601** sets Unhealthy and **9600** sets Healthy.
  - **The monitor**: the unit monitor `Cookdown.Lab.AlertActions.Monitor.SdkEventHealth`, under availability. It alerts on Error, with auto-resolve on, Warning severity and Low priority.
  - **The diagnostic and recoveries**, all disabled, as Q09's:
    - the diagnostic `Cookdown.Lab.AlertActions.Diagnostic.FixedMarker`, on Error;
    - the recovery `Cookdown.Lab.AlertActions.Recovery.ResetMarker`, on Error, which resets the monitor;
    - the recovery `Cookdown.Lab.AlertActions.Recovery.AfterDiagnostic`, chained to the diagnostic, which doesn't reset it.

    Their marker events are 9602 to 9604.
  - **One harmless agent task**: `Cookdown.Lab.AlertActions.Task.Marker`, enabled, targeted at the class, with a 60-second timeout. It runs a pass-through probe that outputs one event data item, 9607. It has a display name and a short description. It is listed and never run.
  - **On-demand detection**: on the monitor type, for Healthy, built as the prototype's `Cookdown.Lab.Q32.415.OnDemand.MonitorType` declares it: a trigger-only probe, which here outputs 9605. One change: the detection's filter passes only event 9606, which nothing produces. So the type declares on-demand detection and `recalculate.available` is true, but an on-demand run changes nothing.
  - **The event numbers** 9600 to 9607 differ from every other Cookdown fixture's: 9001 to 9003, 9100, 9101, 9200, 9201, 9300, 9301, 9390 to 9394, 9415 to 9421, 9429, 9500, 9710 and 9900.
- **The import**: `Install-LabFixturePacks.ps1`, unchanged, imports it with the other packs. In today's lab only this pack is new, so a write run imports only this one. The lab README's pack table gains its row.
- **The object**: `Cookdown.Lab.011.AlertActions`, its key and display name. It is inserted once through the fixture connector `Cookdown.Lab.Fixtures.Connector` as one `IncrementalDiscoveryData` item, as story 010 inserts its object, and kept (owner, question 1). It is named `Cookdown.Lab.011.*` because `Cookdown.Lab.Fixtures.*` names are reserved for the shared objects.
- **The script**: `specs/011-alert-actions/tests/Set-AlertActionsFixture.ps1`, modelled on story 010's `Set-UpdateAlertFixture.ps1`.
  - It runs as account B inside `tools/scom/Invoke-ScomPowerShell.ps1`, and dot-sources `LabSetup.Common.ps1` for `Connect-LabGroup`, `Stop-Setup` and `Write-PlanOnly`.
  - It prints its plan, and writes only with `-AllowLabWrite`.
  - **`-Phase Object`**:
    - stops, naming lab setup's `Install-LabFixturePacks.ps1`, when the pack isn't installed;
    - finds the object, or inserts it;
    - records `objectId` and `objectAddedAt`, the object's `TimeAdded` as UTC.
  - **`-Phase Alert`**: finds the object first.
    - **The alert is still up**: when an open alert of the fixture monitor is on the object and the monitor is Critical, the script makes no lab write. It records the values below.
    - **The object is too new**: otherwise, when `TimeAdded` is less than 15 minutes ago, it stops and says at what time to come back (owner, question 1, from story 010's L4). `TimeAdded` arrives with `Kind` `Unspecified` and is read as UTC.
    - **Otherwise** it sends event 9601 itself, as a `CustomMonitoringEvent` on the object, the way `Send-LabFixtureEvent.ps1` sends its events.
    - **The wait**: it polls every 15 seconds, for up to 15 minutes, until an open alert of the monitor appears with the monitor Critical. It then checks for 30 seconds that the alert holds still, as story 010's script does. When none appears, it stops: that is the spec's blocking condition.
  - **What it records**, each value read from SCOM and not from the tool, in `tests/fixtures/local/expected-alert-actions.json` ([format](../../tests/fixtures/README.md#alert-actions)):
    - the alert's ID;
    - the monitor's name and its state, in the console's words;
    - the diagnostic's ID and `enabled` value;
    - the two recoveries' IDs and `enabled` values;
    - the task's ID and name.
  - There is no end phase: the alert stays open from run to run (owner, question 1).
- **Why the script sends its own events**: `Send-LabFixtureEvent.ps1` finds only `Cookdown.Lab.Fixtures.Entity` objects, and sends only that pack's event numbers. Basing this pack's class on the shared one would give the story object the shared pack's rules and monitor too.
- **Lab checks**:
  - **L1**: the pack imports, and the fixture monitor's type has one on-demand detection.
  - **L2**: the object is inserted and found.
  - **L3**: the first alert, from an event sent once the object is 15 minutes old. Note how long the alert took to appear.
  - **L4**: a second `-Phase Alert` finds the open alert and writes nothing.
  - **L5**: the on-demand detection changes nothing. Once L4 has passed, run Recalculate Health once on `Cookdown.Lab.AlertActions.Monitor.SdkEventHealth` for `Cookdown.Lab.011.AlertActions`, in the console's Health Explorer, by hand. This asks SCOM to run the detection, so it is a lab write. Wait 3 minutes, then run `-Phase Alert` again: it must find the same open alert, with the monitor still Critical, and make no lab write. If the state changed or the alert closed, the stop condition holds: record `blocked`.

**Rejected**:
- Copying Q32's on-demand detection as it is. It always lands on Healthy, so any on-demand run would close the kept alert. The kept alert is the owner's choice.
- An on-demand detection that lands on Unhealthy. If SCOM ever ran it while the monitor was healthy, it would raise an alert that no event asked for.
- A new object for each run, removed at the end, which the proposal planned (owner, question 1): each run would wait for SCOM to load a new object, and an early event is lost (story 010's L4).
- The shared `Cookdown.Lab.Fixtures.*` objects and classes, for the reason above.

## R11 Re-running earlier stories (SC-005)

**Decision**:
- **What is re-run**:
  - every `specs/0NN-*/tests/test-*.ps1` script of stories 001 and 003 to 010, 18 scripts;
  - `tests/Test-SaveMcpTestResult.ps1`;
  - story 010's development check of the unconfirmed close, because no script covers the monitor-close question that this story changes.
- **Why**: this story changes:
  - story 005's monitor lookup and story 010's monitor-close question (R4, R5);
  - story 008's kind mapping (R5);
  - story 009's timed cache entry and its expiry constant (R4);
  - and it adds members to the shared Core types `UnavailablePart` and `AlertUpdateRequest`.
- **Fixtures first**: each story's fixture is brought up as `tests/fixtures/README.md` and `tests/fixtures/lab/README.md` describe, as story 010's quickstart step 6 lists them.
  - Story 010 needs a fresh rule alert from `-Phase RuleAlert` before its happy run.
  - Its development check needs `-Phase MonitorAlert` before it, and `-Phase End` after it.
  - Its object is old, so there is no wait.
- **The local files**: they are git-ignored, and none are on the test machine today. The checkout that held them went when story 010's build finished. A fresh checkout must make each story's `tests/fixtures/local/` file first: by its script for stories 006 and 008 to 010, and by hand from SCOM for 003 to 005 and 007, as the lab README's table says.
- **Order**: everything runs after the build, and lab writes never overlap.
  1. This story's own runs.
  2. The read-only re-runs: 001, 003, 004, 005, 007, 008, and the harness check.
  3. Story 010, with its rule alert, its two scripts, then its monitor alert, the development check and `-Phase End`.
  4. Story 006, with its windows.
  5. Story 009, with its fixture.
- **Results**: each passing re-run overwrites its story's local result. A failing re-run, or a fixture that can't be brought up, is a blocking condition (spec stop condition).

## R12 Evidence carried from the proposal

The proposal `alert-tool-get-alert-actions.md` is deleted with this plan (owner, before the outline pass). still returns it. What the spec and this research don't already hold is kept here.

- **The console** (from the prototype's decompile of console build 7.1.10226.1360):
  - The Tasks pane calls `GetTasks(object, <visible-task criteria>)`, and the criteria drop one fixed hidden category (R3).
  - Health Explorer lists, for a selected state change event, the diagnostics of that monitor whose run-on state is the event's new state. It also lists the recoveries tied to the monitor and state, and those chained to a diagnostic, which it offers after that diagnostic's result. It shows past results.
  - A diagnostic or recovery always runs in the context of one state change event, through `MonitoringStateChangeEvent.SubmitDiagnostic` or `SubmitRecovery`. There is no object-level route.
  - Reset Health and Recalculate Health are enabled only when the selected monitor's stored state is not Not monitored, and the user is an Operator or above.
- **PowerShell equivalents**: `Get-SCOMTask -Instance`, `Get-SCOMDiagnostic -Monitor` and `Get-SCOMRecovery -Monitor`. They were listed, never run, in the proposal.
- **What "disabled" means**:
  - `Enabled = false` on a diagnostic, recovery or task stops only its automatic run.
  - On demand, the prototype's SDK calls ran a disabled diagnostic (to `Succeeded`), a disabled recovery and the disabled ICMP ping task. The SDK doesn't check `Enabled` when submitting.
  - Overrides can change `Enabled`, and a monitor's `AutoResolve`. The effective values need `Overrides.GetResultantOverrides`, which is out of scope.
- **Counts per object** in the prototype's lab:

  | Kind | Rows per object | Read time |
  |---|---|---|
  | Tasks | 3 to 29 | 27 to 84 ms |
  | Diagnostics | 0 to 4 | 34 to 70 ms |
  | Recoveries | 0 to 5 | 33 to 53 ms |

  The most tasks were 29, on SCOM01's health service. 7 of the group's 202 tasks were declared disabled.
- **Other observations**:
  - The first `GetMonitor` on a connection took 526 to 606 ms, and later ones 7 to 20 ms.
  - One on-demand run of a recovery with `ResetMonitor = true` did not reset health or close the alert within the 4 minutes watched.
  - A recalculate without on-demand detection reported `Succeeded`, and the state stayed put for 3 minutes.
  - `RunLocation` was null on all 202 tasks.
  - Diagnostic and recovery submits take no parameters.
  - A task's overrideable parameters carry no default values.
- **The fixture candidates**: story 005's DC01 alert has real tasks but no diagnostics or recoveries. No product alert in the lab has both. So the owner chose one full fixture alert from a copy of the Q09 pack, with a harmless task and on-demand detection added.

## R13 Lab check outcomes

Check the fixture pack, its on-demand detection, and the object’s 15-minute discovery interval. Check that repeated setup finds the same object and open Critical alert. Check the documented recalculation case separately. Follow the [quickstart](quickstart.md) and keep the outputs local.
