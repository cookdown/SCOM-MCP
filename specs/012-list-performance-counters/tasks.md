# Tasks — 012 List an object's performance counters

**Spec** [spec.md](spec.md) · **Plan** [plan.md](plan.md) · **Research** [research.md](research.md) · **Contracts** [tool](contracts/scom_list_performance_counters.md), [test scripts](contracts/test-scripts.md) · **Quickstart** [quickstart.md](quickstart.md)

**Where to build**: a Windows machine with:
- the SCOM 2022 Operations console, for its SDK (`SCOM_SDK_PATH`) and 64-bit Windows PowerShell 5.1;
- the .NET SDK, PowerShell 7.5 or later, and Claude Code;
- the lab reachable, and account B's profile `test-lab-mcp` in `.claude/`.

The prototype's notes on the calls this story makes are in `prototype/validated-operations` (C10, C11, C32, C33 and C39), for reference only.

**Prerequisites**:
- The lab has what `tests/fixtures/lab/README.md` lists, including SQL01's SQL Server, Reporting Services and their packs.
- `tests/fixtures/local/` is git-ignored, and a fresh checkout has none of it. T001 makes this story's file. T007 and T008 make the others they need.

**Time record**: write the UTC time each task starts and ends, and note lab waiting time. This story's own fixture is read-only and has none. The earlier stories' fixtures in T008 do: story 010's alert, story 011's alert if it has closed, story 006's windows and story 009's 5-minute window. T009 copies these into the proof.

**Order and parallel work**:
- T001 comes first. It may block the story (lab check L1).
- T002, T003 and T006 can run side by side [P], and alongside T001.
- T004 needs T002 and T003. T005 needs T004.
- T007 needs T001, T005 and T006. T008 needs T007, and T009 needs T008.
- This story's own tasks only read SCOM. The only lab writes are the earlier stories' fixtures in T008, run one at a time. T008 runs after T007, because story 006's fixture puts SQL01 into maintenance.

## User Story 1 — List an object's performance counters

**Independent test**:
- `test-performance-counters-happy.ps1` and `test-performance-counters-not-found.ps1` each exit 0 in one unattended run (SC-001, SC-002).
- The three development checks give the outcomes SC-003 names.
- Every earlier story's scripts pass again (SC-005).

