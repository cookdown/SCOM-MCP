# Feature Specification — 023 · Get object health tree

[Implementation plan](plan.md) · [Rerun instructions](proof.md)

**Input**: the owner's candidate [Object Health Tree specification](../../docs/object-health-tree-spec.md), specified as one story on 2026-11-20 at the owner's request. The candidate holds the SCOM performance and reliability evidence; this spec carries forward only what decides the design.

## Goal

An operator who asks why an object is Warning or Error gives `scom_get_object_health_tree` the object's ID and gets its stored health, when it was read, and each path of Warning and Error monitors from its top monitor down through aggregate roll-ups and across dependency roll-ups to the deepest one observed, every step naming its object, monitor, kind and stored state, at most 25 nodes by default, with every branch the walk did not finish marked as cut, never as healthy or as the deepest. **Pass**: the first check's nodes and path agree node for node with an independent walk of the fixture's Warning and Error monitors recorded just before the run; with a node limit that stops above the known leaf, the result marks the cut and claims no deepest node on that branch; and the separate script confirms the exact not-found error for a known alert ID. **Fail**: anything else.

## Dependencies and assumptions

- **Story 007** (proved): its object load (`GetObject<PartialMonitoringObject>` with a fresh `ObjectQueryOptions`, `ObjectNotFoundException` meaning no object), its `GetStateHierarchy()` read, its not-found and malformed-ID texts, story 004's UTC time rule and its `unavailable` `{ part, reason }` pattern are reused ([007 research R1](../007-object-details/research.md#r1-the-object-load), [R5](../007-object-details/research.md#r5-aggregates-and-history), [R9](../007-object-details/research.md#r9-health-words)). Story 007 left the tree below the aggregates out of scope. Update `scom_get_object` next-step guidance and bundled help to point to this tool, preserving its result and health words. The code is present in this worktree.
- **Story 009** (proved): its batched object read, `GetObjectReader<PartialMonitoringObject>(ICollection<Guid>, …)` ([TimelineStateChanges.cs](../../src/CookdownCommunity.Scom.Mcp.Adapter/Operations/Timeline/TimelineStateChanges.cs)). The code is present.
- **Stories 014 and 015** (proved, merged): an installed tool must ship a bundled help entry ([014 FR-008](../014-offline-tool-help/spec.md)), and its root input schema is closed with unknown keys rejected before the handler ([015](../015-reject-unknown-arguments/spec.md)). The code is present.
- The tool uses structured `{ error }` and existing MCP unknown-argument rejection. Story 021 supplies raw-number validation and story 020 is a precedent for separately measuring its guarded Agent count/status route. Neither provides a health tree traversal.
- **Unverified assumptions**, carried from the candidate:
  - every figure comes from SCOMLAB (one management server and four agents) as an administrator. Wide groups, distributed applications and a large estate are unmeasured, and a restricted role may silently miss members it cannot see;
  - `GetExternalStateHierarchies()` on a dependency node already in hand, including a nested one in a member sub-tree, returns the same members as reloading the object: checked on one node (the candidate's probe);
  - "No state data found" from the tree read is documented, not reproduced;
  - which Warning or Error children set a parent's state, and a BestOf or Percentage roll-up staying Success above unhealthy members, are unobserved. Runtime member treatment is observed only for WorstOf with both member settings unset, and an unavailable member's stored state not at all;
  - the batched monitor-definition read was timed for up to 154 IDs, not for the larger candidate set a hop may inspect to sort the retained prefix.

## Domain handoff

- **Expert's starting reference** — the prototype's C12 monitor state tree, C12 dependency member states and C12 roll-up settings, validated on SCOM 2022 as an administrator, and the Q04 user story with its traversal research. The console's equivalent is Health Explorer, which prunes on stored state the same way. The candidate's [SCOM notes](../../docs/object-health-tree-spec.md#scom-notes-for-performance-and-reliability) settle the reads, the pruning, the batching, the node key and the failure modes. A read-only probe on 2026-11-20 walked the fixture below in two state reads (the tree, 19 to 39 ms, and one dependency read, 40 ms), one definition read (4 monitors, 32 to 55 ms) and one object read (1 object, 38 ms), reading the facts once after the walk. The accepted per-hop design may split that definition batch across cold hops, with hits reused on a warm call.

**Selected fixture.** The planned root is synthetic Computer02 in `Cookdown.Lab.Fixtures`, with the exact identity and hosted OS to be qualified on the assigned lab. Its fixture MP declares a prospective path from computer EntityState to computer AvailabilityState, ComputerFromOperatingSystem (WorstOf), hosted OS AvailabilityState and the OS unit SdkEventHealth. Qualify the relationship and guard a single event 9101 against the exact hosted OS. Event 9100 restores the owned Success baseline and auto-resolves the fixture alert. Verify the live path and verified restoration on the assigned group.

- **Historical read-only comparison** — DC01 was the candidate's [read-only fixture](../../docs/object-health-tree-spec.md#suggested-lab-fixture) recorded on 2026-11-20. The following observations describe that dated baseline and its original prototype output, which used story 007 health words. The selected 023 fixture is Computer02.
  - *Root*: DC01's Windows Computer, `DC01.scomlab.test` (`2bb0f44d-6018-e231-bbca-442d35b6fb8c`, story 007's host). Its Warning comes from the AD pack's DNS servers monitor on story 007's domain controller role, held by the lab's single DNS server ([lab step 6](../../tests/fixtures/lab/README.md#setting-up-a-new-lab), not scripted), which stories 005, 007 and 008 rely on too.
- **Historical path observation** (2026-11-20):
  - Full path: `object` `DC01.scomlab.test`, `state` Warning, not in maintenance, available; `complete` true; five nodes, all Warning:
    1. `System.Health.EntityState` (aggregate, WorstOf) on the computer;
    2. `System.Health.ConfigurationState` (aggregate, WorstOf) on the computer;
    3. `Microsoft.Windows.Computer.WindowsComputerRole.ConfigurationRollup` (dependency, WorstOf, member unavailable `Error`) on the computer, `memberCount` 2;
    4. `System.Health.ConfigurationState` (aggregate, WorstOf, node 2's monitor) on the domain controller role (`ae7885dd-31dc-970e-14c9-fe77890656c3`, display name `DC01`, path `DC01.scomlab.test`);
    5. `Microsoft.Windows.Server.2016.AD.Configuration.NetworkAdapters.DNS.Monitor` (unit) on the role.

    `paths` holds one path, nodes 1 to 5, ending `deepest`, and `memberObjects` holds the role. The roll-up's other member (`5ea34941-d481-4820-b081-97ef7d226200`) is Healthy and is not listed.
  - With `limit: 3`: nodes 1 to 3 would be kept. Node 3's read would be skipped, so it would have no `memberCount` and would be cut for `nodeLimit`. `paths` holds nodes 1 to 3 ending `cut`, `complete` is false, and there are no `memberObjects`.
  - Story 005's alert ID: `{ "error": "No object has ID <id>." }`.

- **Likely mistake**:
  - *An alert ID for an object ID.* As in story 007: pass the alert's `source.id`, not its `id`. Alerts stay a separate query.
  - *The deepest node is not "the cause".* Every Warning or Error child is listed and none is labelled the cause: which children set a parent's state is unverified. Several paths mean several unhealthy branches.
  - *Cut is not healthy, and not the end.* A path that ends `cut` stops at the last node the walk observed. What lies below is unknown, not healthy and not empty, and that node is not the deepest contributor. `complete` false indicates a cut or missing required facts.
  - *A Success roll-up is not opened.* Only Warning and Error nodes are followed. A BestOf or Percentage roll-up (39 and 21 of the lab's 309 dependency monitors, and 7 of its 209 aggregates BestOf) can stay Success above unhealthy members or children, and those are not shown. For a dependency, ask about the member's object directly.
  - *Uninitialized does not qualify for expansion.* An object in maintenance reads Uninitialized after a lag that varies: 75 to 103 s for a disk in the candidate's run, about two and a half minutes in story 007 (145 to 166 s for DC01's computer in the prototype's Q26 run). A WorstOf parent then ignores it. `inMaintenance` and `isAvailable` are separate object facts, as in the console.
  - *Stored, not live.* States are SCOM's stored values at `readAt`. They land 17 to 26 s after their event and can disagree with their children: a roll-up at the end of a `deepest` path means its children or members read otherwise. The tool never recalculates.

## User Scenarios & Testing

1. **Complete path**. Pass Computer02's object ID alone. Require no error or unavailable parts, complete true, and an exact match with an independent recording of root and member facts, ordered object/monitor keys, kinds, states, parents, roll-up policy, dependency counts and first-parent paths. Require the recorded Error leaf on its hosted OS.
2. **Cut path**. Pass the same ID and a JSON integer limit equal to the recorded dependency node's position. Require complete false, the recorded BFS prefix and states, no nodes reached solely below that unread dependency, and a path ending cut at that dependency. Require cut.code nodeLimit and cut.reason exactly “The node limit was reached.” No unread dependency has memberCount. No cut node ends a deepest path.
3. **Known alert ID**. A separate script passes story 005's independently recorded monitor alert ID as objectId. Require exactly the structured error “No object has ID <id>.” with no objectHealthTree or MCP error. An operator who starts with an alert uses its source.id for the tree.

## Functional Requirements

- **FR-001** — The server exposes `scom_get_object_health_tree`, titled "Get object health tree": read-only, idempotent, not open-world, with structured content. Its description is fixed text with no SCOM text and ends with story 014's help hint. It says:
  - it explains why an object is Warning or Error: from the object's top monitor it follows Warning and Error monitors down through aggregate roll-ups and across dependency roll-ups to member objects, and lists each path to the deepest Warning or Error monitor observed;
  - it takes an object's ID, such as an alert's `source.id`, not the alert's own `id`;
  - Success and Uninitialized monitors are neither listed nor followed, so a roll-up that stays Success is not opened;
  - states are SCOM's stored states at `readAt`, never recalculated, and no listed monitor is labelled the cause;
  - `complete` false means a branch was cut or required facts were missing. A path that ends `cut` stops at the last node observed, and what lies below it is unknown;
  - at most `limit` nodes are kept, 25 by default and up to 200.

  It has a bundled help entry, and story 015's closed schema and unknown-argument rejection apply unchanged. Update `scom_get_object`'s next-step description and bundled help to point to the new tool. Preserve its result and health words.
- **FR-002** — Inputs. No other input exists.

  | Input | Required | Rule |
  |---|---|---|
  | `objectId` | yes | The object's GUID, for example an alert's `source.id`. |
  | `limit` | no | The most nodes kept, the root included. When omitted or null, the **default is 25**. A caller may pass a JSON integer from **1 to 200**. After unknown-key rejection, validate the original token before numeric binding as story 021 does. |

  The default and maximum are product policy, not verified technical limits. Each has one named definition in the owning code, used wherever it is enforced or described: validation, error message, tool description and help entry.
- **FR-003** — The reads, from the candidate's SCOM notes, inside one `UseManagementGroup` callback:
  1. the object, as story 007 loads it;
  2. its stored tree, with one `GetStateHierarchy()` on that object, as story 007 calls it, never the obsolete `GetMonitoringStateHierarchy()`. Every node belongs to the object, and dependency nodes are leaves;
  3. for each dependency node FR-004 follows, one `GetExternalStateHierarchies()` on that node's `ExternalRollupMonitoringState`, the node already in hand, never reloading the object or its tree. It returns one sub-tree per member, rooted at the member monitor, Success members included, and an empty list when there are none. A dependency node in a member sub-tree is again a leaf, read the same way;
  4. per hop level (FR-004), one `GetObjectReader<PartialMonitoringObject>(ICollection<Guid>, …)` for the objects not yet read, as story 009 reads objects, and at most one `GetMonitors(new ManagementPackMonitorCriteria("Id IN (…)"))` batch for monitor definitions missing from the per-call projection and the per-connection cache. There is no read per node.

  No `GetStateForObjects`, relationship read, recursive hosting read, state change history, or per-node `GetObject` or `GetMonitor`. Read states, maintenance and availability fresh. Cache only monitor definitions for 1,800 seconds absolute per connection, as in story 011. On fresh disagreement mark the cache dirty, use the fresh projection for the current call and leave the prior entry to expire or reset. Clear the cache and dirty flag on connection reset or reconnect. Each read is mapped to plain records inside the callback, and no `HierarchyNode` or other SDK object outlives it.
- **FR-004** — The walk:
  - it starts at the root of the object's tree (`System.Health.EntityState`), which is always node 1. It follows a node only when its stored state is Warning or Error (SDK names): an aggregate's Warning and Error children in the tree, or a dependency's members whose member-monitor state is Warning or Error. Success and Uninitialized nodes, save node 1, are neither kept nor followed, and no dependency below them is read;
  - it goes by hop level. Level 0 is the root object's tree; level n+1 is the member sub-trees read from level n's followed dependency nodes, read in node order. Within a level, nodes are kept breadth first across all of that level's trees, starting from its roots: node 1 at level 0, and at a later level the followed members of each dependency read, in that dependency's node order. A node's children, or a dependency's members, are taken Error first, then Warning, then by monitor name (ordinal), then by ordinal object ID text and ordinal monitor ID text for ties. Sort missing names after known names within their state, using object and monitor ID text as fallback;
  - a node is keyed by its object ID and monitor ID, because a monitor ID repeats on every object. A node reached again through another parent is neither kept again nor followed again: record that distinct edge in `parents` except that node 1 has no parents. Non-root self and back edges may add a parent without changing the first parent or causing expansion. First parents were kept earlier, so the first-parent path always reaches node 1;
  - each kept node gets the next node number.
- **FR-005** — Bounds. There is no depth or hop limit. The walk is bounded by:
  - the node limit, `limit`: once `limit` nodes are kept, no further node is kept and no further dependency read is made;
  - the call budget: at most **50** dependency reads per call. The object, tree and fact reads are not counted; there are at most two fact reads per hop level, and at most one more hop level than dependency reads;
  - the deadline: **30 seconds** from the start of the tree read, checked before each dependency read. A read already running is not interrupted, so one slow read can carry the call past it. The fact reads for nodes already kept still run;
  - the member cap: at most **100** Warning or Error members of one dependency read are followed.

  The call budget, the deadline and the member cap are owner-selected product policy based on the candidate's measurements. Callers cannot change them. Each has one named definition in the owning code, used wherever it is enforced or described.
- **FR-006 · Cuts and completion**. Record the first applicable cut as `{ "code", "reason" }` on the affected kept node. When guarding a dependency read, check node limit, call budget, then deadline. A successful read always supplies the full returned member count, even when only a capped subset is followed.

  | Code | Trigger | Reason text |
  |---|---|---|
  | nodeLimit | An eligible unseen child/member was omitted, or the dependency read was skipped at the node limit. | The node limit was reached. |
  | callBudget | The dependency-read budget was spent. | The dependency read budget was exhausted. |
  | timedOut | The deadline had passed before the read. | The dependency read deadline expired. |
  | failed | The dependency read threw. | The SDK exception message. |
  | memberLimit | The returned unhealthy members exceeded the member cap. | The dependency member limit was reached. |

  An eligible node ends deepest when traversal finished and it has no Warning or Error child or member. This covers a successful dependency read with zero members. Emit one `{ "end", "nodes" }` entry per cut or deepest node in node order, following first parents. Completion means no traversal cut and no missing required monitor or object facts, including a batch that returns without a required ID. Filtering out other health states and omitting legitimately absent optional values preserve completeness. Fact gaps do not change traversal path ends. A Success or Uninitialized root yields node 1 and no paths, with complete true if its required facts are present.
- **FR-007** — The result holds exactly one of `objectHealthTree` or `error`. Null fields are left out. `objectHealthTree` is `{ "object", "readAt", "complete", "nodes", "paths", "memberObjects", "unavailable" }`:
  - `object` is `{ "id", "displayName", "path", "state", "inMaintenance", "isAvailable" }`, where `state` is node 1's stored state;
  - `readAt` is when the tree read started, UTC ISO 8601 with `Z` (story 004's rule). The dependency reads follow within the call;
  - each node is `{ "node", "objectId", "monitor": { "id", "name", "displayName", "kind" }, "state", "parents", "rollup", "memberCount", "cut": { "code", "reason" } }`, in node order:
    - `monitor.kind` is `aggregate`, `unit` or `dependency`, from the monitor's definition, as in story 011's `monitor.kind`. A dependency node's is `dependency` even when its definition was not read;
    - `state` is in SDK names: Success, Warning, Error or Uninitialized, or the SDK number as invariant text;
    - `parents` are node numbers, first arrival first, left out for node 1;
    - `rollup` is `{ "algorithm" }` for an aggregate and `{ "algorithm", "algorithmParameter", "memberInMaintenance", "memberUnavailable" }` for a dependency, each as the definition states it and left out when unset. It is shown beside the stored state and never used to recompute one;
    - `memberCount` is, on a dependency node that was read, how many members SCOM returned, healthy ones included;
    - `cut` is FR-006's, with a `code` and human-readable `reason`;
  - `memberObjects` lists every other object that owns a node, `{ "id", "displayName", "path", "inMaintenance", "isAvailable" }`, in order of its first node. If a member fact read fails or omits that ID, keep its known id and omit unknown facts;
  - `unavailable` lists `{ "part", "reason" }`, with `part` `monitorDefinitions` or `memberObjects`, when a fact read failed or omitted a required ID, as story 007 lists its parts. The nodes still stand, without `monitor.kind` (save `dependency`) and `rollup`, or without their object's facts. It is left out when all required facts were available. A failed or missing candidate sorting name used for comparison also makes the monitorDefinitions part unavailable because it can affect the selected prefix.

  Object, monitor and path names and SCOM's messages are SCOM text, returned only as data.
- **FR-008** — Failures, none an MCP error except story 015's rejection:
  - a malformed `objectId` (story 007's text), or a non-integer `limit` or one outside 1 to 200, returns an `error` that says what is allowed, before SCOM is reached;
  - an ID that is no object, or (unverified) one the account cannot see, returns `{ "error": "No object has ID <id>." }`, story 007's text;
  - after the object loads, a tree-read `ObjectNotFoundException` (the SDK's documented absent-state case), a tree-read `InvalidDatabaseDataException` or a missing hierarchy or root item gives a stored-health-unavailable `error`. Preserve the SDK message as data when one was returned;
  - connection, authorization, SDK timeout and missing SDK failures use the shared tool error rendering, including during the tree read;
  - a failed dependency read cuts only its branch (FR-006), and a failed fact read goes into `unavailable` (FR-007). Neither is an `error`.
- **FR-009 · Retained checks**. Keep `test-object-health-tree-path.ps1`, `test-object-health-tree-cut.ps1` and `test-object-health-tree-not-found.ps1` under this story's tests directory. Use `tests/Invoke-McpTest.ps1` and exact wire inputs and structured results, correlated by call ID. Record tree expectations in ignored `tests/fixtures/local/expected-object-health-tree.json` and take the named failure ID from story 005's separate `expected-alert-details.json`. Keep only passing summaries under this story's tests/results directory.

## Success Criteria

- **SC-001** — The path script (scenario 1) exits 0 in one unattended run against the assigned lab.
- **SC-002** — The cut script (scenario 2) exits 0 in one unattended run against the assigned lab.
- **SC-003** — The proof records the client version, model and effective identity and, for a first (cold) and a following call on the fixture in one host process, the end-to-end time, the dependency and fact reads made and the nodes kept, so that planning can confirm the bounds against the candidate's measured cost. It marks as unverified: a node reached through two parents, and a cycle; a `nodeLimit` cut on a node whose Warning or Error child or member was not kept (check 2 cuts only an unread dependency); the call-budget, deadline and member-cap cuts and a failed dependency read; a failed or missing required fact read, and cache expiry and dirty detection; the unavailable-state error; a root that is Success or Uninitialized; a dependency read with no members; members in maintenance or unavailable; BestOf and Percentage roll-ups; restricted roles; wide groups, distributed applications and estates larger than the lab; a malformed `objectId` and an out-of-range `limit`; and the connection and missing-SDK failures.

  Canonical per-operation SDK read counts remain unverified. The retained checks establish the selected nodes and fixture paths. Timing a whole call does not establish its internal operation counts.

- **SC-004** — Rerun story 007's retained checks for the guidance update. If the build changes code earlier stories use, rerun all earlier retained checks with qualified fixtures. Verify bundled help and closed dispatch. Record any blockers and the actual coverage.
- **SC-005** — The separate not-found script (scenario 3) exits 0 in one unattended run against the assigned lab.

## Stop condition

Timebox one working session. Stop at the first blocker (lab/identity unavailable, owned relationship or healthy baseline unqualified, Error/path fails to settle or exceeds a default bound, independent alert ID missing, acceptance data drifts, client times out, or rollback cannot be verified). A disagreement with stable independent evidence disproves the check. An incomplete restoration prevents lab handback.

## Out of scope

- Reading an alert or marking its monitor in the tree, and an `alertId` input. Alerts stay with the alert tools.
- Success and Uninitialized branches, a mode that lists everything, and opening a Success BestOf or Percentage roll-up.
- Narrowing to one monitor or branch; a depth or hop limit; a caller-set call budget, deadline or member cap; paging past `limit`.
- The `GetStateForObjects` route for wide group roll-ups, a measured follow-up.
- State at a past time, state change history and alert correlation; recalculating, resetting or explaining a roll-up; judging which child caused a parent's state.
- Knowledge, alerts, diagnostics and recoveries for a listed monitor.
- Looking an object up by name, and listing objects.
- State caching and optional sibling-roll-up subtree reuse.
- Restricted-role proof and data warehouse health.

## Clarifications

### Session 2026-11-21

The following owner answers are the dated clarification record. The requirements above apply them. FR-006's fixed local-bound prose is a builder wording choice.

- Cross-cutting: X-Q1 `{ error }` in the result → A: yes. X-Q2 named failure → A: a third script (Principle VI amendment on branch `constitution-third-script`), not folded into check 2. X-Q3 `limit` → A: default 25, allowed 1–200. X-Q4 lab writes → A: also the optional writes, so the fixture is Computer02 with a scripted Error. X-Q5 stale pointers → A: this story updates `scom_get_object`'s next-step text and help, and re-runs that story's checks. X-Q9 deadline → A: 30 s, as drafted. X-Q10 stop words → A: story 009's `timedOut` and `failed`, `reason` always message text (so `cut.reason` codes change). X-Q11 `complete` → A: means nothing was left out. X-Q13 health words → A: SDK names Success, Warning, Error, Uninitialized.
- Q: Traversal bounds → A: as drafted, 50 dependency reads, 100 followed members per read, no hop limit.
- Q: Expansion and fact batching → A: Warning and Error nodes on both sides of a dependency; facts read per hop level.
- Q: `GetStateForObjects` for wide groups → A: out of scope, a measured follow-up.
- Q: Which nodes survive the limit → A: breadth first by hop level; children Error, then Warning, then monitor name, then object ID.
- Q: Shared nodes → A: listed once with all `parents`; `paths` follow first parents.
- Q: Monitor definition cache → A: cache definitions per connection for 1,800 s, as story 011, with the cache-dirty flag where a fresh read shows a stale entry (overrides the drafted no cache).

## Evidence: bulk-read review · 2026-11-21

A read-only lab review compared dependency-member reads. `GetExternalStateHierarchies()` per unhealthy node stays the right route for the walk: 31–34 ms per Warning node, 2.6–2.8× cheaper than batched `GetRelatedObjects` + `GetStateForObjects`, which then needs an extra `GetStateHierarchy()` per unhealthy member. Optional, matched on 54 observed nodes: one `GetExternalStateHierarchies()` per (object, relationship type), reusing its trees for sibling roll-ups (about 25–30 ms saved per extra unhealthy sibling), safe only when the member monitor exists on every member. Risk: each read sends every member's whole state tree (95 nodes sent for 19 kept on DC01), so a wide roll-up is bounded in calls but not in bytes. Equivalence beyond the observed cases is unproved. The accepted route for 023 continues to read each followed dependency node.
