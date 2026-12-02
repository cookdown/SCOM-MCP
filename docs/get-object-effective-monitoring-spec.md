# Get Object Effective Monitoring specification

Design brief for story 019. The [numbered specification](../specs/019-get-object-effective-monitoring/spec.md) records the shipped behavior and test assertions. The prototype measurements and design alternatives below explain the original choices.

`scom_get_object_effective_monitoring` lists applicable rules and monitors for one object and reports each effective Enabled setting when SCOM can establish it. [Prototype investigation](#q29-prototype-investigation)

## Q29 prototype investigation

C39 supplies applicable rules and monitors with their pack defaults. C07 supplies the effective `Enabled` value when SCOM resolves an override for a workflow on the object. When the override read succeeds and no `Enabled` override applies, the pack default stands. These reads describe effective configuration.

Prove the combined flow with an override that changes the pack default. This call could be expensive because it may read overrides for each applicable rule and monitor. Have the developer measure end-to-end elapsed time on representative objects and record the number of workflows checked alongside each timing.

## SCOM notes for performance and reliability

Figures come from SCOMLAB (SCOM 2022) as an Operations Manager Administrator. They are samples from a small shared lab, not limits. **Probe** means a read-only SDK probe run for this note on 2026-11-20 as an Operations Manager Administrator with [`Invoke-ScomSdkProbe.ps1`](../tools/scom/Invoke-ScomSdkProbe.ps1). Its output is not committed, so re-measure before relying on it.

**Applicable workflows: one read per kind for the object**

- Use `Monitoring.GetRules(object, ManagementPackRuleCriteria.Empty)` and `Monitoring.GetMonitorHierarchy(object)`. Each returns exactly the workflows whose target is one of the object's classes or a base class of one, abstract classes included, each once. SCOM adds the base classes.
- Avoid per-class reads and the `Target = '<class>' OR Target = '<base>'` criteria Easy Tune uses. An object has several classes: the least-derived class alone returned 1 of AGENT01's 13 rules. There is no per-object `GetMonitors` overload.
- Hosting is not walked. Workflows on a hosted disk or operating system, or on the host's class, are not returned and do not apply to this object.
- Neither read takes a limit or paging, so a cap bounds only the output. The largest lab object, SCOM01's health service, has 239 rules and 126 monitor nodes; SQL01's database engine has 376 rules. Per call: median about 63 ms, p95 413 to 655 ms, single calls up to 4.9 s.
- The monitor tree includes aggregate and dependency monitors: 43 of 126 nodes on SCOM01's health service, 24 of 26 on AGENT01's computer (probe).

**Effective `Enabled`: avoid one override read per workflow**

- SCOM has no batched resultant read. `Overrides.GetResultantOverrides` takes one object and one workflow. Its class overload sees class-context overrides only.
- Load the object once and pass the workflow objects C39 returned. The prototype's wrapper loaded the object and workflow on each call: 466 calls took 33.9 s over 4 objects. With both in hand, 365 calls took 9.4 s on SCOM01's health service (median 21 ms) and 39 calls took 0.8 s on AGENT01's computer (probe).
- `EffectiveMonitoring.GetAllEffectiveMonitoringWorkflows(objectId, false)` returns rules and monitors with effective `Enabled` in one call. On both probe objects its workflows equalled C39's and its `Enabled` matched C39 plus C07 on all 404 rows. It took as long as the loop (10.3 s on SCOM01's health service), names no winning override and gives no partial result. The prototype never validated it.
- Fastest measured path: read the stored overrides once with `Overrides.GetOverrides()` (500 rows, 77 to 110 ms warm, about 0.5 s on a new connection). Then call `GetResultantOverrides` only for workflows a stored override names, plus every workflow whose default is a monitoring level. On SCOM01's health service that was 18 of 365 calls and 0.76 s end to end, finding the same 6 `Enabled` items as the full loop. It took 0.5 s on AGENT01's computer (probe). This rests on two lab objects. Every resultant item came from an override naming the workflow, except category overrides on monitoring-level defaults. Re-prove it before relying on it.
- Use the stored overrides only to choose which workflows to ask about, never to work out the winner. The server resolves precedence, `Enforced` and group membership. Nested group membership was followed within a second of a change. In the lab, SCOM settled a tie between two class overrides in different packs by a rule no one has documented.
- `GetResultantOverrides` on a workflow that does not target the object returns an empty set, which looks the same as "no override". Ask only about workflows C39 returned for that object.

**`Enabled` values**