- [X] T001 [US1] Write the fixture recorder, run it, and run lab checks L1 and L2 ([research R12](research.md#r12-fixture-and-its-recorder), [quickstart step 1](quickstart.md#step-1-the-fixture-record-read-only-l1-and-l2)). The outputs are the L1 and L2 rows of [research R15](research.md#r15-lab-check-outcomes).
  1. **Write `specs/012-list-performance-counters/tests/Get-PerformanceCountersFixture.ps1`**, modelled on story 009's `Get-TimelineFixture.ps1`:
     - **Help**: what it records and from where. Say that it only reads SCOM, starting, inserting and updating nothing. It runs inside `tools/scom/Invoke-ScomPowerShell.ps1`, and is never run by a build or a test script. Its contracts are research R12 and the [Performance counters](../../tests/fixtures/README.md#performance-counters) section.
     - **Parameters**: `-ManagementServer` and `-ObjectId`, both required. `-ObjectId` is a GUID: the Reporting Services instance.
     - **Connect** as `Get-TimelineFixture.ps1` does: `New-SCOMManagementGroupConnection` with `SCOM_USERNAME` and `SCOM_PASSWORD` when both are set, otherwise as the Windows user, then `Get-SCOMManagementGroup`. Make the generic SDK calls through reflection, as that script does.
     - **Look up classes by name** with `EntityTypes.GetClasses(new ManagementPackClassCriteria("Name = '<name>'"))`: `Microsoft.SQLServer.ReportingServices.Windows.Instance`, `System.Computer`, `Microsoft.Windows.OperatingSystem` and `Microsoft.SQLServer.Windows.Database`.
     - **`objectId`**: load the object with `GetObject<PartialMonitoringObject>`. It must be an instance of the Reporting Services class.
     - **`computerId`**: walk hosting up one level at a time with `GetRelationshipObjectsWhereTarget`, dropping deleted rows, as research R2 does. The top-level host must be a `System.Computer`.
     - **`operatingSystemId`**: among the computer's hosted objects, one level down through `GetRelationshipObjectsWhereSource`, exactly one must be a `Microsoft.Windows.OperatingSystem`.
     - **`masterDatabaseId`**: in the computer's containment subtree, read and walked as research R3 does, exactly one `Microsoft.SQLServer.Windows.Database` must have the display name `master`.
     - **The series**: read each object's series with `MonitoringPerformanceDataCriteria("MonitoringObjectId = '<guid>'")`.
       - `ssrsSeriesId` is `objectId`'s one series with `ObjectName` `SQL RS Instance` and `CounterName` `Memory Used By Other Processes (%)`.
       - `osSeriesId` is `operatingSystemId`'s one series with `ObjectName` `Memory` and `CounterName` `Available MBytes`.
     - **L1**: for each series, read the last 24 hours with `GetValueReader`, using research R6's whole-second bounds and exact-window filter. Each must have at least one sample. Print each count and the newest sample time.
     - **L2**: the computer's `InMaintenanceMode` must be false.
     - **The record**: create `tests/fixtures/local/` when it is missing. Write `expected-performance-counters.json` with the README's keys, and `recordedAt` as the UTC run time ending in `Z`. Print every value it records.
     - **Failures**: a missing or ambiguous value, an L1 failure or an L2 failure prints `FAIL <reason>`, exits 1 and writes nothing. An L2 failure's reason says to end story 006's window first.
  2. **Run it** as quickstart step 1 says, with `-ObjectId 74c4f1e5-b78f-f62a-c4c5-86e06d817335`.
  3. **Record L1 and L2** in R15.
     - If L1 fails, record `blocked` and ask the owner. This is the spec's first blocking condition.
     - If L2 fails, end story 006's window, then run the script again.

  Commit the script and `research.md`. The JSON file stays local.

- [X] T002 [P] [US1] Add the Core types in `src/Cookdown.Scom.Mcp.Core/Performance/`, as in the [contract's Types table](contracts/scom_list_performance_counters.md#types), and change `UnavailablePart`. Then run `dotnet build -c Release`.
  1. **Style**: as story 011's Core types.
     - One file per type: immutable sealed classes, constructor-set get-only properties, and XML doc comments.
     - Every member marked `?` is a constructor parameter with a `= null` default.
     - Times are `DateTime` with `Kind` `Utc`, and lists are `IReadOnlyList<T>`.
     - Reuse `ObjectClassRef` and `UnavailablePart`.
  2. **`PerformanceCounterLimits`**: a `public static class` with these `public const int` values:
     - `DefaultLimit = 50`
     - `MaximumLimit = 200`
     - `MaximumNameFilterLength = 256`
     - `MaximumObjects = 200`
     - `FreshnessHours = 24`
     - `MaximumSeriesRead = 9999`
     - `MaximumSamplesRead = 9999`

     Each doc comment says it is the owner's value, product policy, and the one definition (spec FR-002 and FR-004, plan Limits). The first five also say that the number is repeated as literal text in the tool's description or a parameter description (plan, Complexity Tracking). The last two say that the cap plus one fits the SDK reader's largest batch of 10,000 rows.
  3. **The other types** in the table, with their constants:
     - `PerformanceCounterScope`: `Object` and `Computer`;
     - `PerformanceComputer`: `Hosting` and `Containment`;
     - `PerformanceCounterOwner`: `Requested`, `Computer` and `OnComputer`.
  4. **`UnavailablePart`** changes in two ways. Existing callers don't change.
     - It gains `ObjectId` (`Guid?`), as a third constructor parameter `Guid? objectId = null` after `reason`. Its doc comment says that only `scom_list_performance_counters` sets it, and that it is left out when null.
     - It gains the parts `Computer`, `Subtree`, `Series`, `Freshness` and `Rules`: `"computer"`, `"subtree"`, `"series"`, `"freshness"` and `"rules"`. Each doc comment names `scom_list_performance_counters`.
  5. **Build**: 0 warnings.

- [X] T003 [P] [US1] Move story 009's subtree walk to `src/Cookdown.Scom.Mcp.Adapter/Operations/Objects/ObjectSubtree.cs`, with no change in behaviour ([research R3](research.md#r3-the-object-set)). Then run `dotnet build -c Release`.
  1. **`ObjectSubtree`**: an `internal static` class with `Read(ManagementGroup group, Guid rootId, ManagementPackRelationship relationship)`. It returns `IReadOnlyList<(PartialMonitoringObject Item, int Depth)>`.
     - Move `TimelineObjectSet.Read`'s body into it:
       - the one `GetRelationshipObjectsWhereSource<PartialMonitoringObject>` read, recursive, with deleted rows dropped;
       - the map of edges by source;
       - the breadth-first walk from the root, with its C11 comment.
     - The result is ordered by depth, then display name (`StringComparer.OrdinalIgnoreCase`, null as empty), then ID. The root is not in it.
  2. **`TimelineObjectSet.Read`** keeps:
     - its early return for a group or `children: none`;
     - its relationship-class lookup;
     - its cap: the target, then the first `TimelineLimits.MaximumObjects - 1` objects from `ObjectSubtree.Read`, mapped by `ToInfo`, with the cut flag set when more were found.

     Its results don't change.
  3. **Build**: 0 warnings.

- [X] T004 [US1] Add the Performance area ([research R2 to R10](research.md#r2-the-object-and-its-computer), [contract](contracts/scom_list_performance_counters.md#adapter)). Then run `dotnet build -c Release`.
  1. **`src/Cookdown.Scom.Mcp.Adapter/Operations/Performance/IPerformanceOperations.cs`**: `IPerformanceOperations : IOperations` with `ListPerformanceCounters(Guid objectId, string scope, string? nameFilter, int limit)`. Its doc comment says what the contract's Adapter section says.
  2. **`ManagementGroupConnection`** gains `Performance`: a `Lazy<IPerformanceOperations>` created on first use, as the other areas are.
  3. **`Operations/Performance/PerformanceReads.cs`**, an `internal static` class:
     - **The series read** (research R4):
       - it takes the set's IDs;
       - it builds `MonitoringObjectId IN ('<guid>', …)` from them, each lower-case `D` format and quoted;
       - it sets `BufferSize` to `MaximumSeriesRead + 1`, and reads until `GetMonitoringPerformanceData()` returns null;
       - past `MaximumSeriesRead` rows it stops and reports the cut;
       - it drops rows whose owner isn't in the set, and disposes the reader.

       The SDK rows stay inside the callback.
     - **The filter, the order and the limit**, exactly as research R5 says.
     - **The freshness read** (research R6):
       - one `GetValueReader` per returned row, with `BufferSize` `MaximumSamplesRead + 1`;
       - the whole-second bounds, and the exact-window filter through `AsScomUtc`;
       - it returns the count, the newest sample time and the cut flag.
  4. **`Operations/Performance/PerformanceOperations.cs`**, deriving from `BaseManagementGroupOperation`:
     - **The inputs**: throw `ArgumentException` or `ArgumentOutOfRangeException` for any outside its range.
     - **The object**: `GetObject<PartialMonitoringObject>`, returning null on `ObjectNotFoundException`.
     - **For `scope: computer`**:
       - the computer walk, the `System.Computer` lookup and the containment-parent step, as research R2's steps 1 to 5 say;
       - the set, as research R3 says, through `ObjectSubtree.Read` with the containment class, capped at `MaximumObjects`, with `objectsCut`.
     - **The series**, then the filter, the order and the limit.
     - **Each returned owner's class**, from its first row's `MonitoringClassId` through `EntityTypes.GetClass` (research R8).
     - **The freshness** of each returned row.
     - **For a `scope: object` call whose series read succeeded with no rows**, the rule count (research R7):
       - `Monitoring.GetRules(item, new ManagementPackRuleCriteria("CategoryOld = '" + ManagementPackCategoryType.PerformanceCollection + "'"))`;
       - the computer note when the object `IsInstanceOf` `System.Computer`, otherwise the object note. If that class test fails, the object note is used.
     - **The labels**:
       - display names fall back to `string.Empty`;
       - `instanceName` and `rule.displayName` go through `NullIfEmpty`;
       - times go through `AsScomUtc`.
     - **Each failure** after the object read goes into `unavailable`, with the part and object ID in research R10's table, and the rest is returned. Leave `unavailable` null when it is empty.
     - **The three computer reasons and the two empty notes**: `private const string`s, exactly the contract's texts.
     - **The class doc comment** says that the area caches nothing (owner), and that class lookups go through the SDK's own configuration cache.

- [X] T005 [US1] Add `scom_list_performance_counters` in `src/Cookdown.Scom.Mcp.Host/Tools/PerformanceTools.cs`, with `PerformanceCountersResult`, and add it to the conversation harness's allowlist. Then run `dotnet build -c Release`, which must finish with no new warnings.
  1. **`PerformanceCountersResult`**: `Counters` (`counters`) and `Error` (`error`), each with `JsonIgnore` when null, as `ObjectDetailResult` has.
  2. **`[McpServerToolType] PerformanceTools`**, taking `IAuthorisedScomConnection` by injection.
     - The listing, the description and the parameter descriptions are exactly the [contract's](contracts/scom_list_performance_counters.md#listing) text.
     - A comment above the method names the `PerformanceCounterLimits` constants that the texts repeat, as `TimelineTools` does for its limits.
  3. **Validation**, in this order, with the contract's error texts:
     - `objectId` must parse as a GUID;
     - `scope`: omitted is `object`; a given one must match `object` or `computer`, ignoring case, and is passed on in lower case;
     - `nameFilter` may be omitted; a given one must be 1 to `MaximumNameFilterLength` characters, with no `char.IsControl` character;
     - `limit`: omitted is `DefaultLimit`; a given one must be from 1 to `MaximumLimit`.
  4. **The outcome**: call `_connection.UseManagementGroup(c => c.Performance.ListPerformanceCounters(guid, scope, nameFilter, limit))`. Null becomes `No object has ID <id>.`. Handle a missing SDK and other failures as `ObjectTools` does.
  5. **The conversation harness**: add `scom_list_performance_counters` to `$allowedTools` in `tests/Invoke-McpConversation.ps1`, for story 011's reason.
  6. **Quickstart step 2's checks**:
     - the numbers in the texts equal the constants;
     - `TimelineObjectSet` reads its set through `ObjectSubtree.Read`;
     - `GetMonitoringPerformanceDataReader(` and `GetValueReader(` appear only in `PerformanceReads`.

- [X] T006 [P] [US1] Write `specs/012-list-performance-counters/tests/test-performance-counters-happy.ps1` and `test-performance-counters-not-found.ps1`, as in the [test-script contract](contracts/test-scripts.md).
  - Model them on story 011's scripts, and on story 009's not-found script.
  - The happy script reads `tests/fixtures/local/expected-performance-counters.json`.
  - The not-found script reads `monitorAlert.id` from story 005's `expected-alert-details.json`.
  - Results go to `specs/012-list-performance-counters/tests/results/`.

- [X] T007 [US1] Prove both paths, and run the three development checks ([quickstart steps 3 and 4](quickstart.md#step-3-the-two-checks)).
  1. **The local files**: when story 005's `expected-alert-details.json` is missing, make it by hand as the [Alert details](../../tests/fixtures/README.md#alert-details) section says.
  2. **The two checks**:
     - run `test-performance-counters-not-found.ps1`;
     - run T001's recorder again;
     - run `test-performance-counters-happy.ps1`.

     Each runs with `-Profile test-lab-mcp`.
  3. **The development checks**: run quickstart step 4's three prompts, and note each outcome against its table.
  4. **The fixture call's time**: note, from the happy run's summary, the time from the client's tool call to its result.
  5. **Stop conditions** (spec):
     - no computer is found for SQL01\SSRS;
     - the fixture objects or series no longer exist;
     - the call takes longer than the client allows.

     On any of them, record `blocked` and ask the owner.

- [X] T008 [US1] Re-run every earlier story's scripts, bringing up their fixtures first, in [quickstart step 5](quickstart.md#step-5-re-run-every-earlier-story-sc-005)'s order (spec SC-005, [research R13](research.md#r13-re-running-earlier-stories-sc-005)).
  - Run it after T007, because story 006's fixture puts SQL01 into maintenance.
  - Make each story's local file first when it is missing, as the Story fixtures table in `tests/fixtures/lab/README.md` says.
  - Run each script as its story's quickstart or `docs/` overview says.
  - Story 001's re-run records the effective identity.
  - Story 010 gets a fresh rule alert before its happy run. Story 011's `-Phase Alert` finds its open alert, or raises a new one.
  - End story 006's maintenance windows before story 009's fixture starts.
  - Each passing run overwrites its story's local result.
  - A failing re-run, or a fixture that can't be brought up, is a blocking condition: stop, record which one, and ask the owner.

- [X] T009 [US1] Record the verdict and the overview, in `specs/012-list-performance-counters/proof.md` and `docs/012-list-performance-counters.md`.
  1. **`proof.md`**, in the shape of story 011's proof:
     - what the operator can now do, the setup, and how to run it;
     - the verdict, the client version and model, the build, and the effective identity;
     - the SDK reads, and how long the fixture call took against the client's tool timeout;
     - lab checks L1 and L2;
     - both tests and the three development checks;
     - each earlier story's re-run, with the commands used;
     - the fixture, and what is unverified (spec SC-004);
     - the deviation and exceptions from the plan;
     - the secret search and the time record.
  2. **The secret search**: before the proof commit, search the tracked and untracked tree for the profile's `SCOM_PASSWORD` value with `git grep -c -F --untracked`, git-ignored files excluded. Record the hit count, never the value.
  3. **`docs/012-list-performance-counters.md`**: terse, as story 011's is. What the tool does, the verdict, the fewest steps to run it, its caveats, and links to the proof, spec and contracts.
  4. **The spec**: set its Status to the verdict and the date.
