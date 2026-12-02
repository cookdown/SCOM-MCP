# Feature Specification — 012 List an object's performance counters

**Created** 2026-11-19

**Input**: the owner's request of 2026-11-19 and the proposal `perf-tool-list-performance-counters.md`, deleted with the plan. Its remaining evidence is in [research R14](research.md#r14-evidence-carried-from-the-proposal).
- A new read-only tool, `scom_list_performance_counters`, lists the performance counters SCOM has collected for one object, or for every object on its computer.
- It builds on stories 007 and 009, both proved and merged. Story 013 takes its series IDs and shares its fixture.
- It replaces the story's outline, whose facts are now here.
- Governed by constitution 1.5.0.
- Specified one story ahead, while story 011 had no verdict, at the owner's request. Story 011 has since been proved, and the clarify round used what its build taught (see [Decisions](#decisions)).

## Goal

An operator, or the client following up an alert, gives one monitored object's GUID. They get back the performance counters SCOM has collected for that object, or, with `scope: computer`, for every object on its computer. Each counter is listed under the object that owns it, with a series ID and how fresh its data is.

**Pass**: for SQL01\SSRS, with `scope: computer` and `nameFilter: memory`, one call returns:
- `computer` naming SQL01's computer, found by hosting;
- `SQL RS Instance\Memory Used By Other Processes (%)` under SQL01\SSRS;
- `Memory\Available MBytes` under SQL01's operating system;
- each of those two with its recorded series ID, a `lastSample`, and `samples24h` above 0.

No count is asserted, because the lab's values drift. An alert's ID, passed as `objectId`, returns an error naming it.

**Fail**: anything else.

## Clarifications

### Session 2026-11-19 (the owner's answers before the outline pass)

- Q: How does a caller choose which objects are covered? → A: With `scope: object` or `scope: computer`, not story 009's `children`, because this tool goes up to the computer before it reads down.
- Q: What does `computer` follow beneath the computer? → A: Containment, so it reaches the SQL Server engine and its databases, which the computer contains rather than hosts.
- Q: Is freshness reported by default? → A: Yes: `lastSample` and `samples24h` on every returned counter.
- Q: Is the empty-result explanation in the first version? → A: Yes, with its own development check.

### Session 2026-11-19 to 2026-11-20 (clarify round, with what story 011 taught)

