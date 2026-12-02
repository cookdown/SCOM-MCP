# Object Health Tree specification

Design brief for story 023. The [numbered specification](../specs/023-get-object-health-tree/spec.md) records the shipped behavior and test assertions. The prototype measurements and design alternatives below explain the original choices.

## Goal

When an operator asks why a SCOM object is red or amber, show the deepest unhealthy contributors and the paths through which their stored health rolls up to that object.

## Requirements

- Provide a read-only tool with the proposed name `scom_get_object_health_tree`. Use the exact monitored object ID from object details or the source object ID returned by alert details. Keep alert retrieval a separate query.
- Report the requested object, its current stored health and when the tree was read. For each unhealthy branch, show the path from the root to the deepest observed Warning or Error contributor, with the object, monitor, monitor kind and stored health at each step.
- Follow aggregate roll-ups within the same object and dependency roll-ups to SCOM-reported member monitors on related objects. Use SCOM's stored states and dependency membership. Preserve distinct parent paths when a monitor is shared, and prevent cyclic expansion.
- Report a complete tree with no unhealthy contributors separately from a missing or invisible object, unavailable state, or incomplete traversal. Indicate which branches could not be expanded. If a branch is incomplete, describe its last observed unhealthy node without presenting it as the deepest contributor.
- Bound traversal and disclose when results are partial. Confirm limits during planning against the prototype's full-tree SDK reads and measured traversal cost.

## SCOM notes for performance and reliability

All figures come from SCOMLAB (one management server, five agents) as an administrator; a large estate is unmeasured. "Probe" means a read-only SDK probe run on 2026-11-20 as an Operations Manager Administrator, whose scratch output was not kept; planning should repeat it as a lab check.

**Reads**

- **One call per object tree.** Load the object with `GetObject<PartialMonitoringObject>(id, new ObjectQueryOptions())` and call `GetStateHierarchy()`, as story 007 does, not the obsolete `GetMonitoringStateHierarchy()`. It returns the whole stored tree with no paging, depth or criteria argument, so caps bound only what is mapped. Every node belongs to the object and dependency nodes are leaves. The largest lab tree was 126 nodes and 6 levels; a read took 20 to 71 ms. [007 R5](../specs/007-object-details/research.md#r5-aggregates-and-history) [ObjectOperations.cs](../src/CookdownCommunity.Scom.Mcp.Adapter/Operations/Objects/ObjectOperations.cs)
- **One call per dependency node.** A dependency node's `Item` is an `ExternalRollupMonitoringState` with `RelationshipId` and `TargetMonitorId`. Its `GetExternalStateHierarchies()` returns one sub-tree per member, rooted at the member monitor, healthy members included, and an empty list without error when there are no targets. On 32 lab nodes the members were exactly the relationship's live targets. A nested dependency in a member sub-tree is again a leaf.
- **Call it on the node already in hand.** The prototype reader reloaded the object and its whole tree for every dependency (DependencyMemberStates.cs). Probe: called directly on a nested dependency node from a member sub-tree (Computer02's operating system to its disk), it returned the same members and state rows in 24 ms, against 85 ms with a reload. Checked on one node only.
- **Expand only Warning and Error nodes.** Health Explorer prunes on stored state the same way and never fetches a pruned subtree. Across dependencies it tests the child against Error but the parent against Warning; do not copy that. Probe: DC01's computer took 23 calls, 252 nodes and 597 ms fully walked, and 2 calls, 19 nodes and 254 ms pruned. The healthy management group object took 33 calls, 338 nodes and 1.2 to 1.9 s fully walked (1.8 to 2.3 s with the prototype's reloads), and 1 call pruned.
- **Batch the per-node facts after the walk.** A `MonitoringState` has no object name, maintenance, availability or unit/aggregate kind; only dependency nodes are typed. The prototype tool read each object and monitor separately. Load the distinct objects on the reported paths with one `GetObjectReader<PartialMonitoringObject>(ICollection<Guid>, …)`, as story 009 does (probe: 32 objects in 74 ms, against 995 ms one at a time). Load uncached monitor definitions with one `GetMonitors(new ManagementPackMonitorCriteria("Id IN (…)"))`, as SquaredUp does (probe: 154 in 143 ms, against 2.6 s). [TimelineStateChanges.cs](../src/CookdownCommunity.Scom.Mcp.Adapter/Operations/Timeline/TimelineStateChanges.cs)
- **No call batches several dependency nodes.** Each costs one call: 9 to 323 ms in the probe, mostly 20 to 50 ms. Given the relationship targets, `GetStateForObjects(objects, monitors)` reads just the member monitor's state for many members in one call (story 009's research missed it). Whether it gives the same members as `GetExternalStateHierarchies()` is unverified; measure it only if wide group roll-ups need it. Perf recommendation #3, one recursive hosting read, does not apply: membership follows each monitor's own relationship type, and in C10 `TraversalDepth.Recursive` returned an edge off the hosting chain.

