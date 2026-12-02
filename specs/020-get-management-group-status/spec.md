# Feature Specification — 020 · Get management group status

[Implementation plan](plan.md) · [Rerun instructions](proof.md)

**Input**: the owner's candidate [Get Management Group Status specification](../../docs/get-management-group-status-spec.md), specified as one story on 2026-11-20 at the owner's request. See the [plan](plan.md) for current alignment and fixture observations.

## Goal

An operator who calls `scom_get_management_group_status` gets, for every visible management server, its own stored health, whether SCOM can see its health service, its reported version and its open alerts by severity, and group-wide agent counts by availability, by stored health state and in maintenance, with availability and health counted apart, and with any part SCOM could not read named as unavailable rather than reported as zero. **Pass**: the compare check agrees value for value with an independent read of the servers, their open alerts and every agent's availability, stored health and maintenance, recorded just before and just after the run; the unavailable-agents check, under a lab write that makes the agent reads fail, gets the agent counts named unavailable while every server still agrees with the record and each observed zero is the number 0; and a call that names a server is rejected as an unsupported argument. **Fail**: anything else.

## Clarifications

### Session 2026-11-21 (the owner's answers to the clarify batch for stories 017–023, given 2026-11-20)

- Q: Is every failure in stories 017–023 `{ error }` in the result, or story 016's `isError` result with a `code` (X-Q1)? → A: `{ error }` in the result for every batch tool, as tools 001–013 return it.
- Q: May a story keep a third script for its named failure rather than fold it into check 2 (X-Q2, settles 020-Q8)? → A: Yes. Principle VI is to be amended so that each story keeps the candidate's two acceptance checks and adds its named tool failure as a third script. Here the candidate's own check 2, an unavailable agent read, is restored, and the call that names a server becomes its own script.
- Q: When may a fixture write to the lab (X-Q4, settles 020-Q7)? → A: Where a check needs it, and for the optional writes too. This story keeps story 006's maintenance fixture for check 1.
- Q: What does a healthy count mean (X-Q6)? → A: Both values are counted: health and availability are two separate sets of counts. The state counts go by stored health state, whatever the agent's availability, and the availability counts are `available` and `notAvailable`. The combined available-and-Healthy count is dropped; with X-Q13 the healthy count is `success`.
- Q: What is the severity-2 count called (X-Q7)? → A: Story 004's `Error`: `openAlerts.error` here, as drafted, and `openError` in story 021.
- Q: Which health words does the tool use (X-Q13)? → A: SCOM's SDK names everywhere in the batch: Success, Warning, Error and Uninitialized, with count keys `success`, `warning`, `error` and `uninitialized`. Shipped stories 007 and 011 keep their words.
- Q: Which alerts count as a management server's open alerts, and are they counts or rows (020-Q1)? → A: The host scope, the computer `Recursive` plus the watcher `OneLevel`, as open-alert counts by severity, with no rows.
- Q: Do agent counts come from capped Agent-class reads (route B) or the Administration sweep (route A) (020-Q2)? → A: Route B; route A stays the recorder's independent read.
- Q: Are the agents outside the healthy count one remainder, or broken down (020-Q3)? → A: Every state plus maintenance, not one remainder. With X-Q6 and X-Q13 the agent counts are `total`, `available`, `notAvailable`, `success`, `warning`, `error`, `uninitialized` and `inMaintenance`. That costs about four more capped reads, and the maintenance read is unprobed.
- Q: Are gateways dropped or reported (020-Q4)? → A: Dropped; the description says so.
- Q: Does the tool ship with a read bound (020-Q5)? → A: No bound.
- Q: When a scoped role is refused the server list, does the tool fall back to the ManagementServer class reader (020-Q6)? → A: No fallback: the servers are listed unavailable and the agents are still read.
- Q: Should decision 1 and the description say what the host scope leaves out (020-R1)? → A: No; as drafted, decision 1 cites SQL Server as a role the scope takes in.
- Q: Are the 2026-11-20 probe figures acceptable as recorded only in the spec (020-R2, for all seven specs)? → A: Yes, as recorded; the build re-records them.

### Owner decision on 21 November 2026

The project owner accepted the review’s guarded bulk Agent-class read (S1G). FR-006 incorporates that decision. The earlier answers above record the original design.

