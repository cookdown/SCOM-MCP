# Tasks — 009 What happened to this object

**Spec** [spec.md](spec.md) · **Plan** [plan.md](plan.md) · **Research** [research.md](research.md) · **Contracts** [tool](contracts/scom_get_timeline.md), [test scripts](contracts/test-scripts.md) · **Run guide** [quickstart.md](quickstart.md)

**Where to build**: a Windows machine with:
- the SCOM 2022 Operations console installed, for the SDK. On the planning machine its `SDK Binaries` folder is `C:\Program Files\Microsoft System Center\Operations Manager\Console\SDK Binaries`;
- 64-bit Windows PowerShell 5.1, for the SDK probe and the fixture script;
- network access to the lab management group, and the console or the Operations Manager PowerShell module, for the owner's fixture actions;
- PowerShell 7.5 or later, the .NET SDK, and Claude Code signed in.

Before starting, confirm two git-ignored files exist. `.worktreeinclude` copies them into a new worktree. If either is missing, stop and ask the owner.
- `.claude/scom-test-lab-mcp.json`: the lab account B profile.
- Prepare `tests/fixtures/local/expected-alert-details.json` from current SCOM alerts using the [alert details fixture guide](../../tests/fixtures/README.md#alert-details). The not-found check uses `monitorAlert.id` as an object ID.

**Prerequisites**:
- This branch carries constitution 1.5.0, which allows the state cache.
- `dotnet build -c Release` passes before T003.
- Story 008 is proved and merged, so `Workflows` is already in `ManagementGroupConnection`. T005 adds `Timeline` beside it.

**Time record**: write the UTC time when each task starts and ends. Note lab waiting time: the probe, the owner's fixture actions, the fixture script and the Claude Code runs. T009 copies these into the proof, with the story's wall-clock elapsed time and active time where known (constitution, development workflow).

**Order and parallel work**:
- T001 comes first. It may block the story, or switch the task reader to its fallback.
- Then T002, T003 and T007 can run side by side [P]:
  - T002 is the fixture script and the first fixture, with the owner's lab actions.
  - T003 is the Core types.
  - T007 is the test scripts, which need only the contracts and the fixture guide.
- T004 needs T001, T002 and T003: T002's L4 result can change the maintenance filter in T004 step 6. T005 needs T004, and T006 needs T005.
- T008 needs T002, T006 and T007, and a fixture made within 12 hours.
- T009 comes last.

There is one user story, so the whole list is the minimum shippable scope.

## User Story 1 — What happened to this object

**Independent test**:
- `test-object-timeline-happy.ps1`: one call with the fixture alert's ID and no other input returns:
  - a 24-hour window ending at the call;
  - the recorded target and first-added date;
  - all six recorded fixture entries at their recorded times, newest first;
  - no source `failed` or `timedOut`.
- `test-object-timeline-not-found.ps1` gets `No object has ID <alert ID>.` for story 005's alert ID passed as `objectId`.

- [X] T001 [US1] Run lab checks L2 and L3 before any product code. The output is the L2 and L3 rows of `specs/009-object-timeline/research.md` R16. Follow [quickstart step 0](quickstart.md#step-0-lab-checks-before-any-code-l2-l3):
  1. In a 64-bit Windows PowerShell 5.1 session, set account B's `SCOM_USERNAME` and `SCOM_PASSWORD` from the lab profile, and set `SCOM_SDK_PATH`, or work inside `.\tools\scom\Invoke-ScomPowerShell.ps1`. Put AGENT01's Windows Computer GUID into the probe; the owner gives it, or read it from the console. Run the quickstart probe from the repository root with `-ManagementServer` set to the server named in the profile.
  2. **Stop conditions**. Each of these is a blocking condition: stop and record `blocked` in R16.
     - The object-set read fails.
     - The alert read or the event read throws, which means SCOM refused its criteria.
  3. **Task fallback**: if only the task read fails, do not stop.
     - Re-run that part of the probe with `$group.TaskRuntime.GetTaskResults(<criteria>)`, the one-argument overload, on the criteria `(TargetObjectId = '<id>' OR TargetObjectId = '<id>' ...) AND TimeScheduled >= '<from>' AND TimeScheduled <= '<to>'`, with at most 100 IDs from the hosting set per criteria.
     - If that works, record "task reader: fallback" in R16. T004's task reader then uses it. If it fails too, it is a blocking condition.
  4. Replace R16's `—` for **L2** with both set sizes and times.
  5. Replace R16's `—` for **L3** with each read's rows, rows in the hosting set, time, and the returned `Kind` of the first `TimeGenerated` and `TimeScheduled`. The `Kind` values are also evidence for L5. If the event read stopped at 2,000 rows, say so: T002's L1 then needs a quieter target (quickstart step 1).

  Keep scratch scripts and output local. Commit only `research.md`.

- [X] T002 [P] [US1] Write the read-only fixture script, make the first fixture with the owner, and record lab checks L1, L4 and L5 ([research R15](research.md#r15-fixture)). The outputs are:
  - `specs/009-object-timeline/tests/Get-TimelineFixture.ps1`;
  - `tests/fixtures/local/expected-object-timeline.json`, which stays local;
  - the L1, L4 and L5 rows of R16.

  1. **Shape**: model it on `specs/008-workflow-details/tests/Set-KnowledgeFixture.ps1`, but read-only:
     - Comment-based help saying it only reads SCOM. It records the fixture the owner made by hand in [quickstart step 1](quickstart.md#step-1-make-and-record-the-fixture-lab-writes-l1-l4-l5), after each new fixture, and is never run by a build or a test script. The step 1 command is its example.
     - `#Requires -Version 5.1`, and `$ErrorActionPreference = 'Stop'`.
     - Mandatory parameters `[string] $ManagementServer`, `[guid] $AlertId`, `[guid] $TaskBatchId`, `[int] $EventNumber`, `[string] $EventPublisher` and `[DateTime] $Since`. `$Since` is UTC. Convert it with `.ToUniversalTime()` only when its `Kind` is `Local`.
     - A `Stop-Fixture` function that prints `FAIL <reason>` and exits 1.
     - It connects as `Set-KnowledgeFixture.ps1` does. It calls only reading members: no start, stop, run, insert or update.
  2. **Alert**: `$alert = $group.OperationalData.GetMonitoringAlert($AlertId)`. Stop if it is missing or was raised before `$Since`. The target ID is `$alert.MonitoringObjectId`.
  3. **Target and set**:
     - Load the target as a `PartialMonitoringObject` through the generic `GetObject` by reflection, as [story 007's quickstart probe](../007-object-details/quickstart.md#step-0-record-the-fixture-and-run-the-lab-checks-before-any-code) does. `firstAdded` is its `TimeAdded`.
     - Build the hosting set exactly as the probe does: the recursive hosting read, then the reachability walk. Add the target itself.
  4. **healthChange**:
     - `$entityState = @($group.Monitoring.GetMonitors([Microsoft.EnterpriseManagement.Configuration.ManagementPackMonitorCriteria]::new("Name = 'System.Health.EntityState'")))[0]`. Take `Monitoring` by the declared-property reflection that story 008's quickstart probe uses.
     - Then `$state = @($target.GetMonitoringStates([Microsoft.EnterpriseManagement.Configuration.ManagementPackMonitor[]]@($entityState)))[0]`, and `$state.GetStateChangeEvents()`.
     - Take the change with the newest `TimeGenerated` at or after `$Since`. Record its time and its `NewHealthState` in the console's words: 0 `Not monitored`, 1 `Healthy`, 2 `Warning`, 3 `Critical`. Stop if there is none.
  5. **Maintenance, and L4**:
     - Take the target's own `GetMaintenanceWindowHistory()` row with `Comments` equal to `Cookdown story 009 fixture`, `StartTime` at or after `$Since`, and a non-null `EndTime`. Stop if there is none.
     - Stop with "ended by hand; L4 needs it to reach its scheduled end" if `EndTime` is earlier than `ScheduledEndTime`.
     - Record `maintenanceStarted` at `StartTime` and `maintenanceEnded` at `EndTime`, with `objectId` the target.
     - Print `L4: MaintenanceModeLastModified=<value> ScheduledEndTime=<value> EndTime=<value>`, using the target object's current `MaintenanceModeLastModified`.
  6. **taskRun**: `@($group.TaskRuntime.GetTaskResultsByBatchId($TaskBatchId))`. Take the row whose `TargetObjectId` is in the set, and record `TimeScheduled` and the target. Stop if there is none.
  7. **event**:
     - Criteria: `[Microsoft.EnterpriseManagement.Monitoring.MonitoringEventCriteria]::new("TimeGenerated >= '<Since as yyyy-MM-ddTHH:mm:ss>' AND Number = <n> AND PublisherName = '<publisher>'")`, with each `'` in the publisher doubled.
     - Read with `$group.OperationalData.GetMonitoringEventReader($targetId, $criteria, [Microsoft.EnterpriseManagement.Common.TraversalDepth]::Recursive)`.
     - Keep rows whose `MonitoringObjectId` is in the set. Record the one with the newest `TimeGenerated`: its time, object, `Number` and `PublisherName`. Stop if there is none.
  8. **L5**: print each recorded time with its returned `Kind`, beside `$Since`.
  9. **Write** `tests/fixtures/local/expected-object-timeline.json` in the [Object timeline format](../../tests/fixtures/README.md#object-timeline):
     - `notFoundAlertId` is `monitorAlert.id` from `expected-alert-details.json`. Stop if it is missing.
     - Format every time with `[DateTime]::SpecifyKind($t, 'Utc').ToString("yyyy-MM-dd'T'HH:mm:ss.FFFFFFF'Z'", [Globalization.CultureInfo]::InvariantCulture)`. This forces the kind without moving the ticks, as `ScomValues.AsScomUtc` does.
     - Use `ConvertTo-Json -Depth 4` and UTF-8, creating the directory if needed. Print each recorded value, then `PASS`.
  10. **Run**: the owner follows quickstart step 1.
      - **L1**: pick the route and record it in R16. If T001's event read stopped at 2,000 rows, the target's own probe event read must stop short of 2,000.
      - Note `fixtureMadeAt`, do the maintenance, the task run, the alert and the event, then run this script: `.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\009-object-timeline\tests\Get-TimelineFixture.ps1 -ManagementServer <server> -AlertId <guid> -TaskBatchId <guid> -EventNumber <n> -EventPublisher '<publisher>' -Since '<fixtureMadeAt>' }`, with account B's credentials set.
      - Record **L4** and **L5** in R16.
      - If L4 shows the stamp did not reach `ScheduledEndTime`, change R8's filter in `research.md` to "the stamp is not null", and T004 uses that filter.
      - If no route puts all five entries on the alert's object or objects it hosts, with the target's probe event read stopping short of 2,000 rows, stop and record `blocked`.

  Commit the script and `research.md`. The JSON file stays local.

- [X] T003 [P] [US1] Add the Core types in `src/Cookdown.Scom.Mcp.Core/Timeline/`, and make two earlier members `internal`, as in the [tool contract's Types table](contracts/scom_get_timeline.md#types). Then run `dotnet build -c Release`.
  1. **Style**: one file per type, in the style of `src/Cookdown.Scom.Mcp.Core/Objects/ObjectDetail.cs`: immutable sealed classes, constructor-set get-only properties, and XML doc comments.
     - **Every member marked `?` is a constructor parameter with a `= null` default.** The MCP SDK's output schema marks a parameter without a default as required.
     - Required constructor parameters come first and optional ones last, each group in the table's order.
     - Lists are `IReadOnlyList<T>`. Times are `DateTime` with `Kind` `Utc`.
  2. `TimelineLimits.cs`: `public static class TimelineLimits` with these `public const int` values: `DefaultHours = 24`, `MinimumHours = 1`, `MaximumHours = 168`, `DefaultLimit = 50`, `MaximumLimit = 200`, `MaximumMessageLength = 1000`, `EventScanCap = 2000`, `MaximumObjects = 500`, `SourceTimeLimitSeconds = 30` and `CacheSeconds = 600`. Each doc comment says:
     - it is the owner's value, product policy, and the one definition;
     - the spec requirement it comes from (FR-003, FR-006, FR-007 or FR-008);
     - the number also appears as literal text in `scom_get_timeline`'s description in `TimelineTools.cs`, and the two must be kept equal.
  3. `TimelineRequest.cs`: `TimelineRequest(Guid? alertId, Guid? objectId, int hours, string children, IReadOnlyList<string> sources, int limit, DateTime nowUtc)`. It is a plain carrier: the Host validates.
  4. `TimelineLookup.cs`: `TimelineLookup(TimelineResult? timeline = null, string? notFound = null)`. Its doc comment says exactly one is set.
  5. `TimelineResult.cs`, `TimelineTarget.cs`, `TimelineObject.cs`, `TimelineWindow.cs` and `TimelineSourceSummary.cs`, with members exactly as the table lists them.
     - `TimelineTarget` declares `public const string Hosting = "hosting"`, `Containment = "containment"` and `None = "none"`.
     - `TimelineSourceSummary` declares the five status constants and the five source-name constants. It also declares `public static readonly IReadOnlyList<string> AllSources`, holding the source names in the order `alerts`, `events`, `stateChanges`, `maintenance`, `tasks`. The Host uses it for the default and for validation.
  6. `TimelineEntry.cs`: the constructor takes `DateTime time, string source, string kind`, then every other member in the table's order, each optional with `= null`. They are:
     - `ObjectRef? @object`, `IReadOnlyList<ObjectRef>? objects`;
     - `Guid? alertId`, `string? name`, `string? severity`, `string? priority`, `ResolutionStateRef? resolutionState`;
     - `int? number`, `string? publisher`, `string? level`, `string? message`, `bool? messageCut`, `DateTime? timeStored`;
     - `string? oldState`, `string? newState`;
     - `string? reason`, `string? comments`, `string? user`, `DateTime? start`, `DateTime? scheduledEnd`;
     - `string? taskName`, `string? status`, `string? submittedBy`, `DateTime? started`, `DateTime? finished`.

     The property for `@object` is `Object`. It also declares the eight kind constants: `AlertRaised = "alertRaised"`, `AlertResolved`, `Event`, `HealthChange`, `MaintenanceStarted`, `MaintenanceEnded`, `MaintenanceOngoing` and `TaskRun`. `ObjectRef` is story 007's (`Cookdown.Scom.Mcp.Core.Objects`), and `ResolutionStateRef` is story 004's (`Cookdown.Scom.Mcp.Core.Alerts`).
  7. **Visibility** ([research R1](research.md#r1-shape-of-the-change)):
     - In `src/Cookdown.Scom.Mcp.Adapter/Operations/Objects/ObjectOperations.cs`, change `private static string Words(HealthState value)` to `internal static`.
     - In `src/Cookdown.Scom.Mcp.Adapter/Operations/Alerts/AlertOperations.cs`, change `private static string NameOf(Type enumType, object value)` to `internal static`.
     - Change nothing else in either file.

  T003 to T006 are committed together as one code commit.

- [X] T004 [US1] Add the object-set read, the five source readers and the selection, as `internal static` classes in `src/Cookdown.Scom.Mcp.Adapter/Operations/Timeline/` ([research R4 to R9 and R12](research.md#r4-the-object-set)). Each file has `using static Cookdown.Scom.Mcp.Adapter.Operations.ScomValues;`. Every time read from SCOM goes through `AsScomUtc` ([R13](research.md#r13-time-rules)).
  1. **Shared types**, in `TimelineTypes.cs` as internal classes:
     - `TimelineObjectInfo(Guid Id, string DisplayName, DateTime? StateLastModified, bool InMaintenanceMode, DateTime? MaintenanceModeLastModified)`: one object of the set, as plain values.
     - `TimelineSet(IReadOnlyList<TimelineObjectInfo> Objects, bool Cut, bool ReadAsGroup)`, with a `HashSet<Guid>` of the IDs.
     - `TimelineSpan(DateTime From, DateTime To, DateTime Anchor, string Lower, string Upper)`. `Lower` and `Upper` are the whole-second criteria literals: `From` rounded down and `To` rounded up to the second, formatted as `yyyy'-'MM'-'dd'T'HH':'mm':'ss` with `CultureInfo.InvariantCulture`. The two rounding helpers repeat `AlertOperations.FloorToWholeSecond` and `CeilingToWholeSecond`.
     - `TimelineCandidate(TimelineEntry Entry, string Id)`.
     - `TimelineRead(IReadOnlyList<TimelineCandidate> Candidates, int? Total, bool Complete, string? CutReason)`.
  2. **`TimelineObjectSet.Read(ManagementGroup group, PartialMonitoringObject target, string children, bool isGroup)`** ([R4](research.md#r4-the-object-set)):
     - When `children` is `none`, or `isGroup` is true, the set is the target alone.
     - Otherwise:
       - Get the relationship class with `group.EntityTypes.GetRelationshipClass(SystemRelationship.Hosting)` or `(SystemRelationship.Containment)`.
       - Read `group.EntityObjects.GetRelationshipObjectsWhereSource<PartialMonitoringObject>(target.Id, relationship, DerivedClassTraversalDepth.Recursive, TraversalDepth.Recursive, new ObjectQueryOptions())` and drop `IsDeleted` rows.
       - Walk breadth-first from the target, recording depth: an edge whose `SourceObject.Id` is reached adds its `TargetObject`. An object already reached is not added again.
       - Order the reached objects by depth, then `DisplayName` (`StringComparer.OrdinalIgnoreCase`), then ID. Put the target first and keep `TimelineLimits.MaximumObjects` in all. `Cut` is true when more were reached.
     - Each `TimelineObjectInfo` comes from the `PartialMonitoringObject` in hand: `DisplayName ?? ""`, `StateLastModified` and `MaintenanceModeLastModified` through `AsScomUtc` when not null, and `InMaintenanceMode`.
  3. **`TimelineAlerts.Read(ManagementGroup group, Guid targetId, TraversalDepth depth, TimelineSet set, TimelineSpan span, IReadOnlyDictionary<int, string> stateNames, CancellationToken token)`** ([R5](research.md#r5-alerts-events-and-task-runs-one-recursive-read-each)):
     - Criteria text: `(TimeRaised >= '<Lower>' AND TimeRaised <= '<Upper>') OR (TimeResolved >= '<Lower>' AND TimeResolved <= '<Upper>')`.
     - Read it with `group.OperationalData.GetPartialMonitoringAlertReader(targetId, new MonitoringAlertCriteria(text), depth, null, properties)`, where the properties are `Id`, `Name`, `Parameters`, `Severity`, `Priority`, `ResolutionState`, `TimeRaised`, `TimeResolved`, `MonitoringObjectId`, `MonitoringObjectDisplayName` and `LastModified`. Story 004's comment explains why `Parameters` and `LastModified` are there.
     - Set `BufferSize = 250`. Check `token` before each `Read()`, and dispose the reader.
     - Keep rows whose `MonitoringObjectId` is in the set. A row gives:
       - an `alertRaised` entry at `TimeRaised` when that is in `[From, To]`;
       - an `alertResolved` entry at `TimeResolved` when the row holds a `DateTime` there and it is in `[From, To]`.
     - Fields:
       - `alertId` and `name`;
       - `severity` from `AlertOperations.NameOf(typeof(ManagementPackAlertSeverity), …)` and `priority` from `NameOf(typeof(ManagementPackWorkflowPriority), …)`;
       - `resolutionState` as `new ResolutionStateRef(code, stateNames.TryGetValue(code, out var n) ? n : null)`;
       - `object` as `new ObjectRef(objectId, displayName ?? "")`.
     - Candidate IDs are `<alert id>:raised` and `<alert id>:resolved`. `Total` is the number of candidates, and `Complete` is true.
  4. **`TimelineEvents.Read(group, targetId, depth, set, span, token)`** ([R6](research.md#r6-events)):
     - Criteria text: `TimeGenerated >= '<Lower>' AND TimeGenerated <= '<Upper>'`.
     - Read it with `group.OperationalData.GetMonitoringEventReader(targetId, new MonitoringEventCriteria(text), depth)`, with `BufferSize = 250`.
     - Count every row read. Stop when the count reaches `TimelineLimits.EventScanCap`, then call `Read()` once more: `Complete` is false only if it returns true. Check `token` before each `Read()`, and dispose the reader.
     - Keep rows whose `MonitoringObjectId` is in the set and whose `TimeGenerated` is in `[From, To]`. Each gives an `event` entry at `TimeGenerated` with:
       - `timeStored` from `TimeAdded`, `number`, `publisher` from `PublisherName`, and `level` from `NullIfEmpty(Level)`;
       - `message`: `Description ?? ""` cut to `TimelineLimits.MaximumMessageLength` characters, one fewer when the last kept character is a high surrogate, as story 005's `CapContext` does. `messageCut` is true when it was cut.
       - `object` as `new ObjectRef(MonitoringObjectId, MonitoringObjectDisplayName ?? "")`.
     - The candidate ID is the event `Id`.
     - `Total` is the number of candidates when `Complete`, otherwise null. When not complete, `CutReason` is `"The event scan reached its cap of " + EventScanCap.ToString("N0", CultureInfo.InvariantCulture) + " events, so the total is unknown and the entries may not be the nearest. Ask for a narrower window."`.
  5. **`TimelineStateChanges.Read(group, set, span, token)`** ([R7](research.md#r7-health-changes)):
     - Candidate objects are those in the set whose `StateLastModified` is at or after `From`. With none, return no candidates, `Total` 0 and `Complete`, with no further read.
     - The top monitor: `group.Monitoring.GetMonitors(new ManagementPackMonitorCriteria("Name = 'System.Health.EntityState'"))`. Exactly one is expected; otherwise throw `InvalidOperationException`.
     - Load the candidates with `group.EntityObjects.GetObjectReader<PartialMonitoringObject>(ids, ObjectQueryOptions.Default)`.
     - For each object, check `token` first. Then `obj.GetMonitoringStates(monitors)`, where `monitors` is declared once as `IEnumerable<ManagementPackMonitor> monitors = new[] { entityState };`. Do not pass the array itself: it binds to the `[Obsolete]` `ICollection<ManagementPackMonitor>` overload, and the build fails with CS0618. A missing state or a state whose `Id` is null gives nothing. Otherwise call `GetStateChangeEvents()`, and keep events whose `TimeGenerated` is in `[From, To]`.
     - Each kept event gives `healthChange` at `TimeGenerated`, with `oldState` and `newState` from `ObjectOperations.Words` and `object` as `new ObjectRef(obj.Id, obj.DisplayName ?? "")`. The candidate ID is the event `Id`. The read is complete.
  6. **`TimelineMaintenance.Read(group, set, span, token)`** ([R8](research.md#r8-maintenance)):
     - Candidate objects are those in the set that are in maintenance or whose `MaintenanceModeLastModified` is at or after `From`. If T002 changed R8's filter to "not null", use that instead. With none, return as R7 does. Batch-load them as R7 does.
     - For each object, check `token`, then read `obj.GetMaintenanceWindowHistory()` between `#pragma warning disable CS0618` and `#pragma warning restore CS0618`, with the comment `// C23: the SDK's only maintenance history read is [Obsolete].`
     - Map each window: `start = AsScomUtc(StartTime)`, and `end = AsScomUtc(EndTime)` when it has a value. Drop a window whose end is before its start. Keep a window when `start <= To` and the end is null or `end >= From`.
     - Group kept windows across objects by `(start, end, Comments ?? "")`. The first window of each group gives the fields:
       - `reason = Reason.ToString()`;
       - `comments = NullIfEmpty(Comments)`;
       - `user = User ?? ""`;
       - `start`;
       - `scheduledEnd = AsScomUtc(ScheduledEndTime)`.
     - The group's objects are ordered by display name (`OrdinalIgnoreCase`), then ID. One object goes in `object`, several in `objects`.
     - Each group gives up to three entries:
       - `maintenanceStarted` at `start` when that is in `[From, To]`;
       - `maintenanceEnded` at `end` when that is not null and in `[From, To]`;
       - `maintenanceOngoing` at `From` when `start < From` and the end is null or after `From`.
     - Candidate IDs are `<first object id>:<start ticks>:<kind>`. The read is complete.
  7. **`TimelineTasks.Read(group, targetId, depth, set, span, taskNames, token)`** ([R9](research.md#r9-task-runs)):
     - First, in `src/Cookdown.Scom.Mcp.Adapter/Cookdown.Scom.Mcp.Adapter.csproj`, add a third SDK reference beside the Core and OperationsManager ones, in the same form: `<Reference Include="Microsoft.EnterpriseManagement.Runtime">` with `<HintPath>$(ScomSdkPath)\Microsoft.EnterpriseManagement.Runtime.dll</HintPath>` and `<Private>false</Private>`. `group.TaskRuntime` is `Microsoft.EnterpriseManagement.Runtime.ITaskRuntimeManagement`, which lives in that assembly, so the build fails without it. `ScomSdkResolver` and the Host's `AssertNoScomSdkInOutput` already match every `Microsoft.EnterpriseManagement*` assembly, so neither changes. Change nothing else in the project file.
     - Criteria text: `TimeScheduled >= '<Lower>' AND TimeScheduled <= '<Upper>'`.
     - Read it with `group.TaskRuntime.GetTaskResults(targetId, criteria, depth)`. That overload takes `Microsoft.EnterpriseManagement.Runtime.TaskResultCriteria`, and the Monitoring namespace's `TaskResultCriteria` does not convert (CS1503). `Microsoft.EnterpriseManagement.Monitoring` also has `TaskResult` and `TaskResultCriteria`, so `using` both namespaces makes the names ambiguous (CS0104). Use `using` aliases for the Runtime types. If T001 recorded the fallback, read with `GetTaskResults(criteria)` instead, on `(TargetObjectId = '<id>' OR …) AND <time text>` with at most 100 set IDs per call, concatenating the rows.
     - Keep rows whose `TargetObjectId` is in the set and whose `TimeScheduled` is in `[From, To]`. Each gives `taskRun` at `TimeScheduled`, with:
       - `taskName` from `taskNames(TaskId)`;
       - `status = Status.ToString()`;
       - `submittedBy = NullIfEmpty(SubmittedBy)`;
       - `started` and `finished` when they have values;
       - `object` with the display name from the set.
     - The candidate ID is the result `Id`. The read is complete.
  8. **`TimelineSelection`** ([R12](research.md#r12-choosing-and-ordering-entries)):
     - `Select(TimelineRead read, DateTime anchor, int limit, string name, DateTime readAt)` returns `(IReadOnlyList<TimelineCandidate> kept, TimelineSourceSummary summary)`.
     - Keep the `limit` candidates nearest the anchor: by `|time − anchor|`, then later time first, then ID (`StringComparer.Ordinal`).
     - The summary's status:
       - `none`, with `Total` 0, when there are no candidates and the read is complete;
       - `cutShort` when fewer were kept than there are candidates, or the read is not complete. `coveredFrom` and `coveredTo` are the earliest and latest kept times, left out when none were kept or when `Total` is null because the event scan reached its cap. `reason` is `CutReason` when present, otherwise `"Ask for up to 200 entries or narrow the window."`, built from `TimelineLimits.MaximumLimit`;
       - otherwise `complete`.

       `readAt` is the read's time, and `total` is the read's `Total`.
     - `Merge(IEnumerable<TimelineCandidate>)` orders by `Time` descending, then `Source` (`Ordinal`), then ID (`Ordinal`).

- [X] T005 [US1] Add the timeline area: `ITimelineOperations`, `TimelineOperations` and the connection property ([research R2, R3, R10 and R11](research.md#r2-the-anchor-and-the-target)).
  1. `src/Cookdown.Scom.Mcp.Adapter/Operations/Timeline/ITimelineOperations.cs`: `public interface ITimelineOperations : IOperations` with `TimelineLookup GetTimeline(TimelineRequest request);`. Its doc comment says: "What happened to one alert's or object's object set over a window, newest first. State may be cached for at most `TimelineLimits.CacheSeconds` (constitution 1.5.0), and `ClearCache()` drops it, as does a call that finds the connection down. Throws `ArgumentException` or `ArgumentOutOfRangeException` for a request outside its ranges."
  2. `TimelineOperations.cs`: `internal sealed class TimelineOperations : BaseManagementGroupOperation, ITimelineOperations`. `GetTimeline` does the following:
     1. **Check the request.** There must be exactly one of the two IDs. `hours`, `limit`, `children` and `sources` must be in range, and `sources` must be a non-empty subset of `AllSources` with no repeats. Otherwise throw, as `ObjectOperations.GetObject` does.
     2. **Sweep and look up the cache** ([R11](research.md#r11-caching)).
        - First, when `Connection.IsConnected` is false, call `ClearCache()`, then go on as for a miss. Comment that nothing else detects a drop yet ([plan, Complexity Tracking](plan.md#complexity-tracking)).
        - In `IOperations.cs`, change `ClearCache`'s doc comment "Nothing calls this yet" to say that only the timeline area calls it, on its own cache, when the connection is down.
        - Cache values are `Timed<T>(T Value, DateTime ReadAtUtc)`, a private sealed class, in the base `Cache`.
        - Remove every `timeline:` key whose entry is older than `TimelineLimits.CacheSeconds` against `request.NowUtc`.
        - The key is `"timeline:" + (alert ? "alert" : "object") + ":" + id.ToString("D") + ":" + children + ":" + hours`.
        - A fresh entry holds a private `CacheEntry`: the `TimelineTarget`, `TimelineWindow`, `TimelineSpan`, `TimelineSet`, and a `ConcurrentDictionary<string, CachedSource>`.
        - `CachedSource` holds `kept`, `TimelineSourceSummary`, `limitUsed`, `ReadAt`, `Total`, `Complete` and `CutReason`. `Complete` is true only when the status was `complete` or `none`, which means `kept` holds every entry the read matched. `Total` and `CutReason` are the read's own.
     3. **Phase 1, on a miss** ([R2](research.md#r2-the-anchor-and-the-target), [R3](research.md#r3-the-window)):
        - **The anchor**, for an alert: `GetPartialMonitoringAlertReader(new MonitoringAlertCriteria("Id = '" + id.ToString("D") + "'"), null, [Id, MonitoringObjectId, TimeRaised, LastModified])`. No row returns `new TimelineLookup(notFound: "No alert has ID <id>.")`.
        - **The target**: `EntityObjects.GetObject<PartialMonitoringObject>(objectId, new ObjectQueryOptions())`. `ObjectNotFoundException` returns `No object has ID <id>.` for an `objectId`. For an alert it returns `Alert <alert id> was raised on object <object id>, which SCOM no longer has.`
        - **The group check**: `isGroup = target.IsInstanceOf(EntityTypes.GetClass(SystemClass.Group))`.
        - **The set**: `TimelineObjectSet.Read`.
        - **The window and anchor**:
          - For an object: `[now − hours, now]`, with the anchor `now`.
          - For an alert: `half = TimeSpan.FromHours(hours / 2.0)`, `[raised − half, raised + half]`. When the end is after `now`, use `[now − hours, now]`. The anchor is `raised` either way.
        - **The target record**: `TimelineTarget` with `TimelineObject(target.Id, DisplayName ?? "", NullIfEmpty(Path), AsScomUtc(TimeAdded))`, `children`, `readAsGroup` (true or null), `objectCount` and `objectsCut` (true or null). Store the entry in the cache.
        - Any other exception propagates as the call's `error`. Nothing for a not-found result is cached.
     4. **Choose sources to read**. For each requested source, in `AllSources` order, a cached source is served when either:
        - `request.Limit <= limitUsed`, or
        - its status was `complete` or `none`.

        Every other source is read.
     5. **Phase 2** ([R10](research.md#r10-parallel-reads-and-the-time-limit)):
        - `depth` is `Recursive` when the set has more than one object, otherwise `OneLevel`.
        - Before starting the tasks, read the resolution state names from `Connection.Alerts.GetResolutionStates()`, which is cached by story 003. They are needed only when alerts are read.
        - Start one `Task.Run` per source to read, all sharing one `CancellationTokenSource`. Then wait on each task with `task.Wait(deadline − DateTime.UtcNow)` while time remains. The deadline is the start plus `TimelineLimits.SourceTimeLimitSeconds`. Catch the `AggregateException` a faulted task throws. Then call `cts.Cancel()`.
        - Don't dispose the source: a timed-out task may still hold its token. Comment this ([plan, Complexity Tracking](plan.md#complexity-tracking)).
        - A task that `RanToCompletion` gives its `TimelineRead`. Pass it to `TimelineSelection.Select`, with `readAt` the phase start, and store it in the entry's sources as a new `CachedSource` with `limitUsed = request.Limit`.
        - A faulted task gives a summary with status `failed`, `returned` 0, and `reason` the innermost exception's message.
        - A task still running gives status `timedOut`, `returned` 0, and `reason` `"The read did not finish within 30 seconds."`, built from the constant.
        - Neither a failed nor a timed-out source is cached.
        - Task names come from a `Func<Guid, string>` over the cache key `config:task:<id>` (`Timed<string>`, 1,800 seconds). It returns `GetTask(id)`'s `DisplayName`, falling back to `Name`, falling back to `id.ToString("D")` on `ObjectNotFoundException`.
     6. **Served sources**: call `Select` again with `new TimelineRead(kept, Total, Complete, CutReason)` from the cached source, the request's `limit` and the cached `ReadAt`. So a source that was cut short stays `cutShort`, with its `total` and `reason`, and `coveredFrom` and `coveredTo` come from the entries kept this time. A source cut short by the scan cap still has no `total`, `coveredFrom` or `coveredTo`. A complete source served at a smaller `limit` becomes `cutShort`, as a fresh read would.
     7. **Result**: merge every requested source's kept candidates. Return `new TimelineLookup(new TimelineResult(target, window, summaries in AllSources order, merged entries))`.
  3. `src/Cookdown.Scom.Mcp.Adapter/Connection/ManagementGroupConnection.cs`: add `private readonly Lazy<ITimelineOperations> _timeline`, created in the constructor beside `_workflows` as `new Lazy<ITimelineOperations>(() => new TimelineOperations(this))`. Add `public ITimelineOperations Timeline => _timeline.Value;`, documented as "The timeline operations area for this connection, created on first use."

- [X] T006 [US1] Add `src/Cookdown.Scom.Mcp.Host/Tools/TimelineTools.cs`, modelled on `ObjectTools.cs`. Then run `dotnet build -c Release`, which must finish with no new warnings.
  1. `TimelineToolResult`, with `timeline` and `error` members (`JsonPropertyName`, omitted when null).
  2. `[McpServerToolType] public sealed class TimelineTools`, taking `IAuthorisedScomConnection` by constructor.
  3. The tool method, with `Name = "scom_get_timeline"`, `Title = "Get one object's timeline"`, `ReadOnly = true`, `Idempotent = true`, `OpenWorld = false` and `UseStructuredContent = true`.
     - A comment above it says the numbers repeat `TimelineLimits` (plan, complexity tracking).
     - Its fixed `[Description]` says every point in the [contract's Description row](contracts/scom_get_timeline.md#listing).
     - Parameters, each with a `[Description]` from the contract's input table: `string? alertId = null`, `string? objectId = null`, `int? hours = null`, `string? children = null`, `string[]? include = null`, `int? limit = null`.
  4. **Validation** ([R14](research.md#r14-input-and-errors)), in order, each returning an `error` without reaching SCOM. Build every number from `TimelineLimits`.
     - Neither or both IDs: `Give exactly one of alertId (an alert's GUID) or objectId (an object's GUID, for example an alert's source.id).`
     - A malformed `alertId`: `alertId must be an alert GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e.`
     - A malformed `objectId`: the same text as `ObjectTools`' malformed-ID error.
     - `hours` outside 1 to 168: `hours must be from 1 to 168.`
     - `children` other than `hosting`, `containment` or `none` (`OrdinalIgnoreCase`, then normalised to lower case): `children must be hosting, containment or none.`
     - An `include` value that is not one of the five names (`OrdinalIgnoreCase`, then normalised to `AllSources` spelling), or a repeated value: `include may name alerts, events, stateChanges, maintenance and tasks, each at most once.`
     - `limit` outside 1 to 200: `limit must be from 1 to 200.`

     A null or empty `include` means `AllSources`.
  5. Build `new TimelineRequest(...)` with the defaults (`DefaultHours`, `TimelineTarget.Hosting`, `DefaultLimit`) and `DateTime.UtcNow`. Then call `_connection.UseManagementGroup(c => c.Timeline.GetTimeline(request))`. A `NotFound` returns `error`; otherwise return `timeline`. Catch the missing-SDK case and other exceptions exactly as `GetObject` does.
  6. The existing `WithToolsFromAssembly()` in `Program.cs` registers the class. Do not change `Program.cs`.

  Commit T003 to T006 together as one code commit.

- [X] T007 [P] [US1] Write `specs/009-object-timeline/tests/test-object-timeline-happy.ps1` and `test-object-timeline-not-found.ps1`, as in the [test-script contract](contracts/test-scripts.md). Model them on `specs/008-workflow-details/tests/test-workflow-details-happy.ps1` and `specs/007-object-details/tests/test-object-details-not-found.ps1`. Keep their structure: the `-Profile` parameter, configuration checks before the harness, the `tests/Invoke-McpTest.ps1` call, one `PASS` or `FAIL` line per assertion, and `tests/Save-McpTestResult.ps1` on success.
  - The happy script reads `tests/fixtures/local/expected-object-timeline.json`.
    - It checks every key the fixture guide lists: GUIDs parse, times parse as UTC ending in `Z`, `entries` has the six kinds, and `number` is an integer. It exits 1 naming any gap.
    - It exits 1 when `fixtureMadeAt` is more than 12 hours before now. All of this happens before starting Claude Code.
    - It records the UTC time just before and just after the harness call, for assertion 8. It prompts as the contract says, prints assertions 1 to 11, and puts `notes` as the contract says.
    - Times are compared with `[DateTime]::Parse(<text>, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal)` on both sides.
  - The not-found script reads only `notFoundAlertId` from the same file, and exits 1 if it is missing or not a GUID. It prompts for one call with `objectId` set to it, and prints assertions 1 to 5.

  Commit the two scripts in their own commit, separate from the code.

- [X] T008 [US1] Prove both paths against the lab, with results in `specs/009-object-timeline/tests/results/`, following [quickstart steps 2 to 5](quickstart.md#step-2-build):
  1. Confirm the build from T006, and that every number in the description in `TimelineTools.cs` matches its `TimelineLimits` constant.
  2. If more than 12 hours have passed since `fixtureMadeAt`, or the lab has changed since T002, make the fixture again. The owner follows quickstart step 1, then runs T002's script. The happy script refuses a stale fixture.
  3. `pwsh specs/009-object-timeline/tests/test-object-timeline-happy.ps1 -Profile test-lab-mcp` exits 0 and writes `specs/009-object-timeline/tests/results/test-object-timeline-happy.json`. Note the call's time for **L6**.
  4. `pwsh specs/009-object-timeline/tests/test-object-timeline-not-found.ps1 -Profile test-lab-mcp` exits 0 and writes `specs/009-object-timeline/tests/results/test-object-timeline-not-found.json`.
  5. Run `pwsh specs/001-mcp-studio-base/tests/test-connection-happy.ps1 -Profile test-lab-mcp` after the lab runs, for the effective identity.

  How to handle problems:
  - A `FAIL` in a story 009 script is fixed in the code (back to T004 to T006) or recorded as `disproved`. Don't weaken an assertion.
  - Exception: a happy-path `FAIL` caused only by the fixture is a fixture refresh, not a code fix. For example, an entry was groomed, or a busy source cut the fixture entry out of its nearest 50. Make the fixture again, with the alert and event close together, check it still meets the criteria, and re-run. Record the refresh in the proof.
  - A happy-path `FAIL` on the `event` line, with the events summary `cutShort` for the scan cap, is a fixture problem too: the target had too many events in the window. Pick a quieter target by L1 and make the fixture again. If no route stays under the cap, record `blocked`.
  - A source `failed` or `timedOut` in the happy result is recorded with its `reason`. If it shows account B cannot read that source, that is a blocking condition.
  - If a blocking condition from the spec's Stop condition appears, stop and record `blocked`.

  Keep the new result files local.

- [X] T009 [US1] Record the verdict and overview in `specs/009-object-timeline/proof.md` and `docs/009-object-timeline.md`:
  1. Write `specs/009-object-timeline/proof.md` with the Record items from [quickstart.md](quickstart.md#record), in the style of `specs/008-workflow-details/proof.md`. It holds:
     - the verdict, with the commands used;
     - the SDK reads used, including the task reader actually used, and the L1 to L6 outcomes;
     - the fixture route and entries, and how T002's script recorded them, including any T008 refresh;
     - the L2, L3 and L6 timings, and the happy result's `notes`;
     - the exact model and Claude Code version from the result summaries, and the effective identity from T008 step 5;
     - every SC-003 case, marked unverified, plus an alert whose object SCOM no longer has ([research R2](research.md#r2-the-anchor-and-the-target));
     - the closed Principle IV departure, and the five exceptions the plan records, including the Principle III deviation;
     - the UTC times from every task.

     It links to the spec for the handoff and the out-of-scope list rather than repeating them. Copy L6 into research R16.
  2. Change the spec header's **Status** to the verdict and its date.
  3. Add a terse `docs/009-object-timeline.md`, in the style of `docs/007-object-details.md`, with:
     - what the operator can do;
     - the verdict;
     - the fewest steps to run it;
     - the material caveats: the window is 24 hours by default and at most 7 days, inside SCOM's grooming; `hosting` leaves out what a server only contains, such as SQL Server engines, so use `containment`; an events read scans at most 2,000 events; each source has 30 seconds; answers may come from the last 10 minutes; groups are read as themselves; performance data is not included;
     - links to the proof, spec and contracts.
  4. Search the committed tree for the lab password without printing it, as story 008's T006 step 4 does: `$s = @((Get-Content .claude/scom-test-lab-mcp.json -Raw | ConvertFrom-Json -AsHashtable)['mcpServers'].Values)[0]; git grep -c -F -e $s['env']['SCOM_PASSWORD']`. If the password is in `args` instead, use that value. Record in the proof the date, what was searched and the hit count, which must be 0.

  Commit the proof, the spec header, the overview and `research.md`.