- `Enabled` is a monitoring level: `false`, `onAdvancedMonitoring`, `onStandardMonitoring`, `onEssentialMonitoring` or `true`. SCOM01's health service has 3 `onEssentialMonitoring` defaults. `CategoryOverride*` overrides in `Microsoft.SystemCenter.OperationsManager.Internal` change 2 of them to `onStandardMonitoring`, and an override in `Microsoft.SystemCenter.2007` sets the third to `false`.
- With no `Enabled` item, the default `true` or `false` stands: the stored state agreed for all 234 such unit monitors. For rules that is inference. No verified read says whether a monitoring level is on for a given agent, so report the raw value and do not label the workflow enabled. `GetAllEffectiveMonitoringWorkflows` leaves these values unresolved too (probe).
- `Overrides.GetResultantCategoryOverrides(object)` returns all 13 category levels in one 38 to 134 ms call, all `onStandardMonitoring` in the lab (probe). How a level maps to on or off is unverified.

**Caching**

- The constitution lets configuration be cached per connection for 1800 seconds and state for at most 600 seconds. Class and pack lookups already go through the SDK's configuration cache, as in stories 012 and 013. [Constitution](../.specify/memory/constitution.md#architecture-constraints) [012 spec](../specs/012-list-performance-counters/spec.md)
- The applicable-workflow lists and the stored overrides are configuration. A cached override list that predates a new override would skip a needed read and report the default wrongly.
- Resultant reads follow group membership, which changes without any pack change. Treat them as state.
- Where code finds a stale cache and does not refresh it, set the area's cache-dirty flag. [BaseManagementGroupOperation](../src/CookdownCommunity.Scom.Mcp.Adapter/Operations/BaseManagementGroupOperation.cs)

**Failures and time**

- Guard each override read. A failure marks that workflow's setting unknown and the answer incomplete. Totals are known only when every read completed; otherwise they are unknown, not zero.
- Resolving a winning override's pack can make the SDK retry for about 25 s and then throw `InconsistentDataException`. One such pack can fail a whole `GetOverrides()` read; fall back to reading every workflow then. This comes from decompiled code and has not been provoked.
- The override loop can stop between workflows. Story 009 gives each source 30 seconds and reports `timedOut`. Stories 012 and 013 set no limit and time the fixture call against the client's tool timeout. [009 spec](../specs/009-object-timeline/spec.md) [TimelineLimits](../src/CookdownCommunity.Scom.Mcp.Core/Timeline/TimelineLimits.cs) [013 research](../specs/013-get-performance-data/research.md)
- `PartialMonitoringObject` works for all three reads (probe). Story 013 found the same for the override read. Only the administrator role has been run, so a scoped operator's view is unverified.
- The performance survey's "about 168 s" for Q29 has no recorded source.

## Suggested lab fixture

- SCOM01's health service (`6fcc9ca1-4062-b332-ad29-eb63cbdd635f`) needs no lab write. Microsoft's override in `Microsoft.Windows.Server.2016.ProcessPortMonitoring` enables rule `Microsoft.Windows.Server.10.0.Process.HealthStateSubscription.Rule` (`false` to `true`). `…SCOMpercentageCPUTimeMonitor.DisableForManagementServer` disables monitor `Microsoft.SystemCenter.HealthService.SCOMpercentageCPUTimeMonitor` (`onEssentialMonitoring` to `false`). The object also has two `onStandardMonitoring` cases and the lab's largest set, 365 workflows, so it is the timing case too. The process-monitoring pack is missing from the [lab guide](../tests/fixtures/lab/README.md)'s list.
- AGENT01's Windows Computer (`73926803-2489-c292-b511-d56566693a85`) is a small control: 39 workflows, 14 disabled by default, no override applying (probe).
- Both lab overrides are class-context and not enforced. To cover instance context, a minimal unsealed pack could add an inert rule with `Enabled="false"` and an `Enabled = true` override for one fixture object. It could also hold an `Enabled = false` override on another inert rule for that object. On 2026-11-13 none of the lab's 272 rule overrides had a context instance.

## Questions considered during design

- Scope: the object only, as drafted, or also its hosted objects, which the Q29 story includes by default. Each object adds its own reads.
- Discoveries: include them or leave them out. `GetAllEffectiveMonitoringWorkflows` returns rules and monitors only.
- Aggregate and dependency monitors: list them, or unit monitors only.
- Output cap: Q29 chose 50 rows by default and 200 at most. The SDK fetch stays unbounded.
- Monitoring-level rows: show them as unknown, or leave them out of the list.
- A time limit for the override reads, and how to label workflows not reached.
- The stored-override prefilter: whether to use it, given its two-object basis, and whether to cache its override list or read it each call.

## Acceptance checks

1. On a known object, verify the list against applicable rule and monitor fixtures, including a workflow enabled by an override and a workflow disabled by an override.
2. Exercise an incomplete applicability or override read. The response identifies the incomplete result and only labels a workflow enabled when its effective setting is established.
