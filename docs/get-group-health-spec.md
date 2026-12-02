# Get Group Health specification

Design brief for story 018. The [numbered specification](../specs/018-get-group-health/spec.md) records the shipped behavior and test assertions. The prototype measurements and design alternatives below explain the original choices.

`scom_get_group_health` reports the stored health of a group's direct members. By default it lists unhealthy members and includes counts by health state across all direct members. A counts-only flag omits the member list for a shorter response. Class health is deferred.

C42 verified that SCOM can read all direct members and filter them by stored health on the client. Verify that counts include all direct members even when the unhealthy member list is shortened.

## SCOM notes for performance and reliability

Lab figures below come from SCOMLAB (one management server, Operations Manager Administrator role). They are not limits. "Probe" means a read-only `Invoke-ScomSdkProbe.ps1` run on 2026-11-20 whose output stayed local. [Probe tool](../tools/scom/Invoke-ScomSdkProbe.ps1)

**Call shape.** Use three reads and no per-member call:
1. Load the group with `GetObject<PartialMonitoringObject>(id, new ObjectQueryOptions())`, as story 007 does. `ObjectNotFoundException` covers absent and deleted objects. Decompilation shows it covers not visible too, but no lab test has confirmed that.
2. Check `IsInstanceOf` against `EntityTypes.GetClass(SystemClass.Group)`.
3. Read members with `EntityObjects.GetRelatedObjects<PartialMonitoringObject>(groupId, TraversalDepth.OneLevel, new ObjectQueryOptions())`.

