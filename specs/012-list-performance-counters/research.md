# Research — 012 List an object's performance counters

**Reader**: the implementer of `scom_list_performance_counters` and its fixture recorder, and whoever runs the re-runs of earlier stories. Each item gives the decision, the evidence and what was rejected.
- Items marked **lab check** (L1 and L2) are confirmed during the build, in [quickstart](quickstart.md) step 1, under account B. Their outcomes go in [R15](#r15-lab-check-outcomes).
- Scratch scripts and their output stay local. Only the outcomes are recorded here.

**Offline evidence (2026-11-20)**: reflection over the installed SCOM 2022 console SDK (assembly version 7.0.5000.0), through `tools/scom/Invoke-ScomSdkProbe.ps1`, with no connection. It confirmed every member named below:

| Type | Members | Notes |
|---|---|---|
| `IOperationalDataManagement` (`ManagementGroup.OperationalData`) | `GetMonitoringPerformanceDataReader(MonitoringPerformanceDataCriteria)`, and three overloads that add an object ID, a class or a traversal depth | No overload takes no criteria |
| `MonitoringPerformanceDataReader` | `BufferSize` (settable), `Read()`, `GetMonitoringPerformanceData()`, `Dispose()` | C32: `BufferSize` accepts 100 to 10,000 |
| `MonitoringPerformanceData` (a series) | `Id`, `MonitoringObjectId`, `ClassId` (the SDK marks the older `MonitoringClassId`, the same value, obsolete),  `ObjectName`, `CounterName`, `InstanceName`, `RuleId`, `RuleDisplayName`, `GetValueReader(DateTime, DateTime)` | The row carries its rule's display name and its owner's class ID |
| `MonitoringPerformanceDataValueReader` | `BufferSize` (settable), `Read()`, `GetMonitoringPerformanceDataValue()`, `Dispose()` | |
| `MonitoringPerformanceDataValue` (a sample) | `TimeSampled`, `TimeAdded`, `SampleValue` (nullable) | |
| `IMonitoringConfigurationManagement` (`ManagementGroup.Monitoring`) | `GetRules(EnterpriseManagementObject, ManagementPackRuleCriteria)` | C39's call |
| `ManagementPackCategoryType` | `PerformanceCollection` | |
| `SystemClass` | `Connector`, `Device`, `Entity`, `Group`, `LogicalEntity`, `LogicalHardware`, `PhysicalEntity` | No `Computer`, so `System.Computer` is looked up by name ([R2](#r2-the-object-and-its-computer)) |
| `ManagementGroupConnectionSettings` | `CacheMode`, `Configuration` by default | The SDK's own configuration cache, which this repository leaves on |

**Live evidence**: read-only probes as account B with the Operations Manager Administrator role on SCOMLAB, one on 2026-11-19 in the clarify round and three on 2026-11-20 for this plan. Nothing was written. Times are from Windows PowerShell 5.1 over the SDK, on a connection already open.

| Read | Result | Time |
|---|---|---|
| `System.Computer` by name | `b4a14ffd-52c8-064f-c936-67616c245b35` | 588 ms as the connection's first configuration read, 26 ms after |
| SQL01\SSRS, `GetObject<PartialMonitoringObject>` | found | 79 ms |
| SSRS's hosting walk | 1 hop to `SQL01.scomlab.test` (`682a12dc-9736-8765-4ae1-e58c8ad20749`), a computer | 155 ms for 2 reads; the class test 16 ms |
| The computer's containment subtree | 31 objects | 179 ms |
| Series, one read per object, for the computer and those 31 | 308 series on 15 owners, none of another owner | 644 ms, 15 to 38 ms each |
| Series, one `IN` read over the same 32 objects | the same 308 | 70 ms |
| Series, one `IN` read over 200 objects (an 8,022-character criteria) | the same rows as 200 single reads | 99 ms |
| Series, one `IN` read over all 438 objects in the group (17,542 characters) | 675 series, the group's whole count | 165 ms |
| Series, one read per object, all 438 objects | 675 series on 48 owners | 9.1 s, 21 ms each on average |
| Series, the traversal overload from the computer with `TraversalDepth.Recursive` | 308 series from 15 owners; a null criteria is refused | 177 ms |
| `nameFilter` `memory` over the 308 | 22 rows: SSRS 4, the `default` resource pool 11, the operating system 6, the SQL Server engine 1. In the spec's order the two fixture series are rows 1 and 16 | — |
| Freshness for those 22 rows, the last 24 hours | every series oldest first; 46 to 142 samples each; none without a sample | 559 ms, 19 to 98 ms each, mean 25 |
| Performance-collection rules, `GetRules` with `CategoryOld = 'PerformanceCollection'` | the computer 0, SSRS 14 | 69 ms and 46 ms |
| `master`'s hosting walk | 1 hop to the engine `SQL01\MSSQLSERVER`, which has no host | 103 ms with the object read |
| The engine's containment parents | 10: 9 SQL Server groups and SQL01's computer | 87 ms |
| Class and rule on the two fixture rows | `MonitoringClassId` is the owner's least-derived non-abstract class; `RuleDisplayName` is set; `InstanceName` is empty | `GetClass(id)` 0 to 1 ms |
| A one-ID `IN` read on SSRS | 9 series, as a single read | — |

## R1 Shape of the change

**Decision**: a new tool, `scom_list_performance_counters`, on a new `PerformanceTools` class in the Host. It calls one method on a new operation area: `UseManagementGroup(c => c.Performance.ListPerformanceCounters(objectId, scope, nameFilter, limit))`.
- **The area** is new, as stories 008 and 009 each added theirs: `IPerformanceOperations` and `PerformanceOperations` in `Operations/Performance/`, with `PerformanceReads` for the series and sample reads. `ManagementGroupConnection` gains `Performance`.
- **Core**: the types in the [tool contract](contracts/scom_list_performance_counters.md#types), in `Core/Performance/`.
- **Shared code**: story 009's subtree walk moves to `Operations/Objects/` ([R3](#r3-the-object-set)), and `UnavailablePart` gains an object ID and five part names ([R10](#r10-failures-and-unavailable-parts)).
- **The harness**: `scom_list_performance_counters` joins `$allowedTools` in `tests/Invoke-McpConversation.ps1`, for story 011's reason: the list is kept by hand, and a tool missing from it is passed as `--disallowedTools`.

**Rejected**: the method on story 007's Objects area. That area reads one object; this read covers a set and owns three readers of its own.

## R2 The object and its computer

**Decision**:
- **The object**: C08's read, `EntityObjects.GetObject<PartialMonitoringObject>(id, new ObjectQueryOptions())`, unguarded as in story 007. `ObjectNotFoundException` returns null, and the Host returns `No object has ID <id>.` Nothing else is read.
- **`scope: object`** reads no hosting.
- **`scope: computer`**:
  1. **The hosting walk** reads one level at a time: `EntityObjects.GetRelationshipObjectsWhereTarget<PartialMonitoringObject>(id, hosting, DerivedClassTraversalDepth.Recursive, TraversalDepth.OneLevel, new ObjectQueryOptions())`, dropping deleted rows. No row means this is the top-level host, one row means going up, and two or more stop the walk with the `severalHosts` reason. An ID seen twice is a read failure.
  2. **`System.Computer`** is read on each call with `EntityTypes.GetClasses(new ManagementPackClassCriteria("Name = 'System.Computer'"))`, which must return exactly one class.
  3. **A computer at the top**: if the top-level host `IsInstanceOf` that class, it is the computer, with `foundBy: hosting`. An object that is itself a computer is its own top-level host.
  4. **Otherwise**: the top-level host's containment parents are read with the same call over `System.Containment`, one level, with derived relationships included. The distinct parents that are computers are counted. Exactly one is the computer, with `foundBy: containment` (owner, clarify round). None gives the `noComputer` reason, and several give `severalComputers`.
  5. **A failed read** in steps 1 to 4 lists `computer` in `unavailable` with the requested object's ID. `computer` is then left out, and the object is read alone.
- **The reasons** are fixed texts in the [contract](contracts/scom_list_performance_counters.md#the-computer-block). When no single computer is found, the object is read alone, as the spec says.

**Evidence**: SSRS reached SQL01's computer in one hop. `master` stopped at the engine, whose 10 containment parents held exactly one computer. The clarify probe found 12 of SQL01's 31 objects that never reach a computer by hosting: the engine and the 11 objects it hosts. C10 found that `TraversalDepth.Recursive` is not the hosting chain: from a DNS zone scope it also returned a hosting edge off the chain.

**Rejected**:
- **`TraversalDepth.Recursive` for the walk**, for C10's reason above.
- **Sharing story 007's `ReadHost`**: it reads one level for display and throws on two hosting parents, while this walk reports a reason. Sharing it would change story 007's code for one SDK call.
- **A fixed `System.Computer` GUID**: the name lookup reads better, and costs 26 ms once the connection has made its first configuration read.
- **Walking containment further up** than the top-level host's parents: the spec chose those parents, and the lab needs no more.

## R3 The object set

**Decision**:
- **The shared walk**: story 009's C11 read and walk move to `Operations/Objects/ObjectSubtree.cs`, an internal static class. `ObjectSubtree.Read(ManagementGroup group, Guid rootId, ManagementPackRelationship relationship)` makes one `GetRelationshipObjectsWhereSource<PartialMonitoringObject>(rootId, relationship, DerivedClassTraversalDepth.Recursive, TraversalDepth.Recursive, new ObjectQueryOptions())` read. It drops deleted rows, walks breadth-first from the root, and keeps only the objects reachable over the edges.
  - It returns the objects beneath the root, each with its depth.
  - They are ordered by depth, then display name (ordinal, ignoring case), then ID.
  - The root itself is not in the list.
- **Story 009** keeps the group check, `children: none`, its own 500-object cap and its mapping in `TimelineObjectSet`, which now calls the shared walk with the hosting or containment class. Its results don't change.
- **This story's set**, in order:
  1. the computer;
  2. the requested object, when it isn't the computer;
  3. the computer's containment subtree, in the walk's order, without the requested object.

  The set stops at `PerformanceCounterLimits.MaximumObjects` (200, owner). `objectsCut` is true when the walk reached more.
- **A failed walk** lists `subtree` in `unavailable` with the computer's ID. The set is then the requested object and the computer.

**Evidence**: from SQL01's computer the walk found 31 objects in 179 ms, the SQL Server engine and its databases among them. Story 009's [R4](../009-object-timeline/research.md#r4-the-object-set) holds C11's evidence for the walk.

**Rejected**: a second copy of the walk in the Performance area. With two callers it is the concrete repeated need Principle V allows, and moving it brings the re-runs in [R13](#r13-re-running-earlier-stories-sc-005).

## R4 The series read

**Decision**:
- **One read for the whole set**: `OperationalData.GetMonitoringPerformanceDataReader(new MonitoringPerformanceDataCriteria("MonitoringObjectId IN ('<guid>', '<guid>', …)"))`. Each GUID is in lower-case `D` format. The criteria is built from the set's IDs only, never from the caller's text. The same form serves a set of one.
- **The reader**: `BufferSize` is `MaximumSeriesRead + 1` (10,000), so a capped read is one round trip (C32). Rows are read until `GetMonitoringPerformanceData()` returns null. Past 9,999 rows the read stops, the 9,999 are kept, and `seriesCut` is set.
- **No `nameFilter`** goes to SCOM. A row whose owner isn't in the set is dropped; the lab had none.
- **A failed read** lists `series` in `unavailable`, with no object ID. `objects` is then empty, and no `empty` block is given.

**Evidence**: the `IN` read returned exactly the per-object rows for the 32 objects on SQL01 and for a set of 200, at 70 ms and 99 ms. One `IN` read over the group's 438 objects returned all 675 series in 165 ms, so 200 IDs, about 8,000 characters, are well inside what SCOM accepts.

**Rejected**:
- **One read per object**, the spec's first text. Each read took 21 ms on average, so a set of 200 costs about 4 seconds against 0.1 seconds.
- **The traversal overload from the computer**: it refuses a null criteria, so it needs a stand-in such as `CounterName IS NOT NULL`, and it reads every series under the computer, past the 200-object cap. The 9,999-row cap would then count series on objects the result can't list.

**Effect on a clarify answer**: the owner capped the set at 200 rather than 500 because each object cost one series read. With one read for the set, that cost is gone, and the cap now bounds the criteria's length and the result's object set. Told this on 2026-11-20, the owner kept the cap at 200 (spec, Decisions).

## R5 Filter, order and limit

**Decision**, as spec FR-004:
- **`nameFilter`** keeps a row when `ObjectName`, `CounterName` or `InstanceName` contains it, ordinal and ignoring case.
- **Owners**: the requested object first, then the computer, then the rest by display name (ordinal, ignoring case), then ID.
- **Rows within an owner**: by object name, counter name, instance name (an empty one first), rule display name, then series ID. Each is ordinal and ignores case.
- **The limit** takes the first `limit` rows in that order. Only owners with a returned row are listed.
- **The totals**: `objectsRead` is the set's size, `seriesRead` the rows read, `seriesMatched` the rows that passed the filter, and `returned` the rows returned. `truncated` is true exactly when `seriesMatched` exceeds `returned`.

**Evidence**: on the fixture call, 22 of 308 rows match, and the two fixture series are rows 1 and 16. The happy path's default `limit` of 50 returns both, and `limit: 1` returns SSRS's first memory row with `truncated` true.

## R6 Freshness

**Decision**:
- **For the returned rows only**, in order: one `GetValueReader(sdkStart, sdkEnd)` per row, with `BufferSize` `MaximumSamplesRead + 1`.
- **The window**: `now` is `DateTime.UtcNow`, read once per call before the first freshness read. The window runs from `now` minus `FreshnessHours` (24) to `now`.
  - SCOM is asked from the start cut down to the whole second, to `now` cut down to the whole second plus one second. C33 found that the SDK writes the bounds without fractions of a second.
  - Only samples whose `TimeSampled`, read through `AsScomUtc`, falls inside the exact window count. `now` is the MCP host's clock, so a sample stamped ahead of it by a fast server clock is not counted.
- **`samples24h`** is the number of samples counted, nulls included.
- **`lastSample`** is the newest of them, not the last one read, because the order is not documented. It is left out when there were none.
- **Past 9,999 samples** the read stops: `samples24h` is 9,999, `samplesCut` is true, and `lastSample` is left out.
- **A failed read** leaves out that row's `samples24h` and `lastSample`, and lists `freshness` in `unavailable` with the owner's ID.

**Evidence**: 22 reads took 559 ms, 25 ms each on average. Every series came back oldest first, with 46 to 142 samples. The fixture rows had 96 and 46, with their newest samples at 00:43:22Z and 23:57:15Z. `Available MBytes` uses optimized collection, which sends a value only when it changes, so its samples are uneven ([R14](#r14-evidence-carried-from-the-proposal)).

**Rejected**: `GetValues(start, end)`, which reads every sample into one collection with no cap, and freshness as an opt-in input, against the owner's answer before the outline pass.

## R7 The empty explanation

**Decision**:
- **When**: a `scope: object` call whose series read succeeded with no rows.
- **The read**: `Monitoring.GetRules(item, new ManagementPackRuleCriteria("CategoryOld = '" + ManagementPackCategoryType.PerformanceCollection + "'"))`, on the object already read. `performanceRulesTargeting` is the number of rules returned.
- **The note**: a fixed text. For an object that is a `System.Computer`, a second text adds the `scope: computer` hint ([contract](contracts/scom_list_performance_counters.md#the-empty-block)).
- **A failed read** leaves out `performanceRulesTargeting`, keeps the note, and lists `rules` in `unavailable` with the object's ID.
- **A failed computer test**: when the `System.Computer` lookup or the `IsInstanceOf` test fails, the object note is used and `computer` is listed in `unavailable` with the object's ID ([R10](#r10-failures-and-unavailable-parts)).

**Evidence**: SQL01's computer had 0 performance-collection rules, in 69 ms, and SSRS 14, in 46 ms. C39 found that `Category = '<name>'` matches nothing, while `CategoryOld` filters on the server. The call has no paging: C39's largest lab object had 164 rules in this category.

## R8 Classes, rules and labels

**Decision**:
- **Each owner's class** comes from its first returned row's class ID, through `EntityTypes.GetClass(id)`, as Core's `ObjectClassRef` (ID, name and display name). The SDK's configuration cache serves the lookup. If it fails, `class` is left out and `classes` is listed in `unavailable` with the owner's ID.
- **Each owner's display name** comes from the set's object, so it matches the `computer` block.
- **The rule** is the row's `RuleId` and `RuleDisplayName`. The display name is left out when empty.
- **The labels**: `objectName` and `counterName` are SCOM's labels as they are. `instanceName` is left out when empty, as both fixture rows' instance names are.

**Evidence**: on both fixture rows, the class ID (`ClassId`, also `MonitoringClassId`) equals the owner's least-derived non-abstract class, `Microsoft.SQLServer.ReportingServices.Windows.Instance` and `Microsoft.Windows.OperatingSystem`. `GetClass` took 0 to 1 ms.

**Rejected**:
- `GetLeastDerivedNonAbstractClass()` for each owner: the same class, with one call per owner.
- The most-derived class that story 007 lists: for the operating system it is `Microsoft.Windows.Server.10.0.Full.OperatingSystem`, while the series rows name `Microsoft.Windows.OperatingSystem`.

## R9 Caching and cost

**Decision** (owner, clarify round): this story caches nothing, and a call has no time limit. Class and relationship lookups go through the SDK's own configuration cache, as stories 007 and 009 rely on.

**Evidence**:
- `GetClass(id)` took 0 to 1 ms once the cache was warm. The `System.Computer` lookup took 26 ms warm, and 588 ms as the connection's first configuration read.
- **The fixture call**: about 1.1 seconds of reads, after the connection and its first configuration read. That is the object, the walk, the subtree, the series, and 22 freshness reads.
- **At the caps**: a call returning 200 rows makes 200 freshness reads, about 5 seconds at the measured mean.
- The proof times the fixture call against the client's tool timeout (spec SC-004).

## R10 Failures and unavailable parts

**Decision**:
- **Before SCOM**, the Host checks `objectId`, then `scope`, then `nameFilter`, then `limit`, with the [contract's texts](contracts/scom_list_performance_counters.md#errors).
- **Before the object is read**: a connection failure or a missing SDK returns an `error`, as `scom_get_object` does.
- **After the object is read**, each failure goes into `unavailable` and the rest is returned:

  | `part` | Read | `objectId` | Left out |
  |---|---|---|---|
  | `computer` | the hosting walk, the `System.Computer` lookup or the containment parents | the requested object | `computer`; the set is the object alone |
  | `subtree` | the computer's subtree | the computer | the set is the object and the computer |
  | `series` | the series read | — | `objects`, `empty` |
  | `classes` | one owner's class | the owner | that owner's `class` |
  | `freshness` | one row's samples | the row's owner | that row's `samples24h` and `lastSample` |
  | `rules` | the rule count for the empty note | the object | `empty.performanceRulesTargeting` |

- **`UnavailablePart`** gains an `ObjectId` (a nullable GUID, a constructor parameter with a `null` default) and the parts `computer`, `subtree`, `series`, `freshness` and `rules`. `classes` already exists, from story 007. Earlier tools never set the ID, so their results don't change.
- **Not failures**: an empty list. A read SCOM refused is never reported as an empty one.

## R11 The listing, the description and the fixed texts

**Decision**: the [contract](contracts/scom_list_performance_counters.md) fixes the listing, the description, the parameter descriptions, the error texts, the empty notes and the computer reasons.
- Every number in the descriptions repeats a `PerformanceCounterLimits` constant ([plan, Complexity Tracking](plan.md#complexity-tracking)).
- The description names no other tool. Story 013 adds the pointer to `scom_get_performance_data` when it ships (owner, clarify round).
- No SCOM text appears in any fixed text.

## R12 Fixture and its recorder

**Decision**:
- **The fixture** is read-only, on existing lab content: SQL01\SSRS, SQL01's operating system and computer, and SQL01's `master` database. The criteria and the file format are in [Performance counters](../../tests/fixtures/README.md#performance-counters), added in this change.
- **The recorder**: `specs/012-list-performance-counters/tests/Get-PerformanceCountersFixture.ps1` reads every value from SCOM and writes `tests/fixtures/local/expected-performance-counters.json`. It is read-only and runs inside `tools/scom/Invoke-ScomPowerShell.ps1`. It connects as story 009's `Get-TimelineFixture.ps1` does, with `-ManagementServer` and `-ObjectId` (the Reporting Services instance) as its parameters.
  - It finds the computer by the hosting walk, the operating system among the computer's hosted objects, and `master` in the computer's containment subtree.
  - It finds the two series by their labels, and prints every value it records.
  - A missing value stops it with `FAIL <reason>`, and it writes nothing.
- **Lab check L1**: both series have a sample in the last 24 hours. This is the spec's first blocking condition.
- **Lab check L2**: SQL01's computer is not in maintenance. Story 006 puts SQL01 into maintenance, and an open window would stop its collection.
- **The not-found script** reads story 005's `monitorAlert.id` from `expected-alert-details.json`, as spec FR-008 says. The recorder doesn't copy it.
- **The lab guide**: `tests/fixtures/lab/README.md` now names SQL01's SQL Server role and the SQL Server and Reporting Services packs, which no story used before.

**Rejected**: recording the values by hand. A fresh checkout has no local files (story 011's planning), and the recorder also checks L1 and L2 before each happy run.

## R13 Re-running earlier stories (SC-005)

**Decision**:
- **Why**: this story changes code that earlier stories use. It moves story 009's subtree walk, and it changes `UnavailablePart` and `ManagementGroupConnection`.
- **What is re-run**: every test script of stories 001 and 003 to 011 (20 scripts) and `tests/Test-SaveMcpTestResult.ps1`. They run with their fixtures brought up, as the owner prefers.
- **No development check** is re-run. Story 009's happy path covers the moved walk with the hosting class, and this story's happy path covers it with the containment class.
- **The order** is story 011's quickstart step 5, without story 010's development check, then story 011's own scripts after `Set-AlertActionsFixture.ps1 -Phase Alert`.
- **This story's own runs come first**, because story 006's re-run puts SQL01 into maintenance. Story 006's `-End` ends its windows after its runs.
- **A failing re-run**, or a fixture that can't be brought up, is a blocking condition.

## R14 Evidence carried from the proposal

The proposal `perf-tool-list-performance-counters.md` is deleted with this plan, as the owner decided before the outline pass. Its probes ran on 2026-11-19 at about 10:20 UTC as an Operations Manager Administrator. The evidence the spec and this research don't already hold is below.

### The motivating case

The wishlist asked which process is using SQL01's memory, and suggested `Process\Working Set` with `topN`. SCOM has no per-process counters on SQL01, so that call would return nothing. A `scope: computer` list filtered on `memory` returns what SCOM does have. These were the 24-hour ranges:

| Owner | Counter | 24 h range | Samples in 24 h |
|---|---|---|---|
| SQL01\SSRS | `Memory Used By Other Processes (%)` | 71.1–73.1, steady | 95 |
| SQL01\SSRS | `Memory Used By SSRS (GB)` | 0.58–0.79 | 95 |
| SQL01\SSRS | `Total Memory Used on the Server (GB)` | 6.27–6.64 | 95 |
| SQL01's operating system | `Memory\PercentMemoryUsed` | 77–83 | 161 |
| SQL01's operating system | `Memory\Available MBytes` | 1,426–1,783 | 55 |
| SQL01\MSSQLSERVER | `SQL DB Engine\Stolen Server Memory (MB)` | 2,166–2,383 | 96 |
| `default` resource pool | `Used memory (KB)` | 1.92–2.13 million | 96 |

The SQL Server engine's own memory counters are the nearest SCOM gets to "which process". The list tool finds them in one call, and story 013's tool can then chart any one of them.

### What the evidence changed from the wishlist

| Wish | Finding | Taken into the spec as |
|---|---|---|
| `includeHost`, default true | SQL01\SSRS is hosted by the computer, which holds 0 series and 0 performance-collection rules (prototype Q20 research; DC01's computer too). CPU and memory are on the operating system beside SSRS. | `scope: object` or `computer` |
| A `sourceObject` on each row | The same label can belong to two objects, or to two rules on one object (C32). | Rows grouped under their owner |
| `lastSample` | A series has no time member. `LastSampledValue` was null on all 673 lab series in the prototype, while samples arrived every 5 minutes. | One sample read per returned row |
| `sampleIntervalSeconds` | A series has no interval, and optimized collection makes samples uneven: `Available MBytes` had 55 samples in 24 hours, with gaps of up to 50 minutes. | Left out; `samples24h` gives a rough rate |
| Distinct instances | Each instance is its own series. The lab has 15 `Process` series: lsass and dns on DC01, and the SDK and configuration services on SCOM01. None are on SQL01. | One row per instance |
| An empty result with a reason | C32 returns an empty list both for an unknown object and for one with no series. | The object read first, then C39's count |

### Other facts

- **A swapped rule name**: in the lab, two SQL resource-pool rules carry each other's names. The rule *Number of query memory grants in the resource pool* collects `Active Memory grant amount (KB)`.
- **Hosting in the lab**: 125 hosted objects had one hosting parent each, and the longest path was 4 hops (C10). The largest containment subtree was 44 edges.
- **Retention**: grooming removes samples after 7 days and leaves the series records.
- **The proposal's unverified list**: restricted roles, a management server not at UTC+0, the engine step, the cost on a large computer, `IN` reads, and clusters. The engine step is now probed and becomes a development check, and `IN` reads are probed at 200 objects ([R4](#r4-the-series-read)). The rest stay in spec SC-004.

## R15 Lab check outcomes

Run the performance counter recorder and verify both series have a sample in the preceding 24 hours and their computer is outside maintenance. Follow the [quickstart](quickstart.md) and keep the outputs local.
