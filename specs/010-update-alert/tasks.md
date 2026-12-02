# Tasks — 010 Update one alert

**Spec** [spec.md](spec.md) · **Plan** [plan.md](plan.md) · **Research** [research.md](research.md) · **Contracts** [tool](contracts/scom_update_alert.md), [test scripts](contracts/test-scripts.md) · **Quickstart** [quickstart.md](quickstart.md)

**Where to build**: a Windows machine with:
- the SCOM 2022 Operations console, for its SDK (`SCOM_SDK_PATH`) and 64-bit Windows PowerShell 5.1;
- the .NET SDK, PowerShell 7.5 or later, and Claude Code;
- the lab reachable, and account B's profile `test-lab-mcp` in `.claude/`.

**Prerequisites**:
- This branch holds story 009's code. The build changes it in T004.
- The lab has what `tests/fixtures/lab/README.md` lists.

**Time record**: write the UTC time each task starts and ends, and note lab waiting time: the fixture's alerts, the development checks, and the earlier stories' fixtures. T010 copies these into the proof.

**Order and parallel work**:
- T001 comes first. It may block the story.
- T002, T003 and T007 can run side by side [P].
- T004 and T005 need T003. T005 also needs T004, for `MarkCacheDirty()`, and T002's L1 result, which can change `AlertUpdateLimits`. T006 needs T005.
- T008 needs T002, T006 and T007. T009 needs T008, and T010 needs T009.
- No two lab writes run at the same time: T002's fixture phases, T008's runs and development checks, and T009's fixtures for stories 006 and 009.

## User Story 1 — Update one alert

**Independent test**:
- `test-update-alert-happy.ps1` and `test-update-alert-unknown-state.ps1` each exit 0 in one unattended run (SC-001, SC-002).
- The two development checks give the outcomes SC-003 names.
- Every earlier story's scripts pass again (SC-005).

