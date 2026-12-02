# Tasks — 011 List the actions for an alert

**Spec** [spec.md](spec.md) · **Plan** [plan.md](plan.md) · **Research** [research.md](research.md) · **Contracts** [tool](contracts/scom_get_alert_actions.md), [test scripts](contracts/test-scripts.md) · **Quickstart** [quickstart.md](quickstart.md)

**Where to build**: a Windows machine with:
- the SCOM 2022 Operations console, for its SDK (`SCOM_SDK_PATH`) and 64-bit Windows PowerShell 5.1;
- the .NET SDK, PowerShell 7.5 or later, and Claude Code;
- the lab reachable, and account B's profile `test-lab-mcp` in `.claude/`;
- the prototype's fixture packs, read in T001, at `prototype/resources/lab-fixtures`.

**Prerequisites**:
- This branch holds story 010's code. The build changes it in T003 and T005.
- The lab has what `tests/fixtures/lab/README.md` lists.
- `tests/fixtures/local/` is git-ignored, and a fresh checkout has none of it. T009 and T010 make the files they need.

**Time record**: write the UTC time each task starts and ends, and note lab waiting time: the pack import, the object's 15 minutes, the fixture alert, and the earlier stories' fixtures. T011 copies these into the proof.

**Order and parallel work**:
- T001 comes first. It may block the story.
- T002 needs T001. Its insert starts the object's 15 minutes, so start it early.
- T003, T004 and T008 can run side by side [P], and alongside T001 and T002.
- T005 needs T003 and T004. T006 needs T005, and T007 needs T006.
- T009 needs T002, with the object at least 15 minutes old, and T007 and T008. T010 needs T009, and T011 needs T010.
- No two lab writes run at the same time: T001's import, T002's insert, T009's alert and its L5 recalculate, and T010's fixtures for stories 006, 009 and 010.

## User Story 1 — List the actions for an alert

**Independent test**:
- `test-alert-actions-happy.ps1` and `test-alert-actions-not-found.ps1` each exit 0 in one unattended run (SC-001, SC-002).
- The three development checks give the outcomes SC-003 names.
- Every earlier story's scripts, and story 010's unconfirmed-close development check, pass again (SC-005).