Each member row already carries `HealthState`, `IsAvailable`, `InMaintenanceMode`, `StateLastModified`, `DisplayName` and `Path`. SquaredUp reads a group-only scope with the same one-level call. [007 R1](../specs/007-object-details/research.md#r1-the-object-load)

**Check the group first.** For an unknown or deleted ID, the member read returns an empty list without an error. For a non-group, it returns the object's contained or hosted objects. A computer returns its operating system, and the probe found the `Party Checkout` service returned its 2 components. Never infer "found" or "is a group" from the member read.

**Don't filter by relationship class.** The probe found direct membership of the 64 non-empty lab groups spread across 58 relationship classes. `InstanceGroupContainsEntities` held 76 of the 196 edges and `ComputerGroupContainsComputer` held 29. The rest were pack-specific, two of them named as hosting. The unfiltered one-level read returned exactly the targets of `System.Containment`-derived edges on all 64 groups (`GetRelationshipObjectsWhereSource`, derived classes recursive, one level, `IsDeleted` dropped). That containment read makes a good independent read for acceptance check 1. Computer groups read the same way.

**Never `Recursive`.** It adds nested groups' members and member computers' hosted objects (7 objects against 2 on the fixture group). With `OneLevel`, a nested group is one member with its own stored state, not expanded.

**Filter and cap on the client.** Counts need every direct member, so read them all and pick Warning and Error locally. The SDK has no bounded member fetch:
- `MaxResultCount` and `Buffered` throw `NotImplementedException` on this overload.
- The `IMonitoringInstancesManagement` overload accepts `MaxResultCount` but ignores it.

A list cap therefore bounds the output, not the fetch, and the counts stay exact. Server-side `HealthState` criteria matched the client filter on the groups tested, but they save nothing here. If criteria are ever used:
- Call through `IEntityObjectsManagement`, because the compiler otherwise binds a different member.
- Send integers, because `'Success'` throws `UnknownDatabaseException`.
- Send `HealthState IS NULL` for Uninitialized, because `= 0` misses those objects.

C42 behaviour

**Avoid per-member reads.** Don't call `GetObject`, `GetStateHierarchy` or `GetMaintenanceWindow` per member, and don't load full `MonitoringObject`s. Our products contain each of these: an N+1 `GetObject` for health, a maintenance window per row and full objects for group members. The probe found `IsInstanceOf` on loaded rows is local: 400 checks took 2 ms. It can flag nested groups at no extra cost.

**Health mapping.** `HealthState` 0 to 3 is Uninitialized, Success, Warning and Error. Story 007's `ObjectOperations.Words` maps these to Not monitored, Healthy, Warning and Critical. A null stored state reads as Uninitialized: in a whole-lab scan, all 245 objects with no state time were Uninitialized. Never count Uninitialized as healthy. Unavailable (gray) and in maintenance are flags on the same row, not health states, so the four state counts still sum to the members read. Whether a gray member keeps its last stored state is unverified: the probe found no unavailable member, and the 250 unavailable members in the large-group run were all Uninitialized. [007 R9](../specs/007-object-details/research.md#r9-health-words)

**Likely mistake.** A nested group's own row may say nothing about its members. The probe found `Cookdown.Lab.Fixtures.NestedGroup` and `Party Checkout Scope Nested` both Not monitored, although each holds one Healthy member. Their parent groups were Not monitored too. A missing roll-up monitor is the likely cause, but that is inferred.

**Caching.** Health is state, so read it fresh. One read costs about 50 to 100 ms, so there is no recorded need for a state cache. The `System.Group` class is configuration. The connection sets no `CacheMode`, so the SDK default, `Configuration`, already serves the class from its type cache and no cache of our own is needed. Don't copy the prototype's 1,800-second group-lookup snapshot, which carries health past the 600-second state cap. [Constitution](../.specify/memory/constitution.md#architecture-constraints) [Connection](../src/CookdownCommunity.Scom.Mcp.Adapter/Connection/AuthorisedScomConnection.cs)

**Visibility (unverified).** No source has tested a restricted role. A scoped operator should see counts over the visible members only. An empty list for a scoped user is not proof that the group is empty.

**Measured cost.**
- **2026-11-14:** one read of each of 111 groups took 5.7 s, and 14.5 s under load. Groups of 12 to 16 members had medians of 47 to 147 ms, the same at caps 1 and 1,000.
- **2026-11-15:** an own 250-member group had medians of 96 to 104 ms at caps 1, 50, 200 and 1,000.
- **2026-11-20 (probe):** 113 groups with 196 direct members in all took 4.7 s. The largest group had 20 members, and five reads of it took 247 ms.
- **Story 007:** the first object load on a new connection took 402 ms.
- **Unmeasured:** groups above 250 direct members, a populator-built large group and mixed health above the cap.

Q33 cost [007 L4](../specs/007-object-details/research.md#r5-aggregates-and-history)

## Acceptance checks

1. Read a group with known direct members in different stored health states. The member list contains the direct members in Warning or Error. Compare counts for Success, Warning, Error and Uninitialized with an independent read of all visible direct members.
2. Request counts only for the same stable group. Verify the counts match the default response and the member list is omitted.

## Suggested lab fixture

No lab group had an Error direct member in the probe.
- **Checks 1 and 2 (read only):** `MSSQL Reporting Services: Reporting Services Alerts Scope Group` had 2 Warning, 1 Success and 2 Uninitialized direct members on both 2026-11-13 and 2026-11-20. SCOM doesn't hold product health fixed, so record the fixture just before each run.
- **An Error member (lab write, unverified for this use):** `Party Checkout Scope Parent` has a Healthy `Checkout API` endpoint and the nested group `Party Checkout Scope Nested`, which is Not monitored. Run `Set-PartyCheckoutEndpoint.ps1 -Fail` on that endpoint's agent to drive its availability monitor to Error. Stories 005 and 008 use that endpoint. [Lab guide](../tests/fixtures/lab/README.md) [Pack](../tests/fixtures/lab/management-packs/Cookdown.Lab.Party.Checkout.xml)
- **A non-group failure check:** the `Party Checkout` service is not a `System.Group`, but its one-level read returns 2 components.

## Questions considered during design

- **Member-list cap:** the default and maximum. The prototypes used 100 by default with a range of 1 to 1,000, and Q33 used 50 with a maximum of 200. Counts are unaffected either way.
- **Unavailable and in-maintenance counts:** whether to add them beside the health counts. They are free on the same rows, and Q33 asks for them.
- **Health words:** the SDK names, as in check 1, or story 007's console words.
- **A non-group ID:** whether it is answered with an error or with a status beside "not found or not visible".
- **Group members:** whether list rows flag members that are themselves groups.