- [X] T001 [US1] Run lab checks L2 and L3, both read-only, before any product code ([quickstart step 0](quickstart.md#step-0-read-only-lab-checks-l2-l3)). The output is the L2 and L3 rows of [research R14](research.md#r14-lab-check-outcomes).
  1. Work inside `.\tools\scom\Invoke-ScomPowerShell.ps1`, with account B's `SCOM_USERNAME` and `SCOM_PASSWORD` set, and `-ManagementServer` set to the profile's server.
  2. **L2**: list the catalogue. Record its codes, the name for 255, and the absent code the fixture will use: 37 if it is absent, otherwise the lowest absent code from 2 to 246.
  3. **L3**: read `AlertMonitorReset`, using the prototype's D07 as the reference. Never set it. The read, confirmed by offline reflection, is `$mg.Administration.Settings.GetDefaultValue([Microsoft.EnterpriseManagement.Administration.Settings+ManagementGroup+AlertResolution]::AlertMonitorReset)` ([research R14](research.md#r14-lab-check-outcomes)). The candidate first written here used the `Configuration` namespace, which was wrong.
  4. **Stop conditions**: the catalogue read fails, or L3 reads `True`. In either case, record `blocked` in R14 and ask the owner. The confirmed-close development check needs the setting off (spec stop condition).

- [X] T002 [P] [US1] Write the fixture script, insert the story's object, raise the first rule alert, and run lab checks L4 and L1 ([research R11](research.md#r11-fixture), [quickstart steps 1 and 2](quickstart.md#step-1-the-fixture-object-and-a-rule-alert-lab-writes-l4)).
  1. **Write `specs/010-update-alert/tests/Set-UpdateAlertFixture.ps1`**, modelled on `tests/fixtures/lab/scripts/Add-LabFixtureObjects.ps1` and `Send-LabFixtureEvent.ps1`:
     - Parameters: `-ManagementServer` (required), `-Phase` (`Object`, `RuleAlert`, `MonitorAlert` or `End`, required) and `-AllowLabWrite`.
     - It dot-sources `tests/fixtures/lab/scripts/LabSetup.Common.ps1` for `Connect-LabGroup`, `Stop-Setup` and `Write-PlanOnly`.
     - Without `-AllowLabWrite` it reads SCOM, prints what it would do, and writes nothing.
     - **`Object`**: if no `Cookdown.Lab.Fixtures.Workbench` object named `Cookdown.Lab.010.UpdateAlert` exists, insert one through the connector `Cookdown.Lab.Fixtures.Connector` (`3c6b9d2e-8f41-4a57-b0c2-6d1e0f7a9b13`), as one `IncrementalDiscoveryData` item. Otherwise leave it as it is.
     - **`RuleAlert`**:
       - call `Send-LabFixtureEvent.ps1 -Object Cookdown.Lab.010.UpdateAlert -Kind Warning` with the message `Cookdown story 010 rule alert <UTC timestamp>`;
       - wait for the new open alert on the object, polling every 15 seconds for up to 15 minutes, then check for 30 seconds that its `LastModified` and `RepeatCount` hold still;
       - read the catalogue and pick the absent code as in T001;
       - write `objectId`, `ruleAlertId`, `ruleAlertRaisedAt`, `unknownResolutionState` and `closedStateName` to `tests/fixtures/local/expected-update-alert.json`, keeping `monitorAlertId` if it is already there.
     - **`MonitorAlert`**: send `-Kind Unhealthy`, wait the same way for the alert of `Cookdown.Lab.Fixtures.Monitor.SdkEventHealth` on the object, and write `monitorAlertId`.
     - **`End`**: send `-Kind Healthy`.
     - Every value it records is read from SCOM, never from the tool. The script never touches another object's alerts.
  2. **Run `-Phase Object`, then `-Phase RuleAlert`**, with `-AllowLabWrite`. Record **L4** in R14:
     - whether `Send-LabFixtureEvent.ps1` found the object;
     - whether the rule acts on it (the monitor half of L4 is recorded in T008 step 3, the first time a monitor event is sent);
     - how long the first alert took to appear after its event.
  3. **L1**:
     - Load the rule alert with `GetMonitoringAlerts` and its `Id` criteria, and on that local copy set `Owner` to 256 characters, `TicketId` to 151 and `CustomField1` to 256, one at a time, each in its own `try`/`catch`.
     - Then set each to its planned limit, and expect no exception.
     - Never call `Update`.
     - Record the outcome in R14. If a limit differs, T003 uses SCOM's value, and the spec's FR-002, `research.md` R4 and the contract's texts are corrected in the same commit.
  4. **Add a story 010 row to the Story fixtures table in `tests/fixtures/lab/README.md`**: the local file `expected-update-alert.json`, and that `Set-UpdateAlertFixture.ps1` makes it. Say there that the script inserts the kept object `Cookdown.Lab.010.UpdateAlert` (`Cookdown.Lab.Fixtures.Workbench`), and that it runs as account B.
  5. **Stop conditions**, each recorded as `blocked` in R14:
     - the object can't be inserted;
     - `Send-LabFixtureEvent.ps1` can't find it;
     - no rule alert appears within 15 minutes.

  Commit the script, `research.md` and the lab README. The JSON file stays local.

- [X] T003 [P] [US1] Add the Core types in `src/Cookdown.Scom.Mcp.Core/Alerts/`, as in the [contract's Types table](contracts/scom_update_alert.md#types). Then run `dotnet build -c Release`.
  1. **Style**: one file per type, in the style of `src/Cookdown.Scom.Mcp.Core/Objects/ObjectDetail.cs`: immutable sealed classes, constructor-set get-only properties, and XML doc comments.
     - Every member marked `?` is a constructor parameter with a `= null` default. The MCP SDK's output schema marks a parameter without one as required.
     - Times are `DateTime` with `Kind` `Utc`, and lists are `IReadOnlyList<T>`.
     - Reuse story 004's `ResolutionStateRef`.
  2. **`AlertUpdateLimits`**: a `public static class` with `public const int` values `CommentMaxLength = 2000`, `OwnerMaxLength = 255`, `TicketIdMaxLength = 150` and `CustomFieldMaxLength = 255`, or SCOM's values if T002's L1 found others. Each doc comment says:
     - it is SCOM's limit, not product policy, and the one definition (FR-002);
     - it is repeated as literal text in `scom_update_alert`'s parameter descriptions (plan, Complexity Tracking).
  3. **`AlertUpdateOutcome`**: one class holding the outcome kind and the members of that kind only, built through static factory methods (`Updated`, `ConfirmationNeeded`, `NotFound`, `Refused`). It is not a hierarchy.

- [X] T004 [US1] Add the cache-dirty flag, and set it in the earlier stories' catalogue lookups ([research R3](research.md#r3-the-resolution-state-check-the-fresh-read-and-the-cache-dirty-flag)). Then run `dotnet build -c Release`.
  1. **`IOperations`** gains `void MarkCacheDirty();`. Its doc comment says what the flag means: the cache may be out of date, but nothing has refreshed it (spec FR-010).
  2. **`BaseManagementGroupOperation`**:
     - add a `private int` flag;
     - `public bool IsCacheDirty`, read with `Volatile.Read`. Its doc comment says nothing reads it yet, a Principle V exception at the owner's request (plan, Complexity Tracking);
     - `public void MarkCacheDirty()`, set with `Interlocked.Exchange`;
     - `ClearCache()` empties the cache, then clears the flag.
  3. **Story 004's recent alerts** (`AlertOperations`): when `stateNames` lacks a row's code, call `MarkCacheDirty()`. Nothing else changes.
  4. **Story 005's `GetAlert`** (`AlertOperations`): when the loop finds no name for the code, call `MarkCacheDirty()`. Nothing else changes.
  5. **Story 009's `TimelineAlerts.Read`**:
     - add an `Action markStateNamesDirty` parameter, called when `stateNames` lacks a code;
     - `TimelineOperations` passes `Connection.Alerts.MarkCacheDirty`, because the catalogue belongs to the alerts area;
     - nothing else changes.

- [X] T005 [US1] Add `UpdateAlert` to the alerts area: `IAlertOperations.UpdateAlert(AlertUpdateRequest)` and its implementation in `AlertOperations`. It runs the spec's FR-004 steps 2 to 8 inside the callback ([research R2 to R7](research.md#r2-loading-the-alert-and-the-comparison)). Then run `dotnet build -c Release`.
  1. **The catalogue check**:
     - look the code up in `GetResolutionStates()`;
     - on a miss, call `LoadResolutionStates()` once and don't store the result;
     - call `MarkCacheDirty()` when that fresh copy holds a code the cached copy lacks;
     - return the unknown-code outcome if the code is still missing.
  2. **The load**: `GetMonitoringAlerts(new MonitoringAlertCriteria(IdEquals(id)), null)`. No row means not found, and more than one row is refused with the contract's text.
  3. **The comparison** (R2): text is compared ordinally, `null` and `""` both mean empty, and `changed` keeps the input table's order. When nothing differs and there is no comment, return the stored values with `changed: []` and write nothing.
  4. **The confirmation** (R6), only when its conditions hold:
     - the monitor comes from `Monitoring.GetMonitor(alert.RuleId)`;
     - its state on the alert's object comes from `GetMonitoringStates`, with an argument typed `IEnumerable<ManagementPackMonitor>`, mapped through `ObjectOperations.Words`;
     - any failure leaves that part out, and the tool still asks;
     - the `message` texts are constants, exactly as in the contract.
  5. **The write** (R5):
     - snapshot the history row IDs;
     - set the fields that differ, with clearing writing `""`;
     - make the one `Update(comment)` call, with `null` when there is no comment.
  6. **Errors and the retry** (R7): catch the SDK exceptions named in R7 and turn them into outcomes. On the first `ConcurrentUpdateException`, go back to the load once. Catch nothing else.
  7. **The read-back** (R5):
     - one partial read with the properties R5 lists;
     - the newest history row whose `Id` is new;
     - times through `AsScomUtc`;
     - the state's name from whichever catalogue copy the check used.
  8. **One `Update` call site**: search the solution and confirm `Update(` on a `MonitoringAlert` appears exactly once.

- [X] T006 [US1] Add `scom_update_alert` to `src/Cookdown.Scom.Mcp.Host/Tools/AlertTools.cs`, with `UpdateAlertResult`. Then run `dotnet build -c Release`, which must finish with no new warnings.
  1. **The listing, description and parameter descriptions**: exactly the [contract's](contracts/scom_update_alert.md#listing) text.
  2. **Validation**: in [research R8](research.md#r8-input-validation)'s order, before reaching SCOM, with the contract's error texts.
  3. **The outcome**:
     - build an `AlertUpdateRequest`;
     - call `_connection.UseManagementGroup(c => c.Alerts.UpdateAlert(request))`;
     - turn the outcome into the result: not found becomes `No alert has ID <id>.`;
     - handle a missing SDK and other failures as `GetAlert` does.
  4. **The limits**: check that each number in the parameter descriptions equals its `AlertUpdateLimits` constant ([quickstart step 3](quickstart.md#step-3-build)).

- [X] T007 [P] [US1] Write `specs/010-update-alert/tests/test-update-alert-happy.ps1` and `test-update-alert-unknown-state.ps1`, as in the [test-script contract](contracts/test-scripts.md).
  - Model them on story 009's scripts.
  - Read `SCOM_USERNAME` from the profile as story 001's `test-connection-happy.ps1` does.
  - Results go to `specs/010-update-alert/tests/results/`.

- [X] T008 [US1] Prove both paths, and run the two development checks ([quickstart steps 4 and 5](quickstart.md#step-4-the-two-checks)).
  1. Run `test-update-alert-unknown-state.ps1`, then `test-update-alert-happy.ps1`, with `-Profile test-lab-mcp`. Just before and just after the unknown-state run, read the rule alert's `LastModified`, `ResolutionState` and history row IDs with `Get-SCOMAlert` and `Get-SCOMAlertHistory` inside `Invoke-ScomPowerShell.ps1`. All three must be unchanged; the proof records both reads, as the evidence for "nothing written" (spec Goal). Before any further happy run, run T002's `-Phase RuleAlert` again for a fresh rule alert.
  2. Record **L5** in R14: account B updated the alert, and Claude Code ran the write tool unattended. If Claude Code refuses it, or SCOM denies account B, stop and record `blocked` (spec stop condition).
  3. **The development checks**:
     - read L3 again;
     - run `-Phase MonitorAlert`, and record the monitor half of **L4** in R14. If no monitor alert appears, stop and record `blocked` (spec stop condition: the lab can't produce both fixture alerts);
     - run the unconfirmed close, then the confirmed close, with the quickstart's prompts;
     - run `-Phase End`.

     Note each outcome for the proof. If SCOM accepts the confirmed close, stop and record `blocked` (spec stop condition).

- [X] T009 [US1] Re-run every earlier story's scripts, bringing up their fixtures first, in [quickstart step 6](quickstart.md#step-6-re-run-every-earlier-story-sc-005)'s order (spec SC-005, [research R12](research.md#r12-re-running-earlier-stories-sc-005)).
  - Run each script as its story's quickstart or `docs/` overview says.
  - Story 001's re-run records the effective identity.
  - Each passing run overwrites its story's local result.
  - A failing re-run, or a fixture that can't be brought up, is a blocking condition: stop, record which one, and ask the owner.
  - End story 006's maintenance windows before story 009's fixture starts.

- [X] T010 [US1] Record the verdict and the overview, in `specs/010-update-alert/proof.md` and `docs/010-update-alert.md`.
  1. **`proof.md`**, in the shape of story 009's proof:
     - what the operator can now do, the setup, and how to run it;
     - the verdict, the client version and model, the build, the effective identity, the SDK calls, and lab checks L1 to L5;
     - both tests and the development checks;
     - each earlier story's re-run, with the commands used;
     - the fixture, and what is unverified (spec SC-004);
     - the deviation and exceptions from the plan;
     - the secret search and the time record.
  2. **The secret search**: before the proof commit, search the tracked and untracked tree, git-ignored files excluded, for the profile's `SCOM_PASSWORD` value with `git grep -c -F --untracked`. Record the hit count, never the value.
  3. **`docs/010-update-alert.md`**: terse, as stories 008 and 009's are: what the tool does, the verdict, the fewest steps to run it, and links to the proof, spec and contracts.
  4. **The spec**: set its Status to the verdict and the date.