- [X] T001 [US1] Write the fixture pack, import it, and run lab check L1 ([research R10](research.md#r10-fixture), [quickstart step 0](quickstart.md#step-0-the-fixture-pack-lab-write-l1)). The output is the L1 row of [research R13](research.md#r13-lab-check-outcomes).
  1. **Write `tests/fixtures/lab/management-packs/Cookdown.Lab.AlertActions.xml`**, version 1.0.0.0, from the prototype's `Cookdown.Lab.Q09.392.Recovery.xml`:
     - **Names**: every `Cookdown.Lab.Q09.392` ID becomes `Cookdown.Lab.AlertActions`. Keep Q09's three references, `System.Library` 7.5.8501.0 and `Microsoft.SystemCenter.Library` and `System.Health.Library` 7.0.8433.0.
     - **The class**: `Cookdown.Lab.AlertActions.Target`, unhosted, based on `System!System.LogicalEntity`, with the key `TargetName`.
     - **The monitor type**: Q09's two-state type, with event **9601** for Unhealthy and **9600** for Healthy.
     - **On-demand detection**, added to that type:
       - a trigger-only probe that outputs event 9605, as `Cookdown.Lab.Q32.415.OnDemand.Probe` in the prototype's `Cookdown.Lab.Q32.415.Reset.xml` does;
       - an expression filter that passes only `EventDisplayNumber` 9606;
       - one `OnDemandDetection` for Healthy, whose node is that filter over that probe. Nothing produces 9606, so an on-demand run changes nothing.
     - **The monitor** `Cookdown.Lab.AlertActions.Monitor.SdkEventHealth`, as Q09's: it alerts on Error, with auto-resolve on, Warning severity and Low priority.
     - **The diagnostic and the two recoveries**: `Diagnostic.FixedMarker`, `Recovery.ResetMarker` and `Recovery.AfterDiagnostic`, as Q09's and all disabled, with the marker events 9602, 9603 and 9604.
     - **The task** `Cookdown.Lab.AlertActions.Task.Marker`:
       - `Accessibility="Public"`, `Enabled="true"`, `Target` the class, `Timeout="60"` and `Remotable="true"`;
       - a probe action of a new pass-through probe that outputs event 9607;
       - a display name and a one-sentence description in the language pack.
     - **The header comment** says, as Q09's does, that nothing in the pack starts a process, runs a script or changes configuration, and lists the event numbers.
     - **Display strings** for every element. Save the file as UTF-8.
  2. **Plan run**: run `Install-LabFixturePacks.ps1` without `-AllowLabWrite`. It must list `Cookdown.Lab.AlertActions` as the only import. If it would import any other pack, stop: that would remove what was added to it in the lab, such as story 008's article.
  3. **Write run**: run it with `-AllowLabWrite`. If SCOM refuses the pack, record `blocked` in R13 and ask the owner (spec stop condition).
  4. **L1**: run quickstart step 0's probe on the fixture monitor's type, and expect 1 on-demand detection. If it is 0, record `blocked` (spec stop condition: the type can't be given an on-demand detection).
  5. **The lab guide**: add the pack's row to the pack table in `tests/fixtures/lab/README.md`. Change that table's lead-in, which says the packs were exported from the lab: this one is written here.

  Commit the pack, the lab README and `research.md`.

- [X] T002 [US1] Write the fixture script, insert the story's object, and run lab check L2 ([research R10](research.md#r10-fixture), [quickstart step 1](quickstart.md#step-1-the-object-and-the-alert-lab-writes-l2-to-l5)).
  1. **Write `specs/011-alert-actions/tests/Set-AlertActionsFixture.ps1`**, modelled on story 010's `Set-UpdateAlertFixture.ps1`:
     - **Parameters**: `-ManagementServer` (required), `-Phase` (`Object` or `Alert`, required) and `-AllowLabWrite`.
     - **Setup**: it dot-sources `tests/fixtures/lab/scripts/LabSetup.Common.ps1` for `Connect-LabGroup`, `Stop-Setup` and `Write-PlanOnly`. Without `-AllowLabWrite` it reads SCOM, prints what it would do, and writes nothing.
     - **The guard**: when the pack or its class isn't installed, it stops, naming `Install-LabFixturePacks.ps1`.
     - **`Object`**:
       - find the `Cookdown.Lab.AlertActions.Target` objects whose display name is `Cookdown.Lab.011.AlertActions`, and stop if there is more than one;
       - when there is none, insert one through the connector `Cookdown.Lab.Fixtures.Connector` (`3c6b9d2e-8f41-4a57-b0c2-6d1e0f7a9b13`) as one `IncrementalDiscoveryData` item, with `TargetName` and display name `Cookdown.Lab.011.AlertActions`;
       - record `objectId`, and `objectAddedAt`: the object's `TimeAdded`, read as UTC, ending in `Z`.
     - **`Alert`**, as research R10 orders it:
       - **The alert is still up**: when an open alert of `Cookdown.Lab.AlertActions.Monitor.SdkEventHealth` is on the object and the monitor is Critical, make no lab write. Say so, and record.
       - **The object is too new**: otherwise, when `TimeAdded` is less than 15 minutes ago, stop, and print at what UTC time to come back.
       - **Otherwise**, send event 9601 on the object as a `CustomMonitoringEvent`, as `Send-LabFixtureEvent.ps1` builds one. Use the publisher `Cookdown.Lab.AlertActions`, level 1, and a message holding the UTC time.
       - **The wait**: poll every 15 seconds, for up to 15 minutes, until an open alert of the monitor appears on the object with the monitor Critical. Then check for 30 seconds that its `LastModified` and `RepeatCount` hold still. If no alert appears, stop: it is the spec's blocking condition.
     - **The record**: write these, each read from SCOM, to `tests/fixtures/local/expected-alert-actions.json` ([format](../../tests/fixtures/README.md#alert-actions)), keeping the keys already in the file unless this phase records them again:
       - `alertId`;
       - `monitorName`, and `monitorState` in the console's words;
       - `diagnosticId`, and `diagnosticEnabled`, false when the declared `Enabled` is `false`;
       - `resettingRecoveryId` and `chainedRecoveryId`, and `resettingRecoveryEnabled` and `chainedRecoveryEnabled`, each false when that recovery's declared `Enabled` is `false`;
       - `taskId` and `taskName`.
     - **Scope**: the script never touches another object or alert.
  2. **Run `-Phase Object`** with `-AllowLabWrite`, then once more to see it found. That is **L2**: record it in R13 with the insert time. `-Phase Alert` can raise the alert 15 minutes after the insert (T009).
  3. **The lab guide**: add a story 011 row to the Story fixtures table in `tests/fixtures/lab/README.md`:
     - the local file `expected-alert-actions.json`, which `Set-AlertActionsFixture.ps1` makes;
     - that `-Phase Object` inserts the kept object `Cookdown.Lab.011.AlertActions` (`Cookdown.Lab.AlertActions.Target`) once, and that the script runs as account B;
     - that `-Phase Alert` raises the alert once the object is 15 minutes old, and finds it while it stays open.
  4. **Stop condition**: if the object can't be inserted, record `blocked` in R13 and ask the owner.

  Commit the script, `research.md` and the lab README. The JSON file stays local.

- [X] T003 [P] [US1] Move the shared pieces, with no change in behaviour (plan, Adapter, shared; [research R4 and R5](research.md#r4-the-monitor-the-monitor-cache-and-the-cache-dirty-flag)). Then run `dotnet build -c Release`.
  1. **`Timed<T>`**: move it from `TimelineOperations` to `src/Cookdown.Scom.Mcp.Adapter/Operations/Timed.cs`, as an `internal sealed` class. `TimelineOperations` uses it from there.
  2. **`BaseManagementGroupOperation`** gains `protected const int ConfigurationCacheSeconds = 1800;`. Its doc comment says it is the constitution's default expiry for configuration, used by the timeline's task names and the alerts area's monitor cache. Remove `TimelineOperations.TaskNameCacheSeconds`, and use the new constant in its place.
  3. **`ScomValues.MonitorKind(ManagementPackMonitor)`**: move story 008's `WorkflowOperations.MonitorTypeOf` into `src/Cookdown.Scom.Mcp.Adapter/Operations/ScomValues.cs`, unchanged. It returns `WorkflowDetail.UnitMonitorType`, `AggregateMonitorType`, `DependencyMonitorType` or null. Delete the old method, and make `WorkflowOperations` call the new one.
  4. **`src/Cookdown.Scom.Mcp.Adapter/Operations/Objects/MonitorStateRead.cs`**: an `internal static` class with `Read(PartialMonitoringObject @object, ManagementPackMonitor monitor)`, which returns `MonitoringState?`.
     - Move the call from story 010's `AskMonitorClose` into it, with its argument typed `IEnumerable<ManagementPackMonitor>` and the comment that explains why.
     - `AskMonitorClose` calls it. Its monitor read changes in T005.
  5. **Build**: 0 warnings.

- [X] T004 [P] [US1] Add the Core types in `src/Cookdown.Scom.Mcp.Core/`, as in the [contract's Types table](contracts/scom_get_alert_actions.md#types). Then run `dotnet build -c Release`.
  1. **Style**: as story 010's Core types.
     - One file per type: immutable sealed classes, constructor-set get-only properties, and XML doc comments.
     - Every member marked `?` is a constructor parameter with a `= null` default.
     - Times are `DateTime` with `Kind` `Utc`, and lists are `IReadOnlyList<T>`.
     - Reuse `ResolutionStateRef`, `AlertWorkflow`, `AlertSource`, `AlertClassRef`, `ManagementPackRef` and `UnavailablePart`.
  2. **`AlertActionLimits`**: a `public static class` with `public const int` values `DefaultLimit = 50`, `MaximumLimit = 200` and `MaximumDescriptionLength = 1000`. Each doc comment says:
     - it is the owner's value, product policy, and the one definition (spec FR-002, FR-004);
     - for the first two, the number is repeated as literal text in `scom_get_alert_actions`'s description and `limit` parameter description (plan, Complexity Tracking).
  3. **`AlertActions`**, with the constants `ConsoleRunWith = "console"` and `UpdateToolName = "scom_update_alert"`, and the other new types in the table.
  4. **`UnavailablePart`** gains `Object`, `Tasks`, `Monitor`, `MonitorType`, `State`, `Diagnostics` and `Recoveries`: `"object"`, `"tasks"`, `"monitor"`, `"monitorType"`, `"state"`, `"diagnostics"`, `"recoveries"`. Each doc comment names `scom_get_alert_actions`.
  5. **`AlertUpdateRequest`** gains:
     - `CommentField = "comment"` and `ClearField = "clear"`;
     - `ChangeInputs`: `comment`, `resolutionState`, `owner`, `ticketId`, `customField1` to `customField10`, `clear`.

     The doc comment says the list mirrors `scom_update_alert`'s change inputs in its input-table order, and that quickstart step 2 checks it.

- [X] T005 [US1] Add the monitor cache, and put story 005's and story 010's monitor reads behind it ([research R4](research.md#r4-the-monitor-the-monitor-cache-and-the-cache-dirty-flag)). Then run `dotnet build -c Release`.
  1. **`src/Cookdown.Scom.Mcp.Adapter/Operations/Alerts/MonitorFacts.cs`**: an `internal sealed`, immutable class.
     - It holds `Id`, `Name`, `DisplayName?`, `ManagementPack` (`ManagementPackRef?`), `Kind?` from `ScomValues.MonitorKind`, `AutoResolve` and `UnitMonitorTypeId?`.
     - It is built from a `ManagementPackMonitor`. `AutoResolve` is a `bool`, false when `monitor.AlertSettings` is null. The build reads no member that can be null without a null check, so a monitor with no alert settings never fails story 005's `ReadMonitor`.
     - A method `SameAs(MonitorFacts other)` returns true when `Id`, `Name`, `DisplayName`, `Kind`, `AutoResolve` and `UnitMonitorTypeId` are equal, and the two `ManagementPack` values are both null or have equal `Name`, `Sealed` and `DisplayName`. Strings use ordinal comparison. It must not compare `ManagementPackRef` by reference, which has no `Equals` override: every fresh read builds a new one, so a reference comparison would mark the cache dirty on every warm call.
  2. **In `AlertOperations`**:
     - **`LookupMonitor(Guid id)`**:
       - serves the cached `Timed<MonitorFacts>` under the key `Monitor:<id>` while `ConfigurationCacheSeconds` haven't passed;
       - otherwise calls `GetMonitor(id)`, stores the facts and returns them;
       - on `ObjectNotFoundException`, returns null and stores nothing. Other exceptions propagate.
     - **`ReadMonitorFresh(Guid id)`**: one `GetMonitor(id)`. It returns the SDK monitor and the facts to report.
       - On a miss, it stores the facts.
       - On an unexpired hit, it compares them with `SameAs` and calls `MarkCacheDirty()` when they differ. It then reports the cached facts.
       - When SCOM doesn't find the monitor and an unexpired entry exists, it calls `MarkCacheDirty()` before the exception propagates. Its callers don't fall back to the cached entry (research R4).
     - **`HasOnDemandDetection(Guid typeId)`**:
       - is cached as `Timed<bool>` under the key `MonitorType:<id>`;
       - is true when `GetUnitMonitorType(typeId).OnDemandDetectionCollection` is non-empty;
       - stores nothing when the read fails;
       - has no fresh read and no comparison, so it never marks the cache dirty (spec FR-006).
     - **The class doc comment**: the area caches immutable Core values and plain monitor facts, never SDK objects. Entries are dropped by `ClearCache()` and by expiry, not when the connection drops, which nothing detects (open gap X-G2; plan, Complexity Tracking).
  3. **Story 005's `ReadMonitor(Guid)`**: build the `AlertWorkflow` from `LookupMonitor`. Null still gives the kind and ID only.
  4. **Story 010's `AskMonitorClose`**:
     - call `ReadMonitorFresh(alert.RuleId)`;
     - take the display name from the facts, or the name when the display name is empty;
     - read the state with `MonitorStateRead.Read`, on the alert's object and the fresh monitor;
     - any failure still leaves that part out, and the tool still asks. When `ReadMonitorFresh` throws, the display name and the state are both left out, as today, even when a cache entry exists (research R4).

- [X] T006 [US1] Add `GetAlertActions` and `AlertActionReads` ([research R2 to R8](research.md#r2-the-alert-and-rule-alerts), [contract](contracts/scom_get_alert_actions.md)). Then run `dotnet build -c Release`.
  1. **`IAlertOperations.GetAlertActions(Guid alertId, int limit)`**, whose doc comment says what the contract's Adapter section says.
  2. **`src/Cookdown.Scom.Mcp.Adapter/Operations/Alerts/AlertActionReads.cs`**, an `internal static` class:
     - **`Tasks(group, object, limit)`**:
       - call `TaskConfiguration.GetTasks(object, ManagementPackTaskCriteria.Empty)`;
       - drop a task when one of its `GetCategories()` has a `Value` whose element is named `System.Library.HiddenElement`, a named constant;
       - map each task as research R3 says. The pack comes from `GetManagementPack()`, and the target class from `EntityTypes.GetClass(target.Id)`, with the ID only when that fails.
     - **`Diagnostics(group, object, monitorId, limit)` and `Recoveries(...)`**:
       - read with the criteria `Monitor = '<id in D format>'`;
       - `executeOnState` goes through `ObjectOperations.Words`;
       - `enabled` is `Enabled != ManagementPackMonitoringLevel.@false`;
       - on a recovery, `afterDiagnostic` is `ExecuteOnDiagnostic.Id`, `executeOnState` is left out when it is null, and `resetsMonitor` is `ResetMonitor`.
     - **For each list** (research R7):
       - the order;
       - the cap, with `total` counted after the filters and `truncated` true when `total` exceeds `limit`;
       - the description: left out when empty, otherwise cut at `AlertActionLimits.MaximumDescriptionLength` with the surrogate rule of `KnowledgeText.Cut`, and `descriptionCut: true` when cut.
     - **The five `consoleHint` constants**, exactly the contract's texts.
  3. **`AlertOperations.GetAlertActions`**:
     - **The alert**: call `GetAlert(alertId)`, and return null when it does.
     - **`alert` and `update`**: build both; `update.fields` is `AlertUpdateRequest.ChangeInputs`.
     - **The object**: `EntityObjects.GetObject<PartialMonitoringObject>(source.Id, new ObjectQueryOptions())`, guarded as `object`.
     - **The tasks**: guarded as `tasks`.
     - **For a monitor alert**:
       - `ReadMonitorFresh(raisedBy.Id)`, guarded as `monitor`;
       - the state from `MonitorStateRead.Read`, guarded as `state`;
       - `reset`, by research R5's rules;
       - `recalculate`, with `HasOnDemandDetection` read only for a unit monitor, guarded as `monitorType`;
       - the diagnostics and recoveries, each guarded.
     - **What is left out**: follow the contract's Unavailable parts table. Leave `unavailable` null when it is empty.

- [X] T007 [US1] Add `scom_get_alert_actions` to `src/Cookdown.Scom.Mcp.Host/Tools/AlertTools.cs`, with `AlertActionsResult`, and add it to the conversation harness's allowlist. Then run `dotnet build -c Release`, which must finish with no new warnings.
  1. **The listing, description and parameter descriptions**: exactly the [contract's](contracts/scom_get_alert_actions.md#listing) text. A comment above the method names the `AlertActionLimits` constants that the texts repeat, as story 010's does for its limits.
  2. **Validation**: `alertId` first, then `limit`, with the contract's error texts. An omitted `limit` is `AlertActionLimits.DefaultLimit`. A given one must be from 1 to `MaximumLimit`.
  3. **The outcome**: call `_connection.UseManagementGroup(c => c.Alerts.GetAlertActions(guid, limit))`. Null becomes `No alert has ID <id>.`. Handle a missing SDK and other failures as `GetAlert` does.
  4. **The conversation harness**: add `scom_get_alert_actions` to `$allowedTools` in `tests/Invoke-McpConversation.ps1`. That list holds every read-only tool and is kept by hand. Without the entry, conversation runs pass the new tool as `--disallowedTools`, and a case with `expectedTool: scom_get_alert_actions` throws. `scom_update_alert` stays off the list.
  5. **Quickstart step 2's checks**:
     - the numbers in the texts equal the constants;
     - `ChangeInputs` matches `scom_update_alert`'s parameters, apart from `alertId` and `confirmMonitorClose`;
     - `GetMonitoringStates(` appears only in `MonitorStateRead` and story 009's `TimelineStateChanges`.

- [X] T008 [P] [US1] Write `specs/011-alert-actions/tests/test-alert-actions-happy.ps1` and `test-alert-actions-not-found.ps1`, as in the [test-script contract](contracts/test-scripts.md).
  - Model them on story 010's scripts, and on story 007's not-found script.
  - The not-found script reads `objectId` from story 007's `expected-object-details.json`.
  - Results go to `specs/011-alert-actions/tests/results/`.

- [X] T009 [US1] Raise the fixture alert, prove both paths, and run the three development checks ([quickstart steps 1, 3 and 4](quickstart.md#step-3-the-two-checks)).
  1. **The alert**: once the object is at least 15 minutes old, run `-Phase Alert` with `-AllowLabWrite`.
     - Record **L3** in R13: the alert, and how long it took after its event. If no alert appears within 15 minutes, stop and record `blocked` (spec stop condition).
     - Run `-Phase Alert` again. Record **L4**: it must find the open alert, make no lab write, and record the same values.
     - Run **L5** as quickstart step 1 says: one Recalculate Health on the fixture monitor in Health Explorer, a 3-minute wait, then `-Phase Alert` again. It must find the same open alert with the monitor Critical. If the state changed or the alert closed, stop and record `blocked` (spec stop condition).
  2. **The local files** the runs need, each made as `tests/fixtures/README.md` says, when missing:
     - story 007's `expected-object-details.json`, by hand with story 007's probe;
     - story 005's `expected-alert-details.json`, by hand from DC01's open DNS monitor alert and the Party Checkout rule alert.
  3. **The two checks**: run `test-alert-actions-not-found.ps1`, then `-Phase Alert`, then `test-alert-actions-happy.ps1`, with `-Profile test-lab-mcp`.
  4. **The development checks**: run quickstart step 4's three prompts, and note each outcome against its table.
  5. **Stop conditions** (spec): `GetTasks` fails for account B, or the call takes longer than the client allows. Record `blocked` and ask the owner.

- [X] T010 [US1] Re-run every earlier story's scripts, and story 010's unconfirmed-close development check, bringing up their fixtures first, in [quickstart step 5](quickstart.md#step-5-re-run-every-earlier-story-sc-005)'s order (spec SC-005, [research R11](research.md#r11-re-running-earlier-stories-sc-005)).
  - Make each story's local file first when it is missing, as the Story fixtures table in `tests/fixtures/lab/README.md` says.
  - Run each script as its story's quickstart or `docs/` overview says.
  - Story 001's re-run records the effective identity.
  - Story 010 gets a fresh rule alert before its happy run. Its development check runs between `-Phase MonitorAlert` and `-Phase End`, and must return `confirmationNeeded` with `monitorState` Critical.
  - Each passing run overwrites its story's local result.
  - A failing re-run, or a fixture that can't be brought up, is a blocking condition: stop, record which one, and ask the owner.
  - End story 006's maintenance windows before story 009's fixture starts.

- [X] T011 [US1] Record the verdict and the overview, in `specs/011-alert-actions/proof.md` and `docs/011-alert-actions.md`.
  1. **`proof.md`**, in the shape of story 010's proof:
     - what the operator can now do, the setup, and how to run it;
     - the verdict, the client version and model, the build, the effective identity, and the SDK reads with how long the fixture call took;
     - lab checks L1 to L5;
     - both tests and the three development checks;
     - each earlier story's re-run, with the commands used, and story 010's development check;
     - the fixture, and what is unverified (spec SC-004);
     - the deviation and exceptions from the plan;
     - the secret search and the time record.
  2. **The secret search**: before the proof commit, search the tracked and untracked tree for the profile's `SCOM_PASSWORD` value with `git grep -c -F --untracked`, git-ignored files excluded. Record the hit count, never the value.
  3. **`docs/011-alert-actions.md`**: terse, as story 010's is. What the tool does, the verdict, the fewest steps to run it, its caveats, and links to the proof, spec and contracts.
  4. **The spec**: set its Status to the verdict and the date.