**Caching, roll-up and shared nodes**

- **Definitions may be cached; state is read fresh.** Monitor kind, name, algorithm, `AlgorithmParameter`, `MemberInMaintenance`, `MemberUnAvailable`, member monitor and relationship type are configuration: cache them per connection, as story 011 caches monitor facts. Stored states, maintenance and availability are read on every call; the pruned lab walks took under 0.3 s, so there is no recorded need for a state cache. Map to plain records inside `UseManagementGroup` and never keep a `HierarchyNode`. [AlertOperations.cs](../src/CookdownCommunity.Scom.Mcp.Adapter/Operations/Alerts/AlertOperations.cs) [Constitution](../.specify/memory/constitution.md)
- **Show the configured policy verbatim beside stored states; never recompute.** Lab dependency monitors: 249 WorstOf, 39 BestOf and 21 Percentage, whose parameter is a string (`10`, `40` or `50`). Aggregates: 202 WorstOf and 7 BestOf. `MemberInMaintenance` is unset on 308 of 309 dependencies and `MemberUnAvailable` on 122. Runtime behaviour is observed only for WorstOf with both member settings unset.
- **List every Warning or Error child, and label none the cause.** Which children set a parent's state is unverified. By definition a BestOf or Percentage parent can stay Success above unhealthy members, so pruning on the parent's stored state leaves them out; not observed in the lab.
- **Maintenance and Uninitialized.** An in-maintenance member's states become Uninitialized 75 to 103 s after maintenance starts, and a WorstOf parent then ignores it; afterwards it re-initialises from new data, not to its earlier state. Report `InMaintenanceMode` and `IsAvailable` as separate object facts, as the console does. Unavailable members are unverified. Uninitialized means not monitored, with or without a state row; it is neither unhealthy nor a cut.
- **Key visited nodes by object ID and monitor ID.** A monitor ID alone repeats on every object (`System.Health.AvailabilityState`). Record each later arrival as another parent edge to the first node, as the prototype graph does. The management group walk reached 5 nodes twice, with no cycle; Health Explorer has no cycle guard. Probe: Party Checkout's service has two dependency monitors, the pack's `Rollup.Service` and the library's `ServiceDesigner.ServiceHealthAvailabilityRollup`, so its components' and endpoints' availability nodes are each reached through both (4 repeats).

**Bounds and failure modes**