- Q: How many objects may `scope: computer` read in one call? → A: 200, fixed, with no input to change it. Past that, `objectsCut` is true. Story 009 caps its set at 500, but it reads each source once for the whole set. This tool reads each object's series separately, 11 to 20 ms each in the prototype, so the cap also bounds the reads one call makes: about 2 to 4 seconds of series reads at 200. Planning later replaced the per-object reads with one read for the whole set ([research R4](research.md#r4-the-series-read)), and the owner kept the cap at 200 (Decisions).
- Q: When the top-level host isn't a computer, as for a SQL database, how is the computer found? → A: Through that host's containment parents: if exactly one of them is a computer, it is the computer, with `foundBy: containment`. A read-only lab probe on 2026-11-19 found that 12 of the 31 objects on SQL01 never reach a computer by hosting: the SQL Server engine `SQL01\MSSQLSERVER`, which has no host, and the 11 objects it hosts (8 databases, the SQL Server Agent, the resource pool group and the default pool). The engine's 10 containment parents were 9 SQL Server groups and SQL01's computer, through `Microsoft.SQLServer.Windows.ServerComputerContainsDBEngine`, read in 111 ms.
- Q: Which values ship? → A: As proposed. `limit` is 50 counter rows by default, and a caller may pass 1 to 200, as in stories 009 and 011. Each returned row also costs one freshness read. The freshness window is fixed at 24 hours, with no input. Each object's series read and each freshness read stops at 9,999 rows: the SDK reader's largest batch is 10,000, and the extra row shows that a read was cut. Planning later made the series read one read for the whole set, so its 9,999-row cap covers the set ([research R4](research.md#r4-the-series-read)).
- Q: Does this story cache anything, or limit how long a call may take? → A: Neither. Every call reads SCOM fresh, and the proof times the fixture call against the client's tool timeout. An offline SDK check on 2026-11-20 found that each series row carries its rule's display name, so no rule is looked up. Class lookups go through the SDK's own configuration cache, on by default (`CacheMode.Configuration`), as in stories 007 and 009. The one read left to cache, the rule count behind the empty explanation, is made only for an empty `scope: object` result. Story 011's proof couldn't check its cache beyond one call, because each test starts a new server process. Story 009 reads its sources side by side, so its time limit stops a slow one from holding up the rest; this tool makes one sequence of reads.
- Q: Does the description name story 013's `scom_get_performance_data`? → A: Not yet. The description names only tools that exist, as story 011's actions name only `scom_update_alert`, which story 010 had shipped. Story 013 adds the pointer to this tool's description when it ships.

## Domain handoff

- **Expert's starting reference** — The Operations console's Performance view for an object. The console identifies each row by rule, object, performance object, instance and counter (prototype console decompile, EV-PERF-07).

  Prototype operations validated against SCOM 2022 as an administrator, in `prototype/validated-operations`:
  - **C08**: the object, read with `EntityObjects.GetObject<PartialMonitoringObject>(id, new ObjectQueryOptions())`, the same read story 007 makes. `ObjectNotFoundException` means there is no such object. The read is needed because C32 can't tell an unknown object from one with no series.
  - **C32**: one object's series, from `OperationalData.GetMonitoringPerformanceDataReader(new MonitoringPerformanceDataCriteria("MonitoringObjectId = '<guid>'"))`.
    - It covers the exact object only, and never follows hosting. It took 11 to 20 ms per object in the lab.
    - Each row also carries its owner's display name, full name, path and class ID.
    - The criteria is built from the GUID only, never from the caller's text.
  - **C10 and C14**: the walk up the hosting chain to the top-level host, and `IsInstanceOfClass` against `System.Computer`. In the lab, 125 hosted objects had one hosting parent each, and the longest path was 4 hops.
  - **C11**: the computer's subtree along `System.Containment`. Story 009 built this read as `TimelineObjectSet.Read`. From SQL01's computer, hosting reached 19 objects and containment 31, the SQL Server engine among them.
  - **C33**: freshness, from `MonitoringPerformanceData.GetValueReader(start, end)` over the last 24 hours. Samples came back oldest first in the lab, though that order is not documented. Null values stay null.
  - **C39**: the performance-collection rules that apply to an object's classes, from `ApplicableRules.ReadInCategory(PerformanceCollection)`. They explain an empty result. The largest lab object had 164 rules, read in 76 to 135 ms.

  The builder may investigate these calls, and leaner ones, with `tools/scom/Invoke-ScomPowerShell.ps1`, and record a better call in the plan with the evidence. Story 011's planning showed that a read-only lab probe of the planned reads settles most such questions quickly.
- **Fixture** — [Performance counters](../../tests/fixtures/README.md#performance-counters), added by this story's plan. It is read-only, on existing lab content, and story 013 shares it.
  - **The objects**:
    - SQL01\SSRS, `74c4f1e5-b78f-f62a-c4c5-86e06d817335`, of class `Microsoft.SQLServer.ReportingServices.Windows.Instance`. It is the object in the wishlist's motivating alert. It has 9 series. Its memory counters arrive every 15 minutes, and `CPU Used By SSRS (%)` every 5 minutes.
    - SQL01's operating system, `f77de687-091a-3470-d9b0-858d5f505c23`, with 8 series. `Memory\Available MBytes` is series `d853af01-1a17-4301-ad45-bca056456458`.
    - SQL01's computer object, which holds no series and no performance-collection rule, for the empty-result development check.
    - SQL01's `master` database, `db76b747-0199-2d0e-9dfa-7cbae06ebf7d`, for the engine-step development check. Its host is the SQL Server engine `SQL01\MSSQLSERVER`, which has no host of its own.
    - Story 005's monitor alert, whose ID is no object's, for the named failure.
  - **The record**: each ID is read from SCOM, not from the tool, into `tests/fixtures/local/expected-performance-counters.json`. Series IDs last while the rule and the object exist. Grooming removes samples after 7 days, but leaves the series records.
  - **Values drift daily**, so the checks test presence and structure, never numbers.
  - **The lab**: it must have SQL01 with SQL Server, Reporting Services and the SQL Server 7.12 packs. The lab README says no story uses those packs yet; this story's plan changes that.
  - **No maintenance on SQL01 during the runs**: SQL01 is one of story 006's maintenance targets, and an open window would stop its collection.
  - **Local files**: they are git-ignored, so a fresh checkout has none, as story 011's planning found. The plan says how the record is made in one step.
- **Expected result** —
  - `computer` naming SQL01's computer, `foundBy: hosting`;
  - under SQL01\SSRS, its memory counters;
  - under SQL01's operating system, its `Memory\*` counters;
  - under the SQL Server engine and its resource pool, their memory counters;
  - every row with a series ID, its rule, and freshness;
  - for an alert's ID, `{ "error": "No object has ID <id>." }`.
- **Likely mistake**:
  - *The host for the machine.* "Counters on the host" means the machine's CPU, memory and disk counters. The host object is the computer, which holds none of them. They are on the operating system, logical disk and network adapter objects beneath it, and `scope: computer` covers them all.
  - *A row means current data.* A series row shows only that SCOM collected the counter at some point. Recency comes from `lastSample`, never from `LastSampledValue`, which was null on all 673 series in the prototype's lab.
  - *Empty means not collected.* An empty list can mean that the object is unknown, that no collection rule applies to it, that the rules are disabled by default or by override, or that the caller's role can't see the series. The tool separates the first two. The rest stay unknown.
  - *Process counters for every process.* SCOM has `Process\...` counters only where a management pack collects them for named processes. Their absence doesn't mean a process isn't running. The lab has none on SQL01.
  - *The rule name is the counter.* The counter label is what was collected. A rule's display name is only a label, and it can be wrong: in the lab, two SQL resource-pool rules carry each other's names.
  - *An alert ID for an object ID.* As in story 007: pass the alert's `source.id`, not the alert's own `id`.
  - *"Which process is using the memory?"* The wishlist's motivating question. On SQL01 the nearest answer is the SQL Server engine's and SSRS's own memory counters, which a `scope: computer` list filtered on `memory` finds in one call.

## User Scenarios & Testing

1. **Happy path** — Given the fixture, when the happy-path script calls `scom_list_performance_counters` once with SQL01\SSRS's ID as `objectId`, `scope: computer`, `nameFilter: memory` and no `limit`, then the result has no `error`, and:
   - `computer.id` is the recorded computer, and `computer.foundBy` is `hosting`;
   - `objects` holds SQL01\SSRS with `relation: requested`, and the recorded `Memory Used By Other Processes (%)` series under it, with a `lastSample` and `samples24h` above 0;
   - `objects` holds SQL01's operating system with `relation: onComputer`, and the recorded `Memory\Available MBytes` series under it, with a `lastSample` and `samples24h` above 0;
   - every returned counter has `memory`, in any case, in its object, counter or instance name;
   - `truncated` is true exactly when `totals.seriesMatched` exceeds `totals.returned`.
2. **Named failure path** — Given story 005's monitor alert ID, which is an alert and not an object (the likely mistake), when the not-found script calls `scom_list_performance_counters` with it as `objectId`, then:
   - the result has an `error` that names that GUID;
   - it holds no `counters`;
   - it is not an MCP error.

## Functional Requirements

- **FR-001** — The server exposes `scom_list_performance_counters`, titled "List performance counters": read-only, idempotent and not open-world, returning structured content. Its description is fixed text with no SCOM text in it. It says:
  - it lists the performance counters SCOM has collected data for: with `scope: object`, the default, for one monitored object; with `scope: computer`, for that object's computer and every object on it, so a SQL Server or IIS object's machine counters are included;
  - Windows machine counters are recorded on the computer's operating system, logical disk and network adapter objects, not on the computer object;
  - each counter is listed under the object that owns it, with a series ID, its newest sample in the last 24 hours, and how many samples it had in that time;
  - SCOM stores no units, so the counter name is the only clue;
  - per-process counters exist only where a management pack collects them;
  - a GUID that is no object returns an error, and an alert's `source.id` is an object ID while the alert's own `id` is not;
  - a list cut by `limit` is flagged.

  It names no tool that doesn't exist yet. Story 013 adds `scom_get_performance_data` to this description when that tool ships (owner).
- **FR-002** — Inputs:

  | Input | Required | Rule |
  |---|---|---|
  | `objectId` | yes | The object's GUID, for example an alert's `source.id`. |
  | `scope` | no | `object`, the default, or `computer`. |
  | `nameFilter` | no | A case-insensitive substring, matched against the object, counter and instance names, for example `memory`. It is applied after each object's series are read, and never sent to SCOM. 1 to 256 characters, with no control characters, as C32 validated. |
  | `limit` | no | The most counter rows to return, counted across all owners. When omitted, the **default is 50**. A caller may pass **1 to 200** (owner), as in stories 009 and 011. Each returned row also costs one freshness read. |

  Each shipped default and limit is the owner's value and product policy, not a verified technical limit, with one named definition in the owning code, used wherever it is enforced or described.
- **FR-003** — The result holds exactly one of `counters` or `error`. Null members are left out. `counters` holds:
  - the request: `objectId`, `scope`, and `nameFilter` when one was given;
  - `computer`, for `scope: computer` only: `{ "id", "displayName", "foundBy" }`, where `foundBy` is `hosting` or `containment`. When no single computer was found, it holds `reason` in their place.
  - `objects`: the owners with at least one returned counter, each `{ "id", "displayName", "class", "relation", "counters" }`.
    - `relation` is `requested`, `computer` or `onComputer`.
    - Each counter is `{ "seriesId", "objectName", "counterName", "instanceName", "rule": { "id", "displayName" }, "lastSample", "samples24h" }`.
    - `lastSample` is left out when the counter had no sample in the last 24 hours.
  - `totals`: `{ "objectsRead", "seriesRead", "seriesMatched", "returned" }`, always counted from the full read.
  - `truncated`; `objectsCut` when the walk reached more than the object cap of 200; and `seriesCut` when the series read reached its cap (FR-004).
  - `empty`, only for a `scope: object` result with no series: `{ "performanceRulesTargeting", "note" }`. The note is fixed text written by this server.
  - `unavailable`: `[ { "part", "objectId", "reason" } ]`, as in story 007, left out when every read succeeded.
- **FR-004** — Rules:
  - **Object first**: the object is read before anything else. A GUID that is no object gives the error in FR-005, and nothing else is read.
  - **The object set**:
    - `object`: the object alone.
    - `computer`: the hosting chain is walked up to the top-level host. If that host is a `System.Computer`, it is the computer, and `foundBy` is `hosting`. Otherwise, as for a SQL database, whose hosting stops at the SQL Server engine, the host's containment parents are read. If exactly one of them is a computer, it is the computer, and `foundBy` is `containment` (owner).
    - The set is then the computer and its containment subtree. A group is never expanded.
    - When no single computer is found, the object is read alone, and `computer.reason` says why.
    - The object set is capped at **200 objects** (owner), with no input to change it. Beyond that, the requested object and the computer are always kept, the rest are those nearest the computer, by depth and then display name, as story 009 orders its set, and `objectsCut` is true.
  - **Series**: one read for the whole object set, with `MonitoringObjectId IN (…)` built from the set's GUIDs, without `nameFilter`. It is capped at 9,999 rows (owner), with `seriesCut` when the cap is reached ([research R4](research.md#r4-the-series-read)). Then `nameFilter` is applied, and the rows are sorted:
    - objects: the requested object first, then the computer, then the rest by display name;
    - counters: by object name, counter name, instance, then rule.

    The same label on two owners, or on two rules, stays as two rows.
  - **Limit**: `limit` counts counter rows across all owners. `truncated` is true exactly when more rows matched than were returned.
  - **Freshness**: for the returned rows only, the samples of the last 24 hours are read, up to 9,999 per row (owner). The 24-hour window is fixed, with no input to change it.
    - `samples24h` is the number of samples read, nulls included, and `lastSample` is the newest sample time.
    - When a read reaches its cap, `samples24h` is reported as at least that number, with `samplesCut: true`, and `lastSample` is left out, because the samples come back oldest first.
  - **The empty explanation**: when a `scope: object` read finds no series, the performance-collection rules that apply to the object's classes are counted (C39). For a computer object, the note adds that its machine counters are on the objects it hosts, and suggests `scope: computer`.
  - **Not listed**: sample values beyond freshness, the configured side as a full list, units, and anything about whether the account may read a series.
- **FR-005** — Failures:
  - A malformed `objectId`, an unknown `scope`, a `nameFilter` that breaks its rule, or a `limit` outside its range returns an `error` that says what is allowed, without reaching SCOM. The `objectId` error is story 007's text.
  - A GUID that is no object returns `{ "error": "No object has ID <id>." }`, as story 007 does.
  - A failure before the object is read, such as the connection or a missing SDK, returns an `error` as `scom_get_object` does.
  - Once the object is read, a failed read of the computer walk, of the subtree, of the series, of an owner's class, of one freshness read, or of the rule count goes into `unavailable`, with SCOM's message as data, and the rest is still returned.
  - An empty list is not a failure. A read SCOM refused is never reported as an empty one.
  - None of these is an MCP error.
- **FR-006** — What one call reads:
  - the object, and for `scope: computer` its hosting chain, the class check and the computer's containment subtree;
  - the set's series in one read, each returned owner's class, and the last 24 hours of samples for each returned row;
  - for an empty `scope: object` result, the applicable performance-collection rules.

  It changes nothing. This story caches nothing, and there is no time limit inside the call, unlike story 009's 30 seconds per source (owner). Class lookups go through the SDK's own configuration cache (`CacheMode.Configuration`, the SDK default), as in stories 007 and 009. Each series row carries its rule's ID and display name, so no rule is looked up. With no cache of its own, the story has nowhere to set the cache-dirty flag (story 010, FR-010).
- **FR-007** — Object names, counter labels and rule names are SCOM data. They appear only as result values, never in the tool's title or description. The tool reaches SCOM only through `UseManagementGroup`, and materialises the result inside the callback. Times are UTC, ending in `Z`, through `AsScomUtc`.
- **FR-008** — The two scripts are committed as `specs/012-list-performance-counters/tests/test-performance-counters-happy.ps1` and `test-performance-counters-not-found.ps1`. They:
  - run through `tests/Invoke-McpTest.ps1` unchanged;
  - decide from structured results only;
  - read fixture values from `tests/fixtures/local/expected-performance-counters.json`, and story 005's alert ID from its `expected-alert-details.json`.

  A passing run writes its redacted summary under `specs/012-list-performance-counters/tests/results/`.

## Success Criteria

- **SC-001** — The happy-path script (scenario 1) exits 0 in one unattended run against the lab.
- **SC-002** — The not-found script (scenario 2) exits 0 in one unattended run against the lab.
- **SC-003** — Development checks are run once each, and their results go in the proof:
  - **The empty result**: `scope: object` on SQL01's computer object returns no `objects`, an `empty` block with `performanceRulesTargeting` 0, and the `scope: computer` hint (owner).
  - **The cap**: the happy-path call with `limit: 1` returns 1 counter, with `truncated` true and `totals.seriesMatched` above 1.
  - **The engine step**: `scope: computer` on SQL01's `master` database finds SQL01's computer, with `foundBy: containment`.
- **SC-004** — The proof identifies the scripts to regenerate results and the development-check outcomes. It states the model, the Claude Code version, the effective identity, the SDK reads chosen, and how long the fixture call took against the client's tool timeout. It marks these as unverified:
  - restricted roles;
  - a management server not at UTC+0, since sample times come back without a zone;
  - the cost on a large computer, an object set cut at 200, and a series read over more objects than SQL01's 32, which only the planning probe made;
  - clusters and virtual servers, which the lab lacks;
  - a series read or a freshness read that reaches its cap, and a counter with no sample in 24 hours, if the fixture has none;
  - groups as targets;
  - a part failing into `unavailable`;
  - malformed inputs;
  - the connection and missing-SDK failures, which story 003's verified result covers.
- **SC-005** — If the plan changes code that earlier stories use, such as moving story 009's object-set read, the build re-runs every earlier story's scripts, bringing up their fixtures first, as story 010's SC-005 does.

## Stop condition

The verdict (`proved`, `disproved` or `blocked`) is recorded once both scripts and the development checks have run. Timebox: one working day. The first blocking condition stops the work for a scope decision. Likely ones:
- either fixture series has no sample in the last 24 hours, so the lab isn't collecting it;
- no computer is found for SQL01\SSRS;
- the fixture objects or series no longer exist;
- the call takes longer than the client allows.

## Out of scope

- Reading samples or values beyond freshness. That is story 013's `scom_get_performance_data`.
- The configured side as a full list: every applicable collection rule, with or without data. It is only counted, for an empty result. Effective enabled state and overrides are out too.
- Diagnosing why a counter has no data.
- Ranking counters across a group or across computers.
- `topN`, and listing instances that SCOM doesn't collect.
- Data warehouse counters.
- Lookup by name; groups and distributed applications as a scope.
- Restricted-role identities, and clients other than Claude Code.

## Decisions

- 2026-11-19 (owner, before the outline pass): the four answers recorded under Clarifications.
- 2026-11-19 (owner, before the outline pass): the proposal stays until this story's plan moves its evidence into `research.md`, and is deleted then.
- 2026-11-19 (builder): the input is `objectId`, as in stories 007 and 009, with story 007's error texts.
- 2026-11-19 (builder): the named failure passes story 005's monitor alert ID, the likely mistake both earlier object stories test.
- 2026-11-19 (builder): three development checks: the owner's empty result, the cap, and the engine step, kept because 012-Q2 was answered as recommended. The limit and the engine step are behaviour this story introduces that the happy path doesn't reach.
- 2026-11-19 (owner): the clarify round waited until story 011 was proved, so it could use what 011's build taught. It ran one question at a time and finished on 2026-11-20.
- 2026-11-19 to 2026-11-20 (owner, clarify round, one question at a time):
  - the object set is capped at 200 objects, fixed, rather than story 009's 500, because each object costs this tool one series read;
  - when the top-level host isn't a computer, its containment parents are read, and a single computer among them is the computer, with `foundBy: containment`. The engine-step development check runs on SQL01's `master` database;
  - the shipped values are as proposed: `limit` 50 by default and 1 to 200, a fixed 24-hour freshness window, and 9,999 rows on each series read and each freshness read, each with one named definition (Principle V);
  - the story caches nothing, and a call has no time limit. Class lookups use the SDK's own configuration cache, as in stories 007 and 009;
  - the description names no tool that doesn't exist yet. Story 013 adds the pointer to `scom_get_performance_data` when that tool ships, a change to this story's code that brings story 013's re-runs.

  This round follows the owner's answers before the outline pass, so the spec has two clarification sessions where Principle III allows one, at the owner's request, as stories 010 and 011 recorded theirs.
- 2026-11-19 (builder, clarify round): beyond the cap, the requested object and the computer are always kept, so a cut result still covers what was asked for and its computer.
- 2026-11-20 (builder, planning):
  - the proposal was deleted with the plan, which holds its remaining evidence in research R14, as the owner decided before the outline pass;
  - the series are read in one `IN` read for the whole set, not one read per object (research R4). Read-only probes returned the same rows for sets of 32 and 200 objects, in about 0.1 seconds, against 21 ms per object for single reads. The owner had weighed the 200-object cap against a read per object;
  - a series read that reaches 9,999 rows sets `seriesCut`, and a freshness read that reaches its cap sets `samplesCut` (research R4 and R6);
  - each owner's class comes from its series rows' class ID, through the SDK's configuration cache (research R8);
  - `UnavailablePart` gains an optional object ID, which only this tool sets (research R10);
  - story 009's subtree walk moves to a shared class, so SC-005's re-runs apply (research R3 and R13);
  - the not-found script reads story 005's alert ID from story 005's file, as FR-008 says, and the recorder doesn't copy it (research R12).
- 2026-11-20 (owner, after planning): the object-set cap stays at 200, now that the series read is one read for the whole set rather than one per object.
- Left to planning, and settled in [research](research.md):
  - reusing story 009's `TimelineObjectSet.Read`: its walk moves to `Operations/Objects/ObjectSubtree.cs`, and each caller keeps its own cap (R3);
  - where each object's class comes from: its series rows' `MonitoringClassId` (R8);
  - the walk up the hosting chain: one level at a time, not shared with story 007's one-level read (R2);
  - the read of a top host's containment parents: one `GetRelationshipObjectsWhereTarget` read over `System.Containment`, one level, with the computers picked out by `IsInstanceOf` (R2);
  - how the fixture record is made: a read-only recorder, `Get-PerformanceCountersFixture.ps1` (R12);
  - whether one `IN` read can replace one read per object: it can (R4);
  - how a series read that reaches 9,999 rows is flagged: `seriesCut` (R4);
  - the names of the `unavailable` parts (R10), and the fixed texts of the description, the empty notes and the computer reasons ([tool contract](contracts/scom_list_performance_counters.md)).