## Dependencies and assumptions

- **Story 007** (proved): its rule that a stored health value outside the known four is returned as its number in invariant text, and its `unavailable` `{ part, reason }` pattern, are reused ([007 research R9](../007-object-details/research.md#r9-health-words)). Its console health words (`ObjectOperations.Words`) are not: this story reports SCOM's SDK names (decision 7). The code is present in this worktree.
- **Story 012** (proved): its `objectId` on an `unavailable` part that belongs to one object (`UnavailablePart.ObjectId`, [012 FR-003](../012-list-performance-counters/spec.md#functional-requirements)) names the server here. The code is present.
- **Story 004** (proved): severities are named as its result names them (`Error`, `Warning`, `Information`; decision 11), and its whole-group alert count (`GetMonitoringAlertsCount`, in `AlertOperations.CountRaisedAtOrAfter`) is the count call used here. The code is present.
- **Story 006** (proved): its committed [maintenance fixture](../006-maintenance-overview/tests/Set-MaintenanceFixture.ps1) gives check 1 an agent in maintenance (decision 9), and its `InMaintenanceMode = 'True'` criteria is the maintenance count's (FR-006). `MaintenanceOperations` uses the agent reads' object reader, without a class or a cap.
- **Stories 014 and 015** (proved, merged): an installed tool must ship a bundled help entry ([014 FR-008](../014-offline-tool-help/spec.md)), and its root input schema is closed with unknown keys rejected before the handler ([015](../015-reject-unknown-arguments/spec.md)). The code is present. This tool has no inputs, so every argument is rejected.
- The batch uses structured `{ error }` results (decision 10) and the installed schema's MCP unknown-argument rejection.
- **Unverified assumptions**:
  - the alert-count criteria (FR-005) stand in for the host scope, the server's computer `Recursive` plus its watcher `OneLevel`. They matched on SCOM01 alone: 4 open and 12 in all (candidate), and 4 open, all Warning, by both routes (probe, 2026-11-20). `PrincipalName` selects what the computer hosts, while `Recursive` also follows containment. SCOM01's computer contains nothing it doesn't host (Q29 role mapping, `containedOnlyExtra=0`), but SQL01's computer reaches its SQL Server engine only by containment ([story 012](../012-list-performance-counters/spec.md#domain-handoff)), so on a server whose computer holds such a role the two may differ;
  - the original 2026-11-20 probe checked `MaxCount` with `MaxResultCount = 1` for the class, `IsAvailable = 'False'` and `IsAvailable = 'True' AND HealthState = 1`. The 2026-11-21 bulk-read review compared routes on four available agents and ran scaling checks to 438 objects. The corrected bulk route still needs evidence for null availability, non-zero `notAvailable` and `inMaintenance`, restricted roles and larger estates.
  - the `Microsoft.SystemCenter.Agent` class holds agents only: it held the lab's four agents and not SCOM01 itself (probe). Gateways and other roles are unproved;
  - the server row's own `HealthState` is decompiled as the health service's. This story reads the health service object's state directly; the two were equal in the lab, which never had them differ;
  - an open alert's severity is one of the three; no other value has been seen;
  - a scoped role: `GetAllManagementServers()` is an Administration read, expected to be refused with `UnauthorizedAccessEnterpriseManagementException`, while the object and alert reads may see less without an error. Only the administrator role has run any of them;
  - an agent in maintenance reads Uninitialized while available (Q26, one window on DC01); maintenance on an already gray agent is unverified;
  - an agent row's (route A) stored health is its agent's, not its computer's. They have not been seen to differ, and under story 006's fixture AGENT02's computer is in maintenance while its agent is not;
  - The selective Agent lookup fault requires a debugger attached to the test-owned host. The optimized Release build refused the assignment, leaving this fault check blocked.

## Domain handoff

- **Expert's starting reference** — the prototype's C37 all management servers, C37 all agents, C38 class reader, C15 object alert count and C03 object alerts, validated on SCOM 2022 as an administrator, and the Q27 user story. The console's nearest views are Administration → Management Servers (health state and version) and the Monitoring workspace's Operations Manager agent state views. The candidate's [SCOM notes](../../docs/get-management-group-status-spec.md#scom-notes-for-performance-and-reliability) settle the reads, the cost and what gray and maintenance mean. A read-only probe on 2026-11-20 repeated the facts below: `GetAllManagementServers()` took 659 ms in a fresh process, the watcher read 97 ms, each alert count 6–28 ms and each agent read 46–109 ms. The owner accepted the probe's figures as recorded, and the build re-records them (decision 12).
- **Fixture** — the candidate's [suggested lab fixture](../../docs/get-management-group-status-spec.md#suggested-lab-fixture), with two lab writes: story 006's maintenance fixture for check 1 (decision 9) and check 2's write:
  - *Servers*: every management server row that is not a gateway (SCOM01 in this lab), read-only.
  - *Agents*: every agent, with at least one available, in maintenance and Uninitialized. Story 006's fixture script, a lab write by a committed script, puts SQL01's computer into `Recursive` maintenance and AGENT02's into `OneLevel` maintenance for two hours. Only SQL01's agent goes into maintenance: AGENT02's `OneLevel` window flags its computer alone ([006 research R1](../006-maintenance-overview/research.md#r1-the-scan-every-flagged-object-default-query-options)). Record once SQL01's agent reads Uninitialized (about two and a half minutes, story 007), and end the windows with `-End` after the three scripts, before any re-run under SC-005: stories 012 and 013 need SQL01 out of maintenance, and story 018's fixture group, the Reporting Services group, very likely holds SQL01's Reporting Services objects, which read Uninitialized in maintenance. Re-run story 018 only once its group meets its fixture criterion again. A gray agent is not required: the prototype's Q05 run stops an agent's health service, which other lab users notice and which needs a reserved slot.
  - *Unavailable agent reads*: alter only the Agent class lookup in the test-owned host after reading the servers, watchers and alert counts. Compare a fresh healthy session after the fault.
  - *The record*: a read-only recorder the plan adds writes `tests/fixtures/local/expected-management-group-status.json` just before the run and compares a second record just after it. For each non-gateway server row: its display name, principal name, computer and health service IDs and `Version`; its health service object's stored state and availability, read by ID as story 007 does; its watcher; and its open alerts read per ID with C03 (the computer `Recursive`, the watcher `OneLevel`, resolution state other than 255), joined by alert ID and counted by severity. For each agent row of `Administration.GetPartialAgentManagedComputers()` (the candidate's route A, a second route to the same population): its `IsAvailable` and stored health, read separately and classified by FR-006, and its agent object's stored state and maintenance flag, read by `HealthServiceId` as story 007 does. The plan adds the definition to `tests/fixtures/README.md`, and the fixture scripts that make and undo check 2's lab write.
- **Expected result** — Compare each visible non-gateway server, its watcher-scoped alert counts and all agent buckets to the independent record. Preserve numeric zeroes. Under the qualified maintenance fixture the selected agent contributes independently to availability, stored health and maintenance. The selective lookup failure omits only `agents` and reports its observed reason while returning the recorded servers.
  - A call with a `managementServer` argument gets story 015's unknown-argument rejection naming that key.
- **Likely mistake**:
  - *The computer's health is not the server's.* A management server object in Error rolled up to its host computer in Q27's write run, so the computer's state says nothing about the machine. The tool reports the management server's own object, its health service.
  - *SDK words, not the console's.* States are SCOM's SDK names. `scom_get_object` (story 007) shows the same states in the console's words, so Success there is Healthy, Error is Critical and Uninitialized is Not monitored.
  - *Gray is availability, not health.* When Q05 stopped AGENT02's health service, it went not available while its stored health stayed Success. Availability and health are counted apart, so such an agent is counted in both `notAvailable` and `success`. The heartbeat alert on the watcher is a signal, not the gray flag, and an availability record's last-modified time is never "gray since".
  - *Maintenance is neither gray nor Success.* An agent in maintenance is available and Uninitialized, so it is counted in `available`, `uninitialized` and `inMaintenance`, never in `success`.
  - *A reported version is not a rollup.* D07 matched `10.22.12369.0` to the documented 2022 UR4 server build, but SCOM names no patch for a server and the tool maps none. The database version is not the release.
  - *No open alerts is not proof of health,* and the counts take in every role the server's computer hosts, not only the management server.
  - *A filter the tool doesn't have.* "What's wrong with MS02?" or "how many agents report to MS02?" cannot be narrowed: the tool takes no input, and agent counts are group-wide. Passing a server's name is rejected, not answered for the whole group.
  - *A missing count is not zero.* A part SCOM could not read is left out and named in `unavailable`; an observed zero is the number 0.

## User Scenarios & Testing

1. **Servers and agents** (the candidate's check 1) — Given story 006's maintenance fixture in place and the record, when the compare script calls `scom_get_management_group_status` with no input, then the result has no `error` and no `unavailable`; `managementServers` lists exactly the recorded non-gateway servers in FR-004's order, each with its recorded display name, computer and health service IDs, state, availability, reported version and three open-alert counts; and `agents` equals the record's eight counts, with SQL01's agent counted in `available`, `uninitialized` and `inMaintenance`, not in `success`.
2. **An unavailable agent read** (the candidate's check 2) — Given the same record and check 2's lab write in place, when the agents-unavailable script calls with no input, then the result has no `error`; `agents` is left out, and `unavailable` lists `agents` alone, with no `objectId` and the failure's message as `reason`; `managementServers` equals the record's, server for server and field for field; and each count the record holds as zero (SCOM01's `openAlerts.error` and `openAlerts.information`, as probed) is present as the number 0, not left out. The lab write is undone after the run.

   The debugger attempts to substitute a missing name for the Agent class. Check the observed lookup failure, preserved server data and successful fresh-session read.
3. **A server filter** (this story's named failure, a third script under the Principle VI amendment) — Given the record, when the server-filter script calls with `managementServer` set to the recorded server's display name, then the call returns story 015's unknown-argument rejection naming `managementServer` and no accepted keys, with no `managementGroupStatus`.

## Functional Requirements

- **FR-001** — The server exposes `scom_get_management_group_status`, titled "Get management group status": read-only, idempotent, not open-world, with structured content. Its description is fixed text with no SCOM text and ends with story 014's help hint. It says:
  - for each management server it reports the server's own stored health (its health service, not its computer), whether SCOM can see that health service, the version SCOM reports and its open alerts by severity on the server's computer, everything the computer hosts and the server's health service watcher;
  - gateways and resource pools are not included;
  - agent counts are group-wide: the total, available and not available (gray), each stored state whatever the availability, and in maintenance. Availability and health are counted apart, so a gray agent can be counted as Success, and an agent in maintenance reads Uninitialized while available;
  - it takes no input; open alerts are counts, listed by the alert tools; health is as SCOM stored it, in SCOM's SDK names (Success, Warning, Error, Uninitialized);
  - a part SCOM could not read is named in `unavailable` and left out, never reported as zero.

  It has a bundled help entry, and story 015's closed schema and unknown-argument rejection apply unchanged.
- **FR-002** — Inputs: none. There is no limit, filter or name lookup (decision 5). Any argument is rejected by story 015 before the handler runs.
- **FR-003** — The reads, from the candidate's SCOM notes, inside the `UseManagementGroup` callback, at most 9 + 3 × (servers) in all:
  1. the servers, with one `Administration.GetAllManagementServers()`. Rows with `IsGateway` true are dropped (decision 4). For each other row the copy takes `Id` (the host computer's ID), `DisplayName`, `PrincipalName`, `Version` and, from `HostedHealthService`, its `Id`, `HealthState` and `IsAvailable`, which arrive with the row. No `GetSummary()` pre-count, no settable member (reading `HeartbeatInterval` and the rest fills a process-wide settings cache), and no database version;
  2. the watchers, with one read of `Microsoft.SystemCenter.HealthServiceWatcher` instances whose `Name` is in the rows' health service IDs (a watcher's `Name` is its health service's ID), each matched to its server by that ID;
  3. the open-alert counts, with three `OperationalData.GetMonitoringAlertsCount(MonitoringAlertCriteria)` per server (FR-005);
  4. the agent counts from `Microsoft.SystemCenter.Agent` using the size-dependent reads in FR-006. The broader HealthService class also holds management servers.

  The server read, the watcher and alert reads, and the agent reads are guarded separately, as the candidate advises (FR-004 to FR-007). No read takes a value from a name lookup: every ID and principal name comes from the server row or its watcher, because an unknown ID counts 0 with no error. Classes come from the SDK's `CacheMode.Configuration` cache. Nothing is cached by this story: health, availability and alerts are read on every call, and with no cache of its own the story has nowhere to set the cache-dirty flag (story 010, FR-010).
- **FR-004** — The servers:
  - `managementServers` lists every non-gateway row, sorted by display name (ordinal, ignoring case), then computer ID text;
  - each row is `{ "displayName", "computerId", "healthServiceId", "state", "isAvailable", "reportedVersion", "openAlerts" }`;
  - `state` is the health service object's stored state, in SCOM's SDK names, `Success`, `Warning`, `Error` and `Uninitialized` (decision 7), and any other value as its number in invariant text, story 007's rule. It is never the host computer's state;
  - `isAvailable` is the health service's `IsAvailable`. False means SCOM cannot see that health service, not that the server is down;
  - `reportedVersion` is the row's `Version` as SCOM gives it, left out when SCOM has none. No rollup name is derived from it;
  - a row without a health service (not observed) keeps its name, computer ID and version; its other fields, `openAlerts` among them, are left out, and `unavailable` lists `managementServers` with that server's computer ID as `objectId`, while the list itself is kept.
- **FR-005** — Open alerts (decision 1):
  - `openAlerts` is `{ "error", "warning", "information" }`, counting the server's open alerts of each severity, as story 004 names them (decision 11). Open means a resolution state other than 255 (Closed), custom states included;
  - the scope is the server's host: alerts on its computer or on anything the computer hosts, and alerts on its health service watcher (`OneLevel`), which a watcher group hosts. On SCOM01 the hosted set is the computer's `Recursive` scope; elsewhere `Recursive` may also reach objects the computer only contains (unverified assumptions);
  - each count is one server-side count with the criteria `ResolutionState != 255 AND Severity = <n> AND (PrincipalName = '<the row's principal name>' OR MonitoringObjectId = '<the watcher's ID>')`, where `<n>` is 2 for `error`, 1 for `warning` and 0 for `information`, and any single quote in a value is doubled. It counts each alert once and reads no alert row. Per-ID counts are never summed, because scopes overlap;
  - the three counts are separate reads, not a snapshot;
  - a server with a health service whose watcher is not found, or one of whose counts throws, has no `openAlerts`, and `unavailable` lists `openAlerts` with that server's computer ID as `objectId`. A watcher read that throws leaves out every server's `openAlerts`, and `unavailable` lists `openAlerts` once, with the failure's message and no `objectId`. A count is never taken from part of the scope.
- **FR-006** — Agents (decisions 2 and 3):
  - `agents` is `{ "total", "available", "notAvailable", "success", "warning", "error", "uninitialized", "inMaintenance" }`: availability and stored health are counted apart over the same agents, as story 018 counts its members;
  - first obtain the visible Agent-class `total` from a buffered `GetObjectReader<PartialMonitoringObject>` with `MaxResultCount = 1`, using its `MaxCount`. Use this same total when selecting the route and reporting the result.
  - for at most 1,500 agents, enumerate `GetObjectReader<PartialMonitoringObject>(agentClass, ObjectQueryOptions.Default)` once. Tally stored health, maintenance and availability from those scoped rows. The SDK exposes a null availability as `IsAvailable == true`. Count `IsAvailable IS NULL` separately on the same Agent class and subtract it from the true tally, so agents with missing availability contribute to neither bucket.
  - for more than 1,500 agents, use the capped class counts for `IsAvailable = 'True'`, `IsAvailable = 'False'`, `HealthState = 1`, `HealthState = 2`, `HealthState = 3` and `InMaintenanceMode = 'True'`. Each count uses the buffered reader's `MaxCount` with `MaxResultCount = 1`. The initial class count supplies `total`.
  - `uninitialized` is `total` minus `success`, `warning` and `error`: agents whose stored state is Uninitialized, maintenance included, and any agent with no stored state;
  - the four state counts go by stored health, whatever the availability, in SCOM's SDK names (decision 7), and sum to `total`. `available`, `notAvailable` and `inMaintenance` are flags outside that sum: a gray agent that keeps Success is counted in `success` and `notAvailable`, and an agent in maintenance in `available`, `uninitialized` and `inMaintenance`. An agent with no availability record is in neither `available` nor `notAvailable`;
  - reads can observe changes between calls. If the bulk row count differs from the initial count, a derived count would be negative, or the availability counts together exceed `total`, leave `agents` out and identify the changed population in `unavailable`. If any required agent read throws or is refused, leave `agents` out and list the failure’s message in `unavailable`. Keep the independently observed server status (decision 5).
  - no agent row, name or per-server breakdown is returned.
- **FR-007** — The result holds exactly one of `managementGroupStatus` or `error`. Null fields are left out. `managementGroupStatus` is `{ "managementServers", "agents", "unavailable" }`:
  - a part that could not be read is left out, never returned empty or as zeros, save FR-004's row without a health service, and `unavailable` lists `{ "part", "objectId", "reason" }`, as story 012 lists its parts, with `part` `managementServers`, `openAlerts` or `agents`. `objectId` is the server's computer ID when the part is one server's, and is left out otherwise. `reason` is the failure's message, as data, or the fixed sentences of FR-004 to FR-006, and never carries the server's name. `unavailable` is left out when every read succeeded;
  - when the server read throws, is refused or returns no non-gateway row (every management group has at least one management server), `managementServers` is left out, `unavailable` lists it, no watcher or alert read is made, and the agent counts are still read (decision 6);
  - server names and failure messages are SCOM text, returned only as data.
- **FR-008** — Failures are `{ "error": "<text>" }` in the result, as tools 001–013 return them, and none is an MCP error except story 015's rejection (decision 10):
  - any argument returns story 015's unknown-argument rejection, naming it, before SCOM is reached;
  - a connection failure or missing SDK returns an `error` as the other tools do;
  - once connected, a failed or refused read is listed in `unavailable` (FR-007), never reported as an `error` or as zero.
- **FR-009** — The three scripts are `specs/020-get-management-group-status/tests/test-management-group-status-compare.ps1`, `test-management-group-status-agents-unavailable.ps1` and `test-management-group-status-server-filter.ps1`. They run through `tests/Invoke-McpTest.ps1` unchanged, decide from structured results only, compute expectations from `tests/fixtures/local/expected-management-group-status.json`, and save passing summaries under `specs/020-get-management-group-status/tests/results/`. The fixture scripts the plan adds make and undo check 2's lab write (Domain handoff).

## Success Criteria

- **SC-001** — The compare script (scenario 1) exits 0 in one unattended run against SCOMLAB.
- **SC-002** — The agents-unavailable script (scenario 2) exits 0 in one unattended run against SCOMLAB, with check 2's lab write in place.
- **SC-003** — The server-filter script (scenario 3) exits 0 in one unattended run against SCOMLAB.
- **SC-004** — The proof records the client version, model and effective identity, and check 2's lab write and its undo, and, as the candidate asks, the end-to-end time of a first (cold) and a following call in one host process with the time of each read: servers, watchers, each alert count and each agent read. It marks as unverified: restricted roles and a refused server list; a failed watcher read, a failed alert count, any failed agent read check 2's lab write does not provoke, a missing watcher or health service and agents changing between reads; a server whose computer contains objects it doesn't host; a gray agent, unless the record has one; an agent in Warning or Error, and an agent with no availability record or no stored state; a server not in Success or not available; Error and Information alerts on a server, unless recorded; gateways and any multi-server watcher scope beyond the number independently recorded; an estate above the lab's size; and the connection and missing-SDK failures.
- **SC-005** — If the build changes code an earlier story uses, such as to share story 007's `unavailable` part, story 004's alert count or story 006's maintenance criteria, it re-runs every earlier story's scripts with their fixtures brought up, after story 006's windows are ended (Domain handoff, *Agents*), as story 011's SC-005 did. Otherwise the proof says no shared code changed.

## Stop condition

Record the verdict once all three scripts have run. Timebox: one working session. The first blocking condition stops the work: the Principle VI amendment has not landed; the lab is unreachable; story 006's fixture cannot be set, or at recording no agent is available, in maintenance and Uninitialized, or an agent row's stored health differs from its agent object's; no lab write the plan finds makes the agent reads fail while the server, watcher and alert reads succeed; the records taken just before and just after the run differ on two runs in a row (SCOM raises alerts on its own servers); or the fixture call takes longer than the client's tool timeout. A server's alert counts that differ from its recorded per-ID read fail check 1, and the verdict is then `disproved`, not blocked.

## Out of scope

- Gateways, resource pools and their members, and pool health (Q27).
- Agent counts per management server (the candidate's Q27 follow-up), agent rows or names, gray-agent investigation (Q26) and pending agents.
- Alert rows, names or details, and alerts outside a server's host scope.
- Contributing monitors and the health tree; the host computer's own health; a server's maintenance state.
- Management group facts: name, database version, edition, licence; patch or rollup names, and the Self-Maintenance pack's WinRM patch read.
- Availability history, heartbeat times and "gray since".
- Inputs of any kind: limits, filters, lookup by name.
- Agentless computers and network devices.
- Any write by the tool, including resetting health or approving agents. The lab writes are fixture setup, never a tool path.
- A fallback route for a scoped role (the ManagementServer class reader), restricted-role proof, a state cache and data warehouse data.
- An overall verdict on the management group's health (Q27 never gives one), and a read time.

## Decisions

Owner decisions, answered 2026-11-20 in the clarify batch for stories 017–023 and recorded on 2026-11-21 (see [Clarifications](#clarifications)). Decisions 1 to 6 keep the numbers of the provisional builder decisions they replace: the owner confirmed 1, 2, 4, 5 and 6, and changed 3.

1. **Server alerts** — Owner, 2026-11-20 (020-Q1, and 020-R1 for its example), confirming the provisional pick: the host scope, the server's computer `Recursive` plus its watcher `OneLevel`, not the management server object alone, returned as open-alert counts by severity per server with no alert rows; operators list them with the alert tools. It takes in other roles on the machine, such as SQL Server, which an operator checking the server wants to see. One criteria per server and severity counts each alert once without fetching rows; it matched the per-ID scopes on SCOM01 (probe).
2. **Agent counts route** — Owner, updated 2026-11-21. Use the guarded bulk Agent-class reader in FR-006. Keep the class-scoped capped counts for groups above the guard. The Administration sweep is the recorder’s independent comparison.
3. **Agent counts** — Owner, 2026-11-20 (020-Q3 with X-Q6 and X-Q13), changing the provisional `healthy` (available and Healthy) and its one `availableNotHealthy` remainder: availability and stored health are two separate sets of counts over the same agents, as in story 018. `agents` holds `total`, `available` and `notAvailable`, every stored state, `success`, `warning`, `error` and `uninitialized`, and `inMaintenance`. A gray agent that keeps Success counts in both `success` and `notAvailable` (Q05), and an agent in maintenance in `available`, `uninitialized` and `inMaintenance` (Q26). The combined available-and-Success count is dropped. The approved counting routes are in FR-006.
4. **Gateways** — Owner, 2026-11-20 (020-Q4), confirming the provisional pick: out of scope for the first release. Rows with `IsGateway` true are dropped and the description says so. The lab has no gateway, so their health and availability are unproved.
5. **Bounds** — Owner, updated 2026-11-21. The operator can request counts for a group of any size. The internal 1,500-agent guard selects the bulk or capped route. A failed agent read leaves server status available and is reported under `unavailable`.
6. **Non-administrator roles** — Owner, 2026-11-20 (020-Q6), confirming the provisional pick: no fallback route. A refused server list, or an empty one, is `managementServers` in `unavailable`; the agent counts are still read.
7. **Health words** — Owner, 2026-11-20 (X-Q13): SCOM's SDK names, `Success`, `Warning`, `Error` and `Uninitialized`, for a server's `state`, and the agent state count keys `success`, `warning`, `error` and `uninitialized`, as every batch tool reports them. Story 007's console words are not used here; shipped stories 007 and 011 keep theirs.
8. **Checks** — Owner, 2026-11-20 (X-Q2, settling 020-Q8): the candidate's two checks stay checks 1 and 2, and check 2 is the candidate's own: an unavailable agent read, with the agent counts named unavailable, server status kept and observed zeros told apart from missing counts. The call that names a server, this story's real failure on the tool path, is its own third script (scenario 3): a tool with no input has no failure of its own except the closed schema this story gives it, and the call is the likely mistake. This rests on the Principle VI amendment (Dependencies). The owner did not name check 2's route; it is a lab write, a builder decision below, because the lab has no read-only route.
9. **Maintenance fixture** — Owner, 2026-11-20 (X-Q4, settling 020-Q7): check 1 keeps story 006's committed maintenance fixture, a lab write, so that `uninitialized` and `inMaintenance` are not zero and an implementation that counts an agent in maintenance as Success fails. Its windows end after the three scripts, before any re-run (Domain handoff).
10. **Errors** — Owner, 2026-11-20 (X-Q1): every failure is `{ error }` in the result, as tools 001–013 return it, not story 016's `isError` result with a `code`.
11. **Severity names** — Owner, 2026-11-20 (X-Q7), confirming the draft: the `openAlerts` keys follow story 004's severity names, `error`, `warning` and `information`, and story 021 names its severity-2 count `openError` to match.
12. **Probe figures** — Owner, 2026-11-20 (020-R2, for all seven specs): the 2026-11-20 probe's timings and lab values are accepted as recorded in this spec, and the build re-records them.

Builder decisions (2026-11-20, specification):

- `state` comes from the server row's health service object, not from the row's own `HealthState`, whose source is decompiled, nor from the computer, whose state rolls up the role's (Q27). The two values were equal in the lab (probe). It is named `state`, as story 018's rows name it, because story 007's `health` is an object holding `state`.
- The counts are named `notAvailable`, as story 018 names its flag, because `unavailable` lists parts that failed to read (stories 007, 011 and 019).
- `openAlerts` has one field per severity and no total: each count is SCOM's own, and none is derived from another, as the [SCOM overview candidate](../../docs/get-scom-overview-spec.md#scom-notes-for-performance-and-reliability) advises. The keys follow story 004's severity names (decision 11).
- A gray agent is not built: the Q05 run disturbs other lab users, and a non-zero `notAvailable` stays unverified.
- The candidate's `MonitoringObjectId IN ('<computer>','<health service>','<watcher>')` shape counted 4 open and 9 in all, which is the three objects' `OneLevel` scopes, not the host scope (12 in all). Only the `PrincipalName` or watcher shape matches the host scope.

Builder decisions (2026-11-21, recording the clarify answers):

- Check 2's unavailable agent read is reached by a lab write, made just before check 2 and undone after it (decision 8): the owner kept the candidate's check 2 (X-Q2) and allowed fixture writes (X-Q4), and the lab has no read-only route to it (scenario 2). No such write has been tried; the plan finds one and shows at recording that it makes the agent reads fail while the server, watcher and alert reads succeed. If none does, the work stops (Stop condition).
- `uninitialized` includes agents with no stored state. Apply FR-006’s consistency checks before reporting the counts.
- Both counting routes preserve missing availability as specified in FR-006.
- Count maintenance on the Agent object. Under story 006’s fixture, AGENT02’s computer is in maintenance and its agent is outside maintenance.

## Bulk-read review and owner decision (2026-11-21)

The owner asked for a better way to fetch all agent states than one capped read per count. A read-only lab review on 2026-11-21 (4 agents, plus 438-object scaling runs) measured, with identical counts on every route:

| Route | Reads | Warm median | Cold |
|---|---|---|---|
| Drafted FR-006: 7 capped count reads | 7 | 275 ms | 285–314 ms |
| S1G: class count, then one `GetObjectReader<PartialMonitoringObject>(agentClass, ObjectQueryOptions.Default)` tallied in code when the count is at or below about 1,500, else the drafted reads | 2 | 86 ms | 101–114 ms |
| Route A (Administration sweep) plus an `InMaintenanceMode` count | 2 | 32 ms | 45–50 ms |

The verifier recommended S1G for the Agent class’s permission and scoping semantics and the maintenance flag on the same rows. The faster Administration sweep requires agent-enumeration privileges and can produce a different scope from the maintenance count.

The project owner accepted S1G on 2026-11-21. The 86 ms median above covers the two reads that were measured. The additional null-availability correction in FR-006 was outside that measurement. Measure the complete route in the build. Non-zero `notAvailable` and `inMaintenance` counts, estates above the 438-object scaling runs and restricted roles still need evidence. The server and watcher reads stay as drafted (74 and 51 ms warm in the review).