- **SCOM cannot bound a single read**, only the number of calls and expanded nodes. Largest lab full walk: 33 calls and 338 nodes; 126 nodes from one tree and 89 from one dependency call; 6 levels in one tree; 11 levels and 3 to 4 dependency hops from the root; at most 4 members per dependency. Unhealthy-only walks were far smaller. Wide groups and distributed applications are unmeasured: one dependency call returns every member's sub-tree, and the prototype's 100-member cap bounds only what is mapped. A deadline cannot interrupt a running SDK call, so check budgets between calls. [009 R10](../specs/009-object-timeline/research.md#r10-parallel-reads-and-the-time-limit)
- **Missing or invisible versus unavailable state.** The load throws `ObjectNotFoundException` for an unknown or deleted object, and is inferred to for one out of scope. After a successful load, `GetStateHierarchy()` can throw "No state data found" (documented, not reproduced; the prototype mapped it to not found) or `InvalidDatabaseDataException` (seen when the object was removed after loading). Report both as unavailable state, not as missing. [007 R6](../specs/007-object-details/research.md#r6-partial-failure)
- **A failed dependency read cuts only its branch.** Record the reason at the dependency node; the prototype used not found or not visible, not permitted, read failed, node limit and member limit. An unexpanded dependency's member and node counts are unknown: never report zero or healthy.
- **Stored state lags and can disagree with children.** Some management group dependency nodes were stored Uninitialized while their member was Success, and state changes landed 17 to 26 s after their event. An unhealthy node with no unhealthy child or member is the deepest observed node and is reported as such, with the read time. Recalculation stays out of scope.
- **Restricted roles are untested.** Members the caller cannot see may be left out silently.

## Suggested lab fixture

- **No lab write: DC01's Windows Computer.** Probe path, all Warning: `EntityState` → `ConfigurationState` (aggregate) → `Microsoft.Windows.Computer.WindowsComputerRole.ConfigurationRollup` (dependency, 2 members) → story 007's domain controller role: `ConfigurationState` (aggregate) → the AD DNS servers unit monitor. The lab's single DNS server holds it. Warning only, and not scripted. [Lab step 6](../tests/fixtures/lab/README.md)
- **Scripted Error: `Cookdown.Lab.Fixtures` Computer02, which no story uses.** Path from the pack and the probe's healthy tree: `EntityState` → `AvailabilityState` → `ComputerFromOperatingSystem` (WorstOf dependency) → its operating system's `AvailabilityState` → `SdkEventHealth` (unit). `Send-LabFixtureEvent.ps1 -Kind Unhealthy` on the operating system object makes it Error within a minute and raises a monitor alert; `-Kind Healthy` clears both. Sending to its disk adds a hop through `OperatingSystemFromDisk`. [Send-LabFixtureEvent.ps1](../tests/fixtures/lab/scripts/Send-LabFixtureEvent.ps1) [Fixtures pack](../tests/fixtures/lab/management-packs/Cookdown.Lab.Fixtures.xml)
- In both, the leaf is 4 levels and 1 dependency hop below the root, so any bound below that serves check 2. Party Checkout's service, with its endpoint failed by `Set-PartyCheckoutEndpoint.ps1 -Fail`, adds the shared-node case but needs the endpoint's agent. [Party Checkout pack](../tests/fixtures/lab/management-packs/Cookdown.Lab.Party.Checkout.xml)

## Questions considered during design

- Default and maximum output nodes or paths. Q04's owner chose 50 and 200 nodes, with no depth limit.
- Whether to limit dependency hops or path depth. The lab maximum was 3 to 4 hops and 11 levels.
- The SDK call budget, the elapsed deadline and the member cap for each dependency read.
- Whether wide group roll-ups need the `GetStateForObjects` route. Measure it first.
- The fixture: DC01 (Warning, no lab write) or Computer02 (Error, scripted).

## Acceptance checks

1. **Unhealthy path.** Use a lab management pack with a known root object whose health rolls up across a dependency to an unhealthy member and through that member's aggregate to a known unit monitor. Verify the structured response identifies the deepest unhealthy contributor, the ordered path back to the root, and each node's owning object and stored state. Extend an existing fixture if it produces these states predictably.
2. **Incomplete path.** Use the same fixture with a traversal bound that stops before the known leaf. Verify the response identifies the cut and avoids claiming the last observed node is the deepest contributor or that the omitted branch is healthy.

## Evidence and preparation

C12 verified the within-object monitor tree and the separate read that crosses dependency roll-ups. The prototype Q04 research measured a cross-object walk and distinguishes output caps from SDK read cost. Validate the combined behavior against the product tool before claiming end-to-end proof.

The product object-details spec supplies the root-object context and leaves the deeper tree to this feature. Planning should confirm the tool name, fixture, output bounds and integration baseline. Assign a story number when the queue and fork point are confirmed. [Object details](../specs/007-object-details/spec.md) [Spec planning workflow](spec-planning.md)

## Deferred scope

Alert correlation, historical reconstruction, and monitor reset or recalculation are outside the initial spec.
