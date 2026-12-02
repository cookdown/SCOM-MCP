# Get Management Group Status specification

Design brief for story 020. The [numbered specification](../specs/020-get-management-group-status/spec.md) records the shipped behavior and test assertions. The prototype measurements and design alternatives below explain the original choices.

The shipped tool reports stored Health Service state, availability, reported version and open alerts for management servers. Group-wide agent counts distinguish stored health, availability and maintenance. [Per-server agent counts follow-up](#q27-per-server-agent-counts)

- **Agents.** C37 verified a total agent count and a guarded read that provides availability and stored health per agent. Use those fields to derive group-wide gray and healthy counts.
- **Management servers.** C37 verified that a server row provides its computer ID, health service ID, stored health, health service availability and reported version. Validate that the reported version reflects the installed patch level before labelling it as such. The prototype ran as administrator on a single-server group.
- **Server alerts.** C03 provides object-scoped alert reads. Investigate which server-related object IDs cover the alerts operators expect and verify the coverage end to end.

## Q27 Per-server agent counts

Group gray and healthy agent counts by primary management server using the server ID returned on each agent row. The prototype verified the join in a single-server lab. Verify grouping across multiple servers before adding this breakdown.

## SCOM notes for performance and reliability

Lab figures come from SCOMLAB (one management server, four agents, run as Administrator) and are not limits for a larger estate. "Probe" means an ad hoc read-only probe on 2026-11-20 as an Operations Manager Administrator, recorded only here.

- **Server read.** Call `IAdministrationManagement.GetSummary()` as a pre-count, then `GetAllManagementServers()`, as C37 does. Refuse above the bound without fetching, and use `matchesSummary` to catch drift between the two calls. Each row arrives with its host computer and health service objects, so `HostedHealthService.IsAvailable` needs no extra round trip. Never touch the row's settable members (`HeartbeatInterval` and the rest): reading them fills a process-wide settings cache.
- **Server cost.** `GetAllManagementServers()` took 577–633 ms cold and 51–114 ms warm (C37 ad hoc; probe), the most expensive read in this tool. `GetSummary()` took 7–75 ms.
- **Server version.** SCOM01's row reads `10.22.12369.0`, which D07 matched to the documented 2022 UR4 management server build. The database version stayed at the GA build, so never use it. The probe found SCOM01's health service `PatchList` empty (AGENT01's lists Update Rollup 4), so the SDK gives no patch name for a server. Label the field "reported version" and map no rollup. The Self-Maintenance pack reads server patches over WinRM, outside the SDK.
- **Server health.** The row's `HealthState` equalled the health service object's, but the lab never had the two differ, so its source stays decompiled. A Critical management server object rolled up to its host computer in Q27's write run, so the computer's state is not machine health. Gateways come back in the same list with `IsGateway` (decompiled; no lab gateway).
- **Gray.** Gray is the agent health service's `IsAvailable = false`. When the Q05 run stopped AGENT02, its row went `IsAvailable = False` while stored health stayed `Success`, so a healthy agent must be available as well as `Success`. The heartbeat monitor and its alert sit on the Health Service Watcher, which is the heartbeat signal, not the gray flag. `AvailabilityLastModified` is a record-write time, never "gray since".
- **Maintenance.** A 5-minute Recursive window on DC01 kept `IsAvailable` true and turned stored health to `Uninitialized` (Not monitored), so an agent in maintenance is in neither count. Maintenance on an already-gray agent is unverified.
- **Agent counts, route A.** The C37 sweep: `GetSummary()`, then the parameterless `GetPartialAgentManagedComputers()` under the C37 bound. It has no server-side filter, top-N or paging, so every agent row crosses the wire: about 10–50 ms for four agents (C37; probe). Its rows carry the configured primary server the Q27 follow-up needs, which is configuration, not an observed connection.
- **Agent counts, route B (probe only).** `GetObjectReader<PartialMonitoringObject>(MonitoringObjectGenericCriteria, Microsoft.SystemCenter.Agent class, options)` with `Buffered`, `MaxResultCount = 1` and no extra properties. The reader's `MaxCount` was the matched total while one row at most came back (`IsAvailable = 'True'`: `MaxCount` 4, one row). SCOM accepted `IsAvailable = 'False'` and `IsAvailable = 'True' AND HealthState = 1`; each read took 44–88 ms. The Agent class held the four agents, with IDs equal to C37's `HealthServiceId`. The HealthService class also holds SCOM01, so don't count from it. A non-zero gray count, gateways and other roles are unverified. Story 006's maintenance scan uses the class-less form of this reader. [Story 006 scan](../src/CookdownCommunity.Scom.Mcp.Adapter/Operations/Maintenance/MaintenanceOperations.cs)
- **The 114.6 s figure.** It was a whole first Q26 MCP call whose cause was never found; the next call took 19 ms. It does not show that the sweep is slow, so time each read in the proof.
- **Alert scopes.** Probe counts on SCOM01, open / all states: computer `Recursive` 4 / 12, computer `OneLevel` 0 / 1, management server (health service) object `OneLevel` 4 / 8, watcher `OneLevel` 0 / 0. The server's own alerts sit on the health service object; the computer's `Recursive` scope adds alerts on everything else it hosts. Agent heartbeat alerts are reachable only through the watcher's `OneLevel` scope (sampled), and SCOM01's own watcher heartbeat monitors have no state. Scopes overlap, so de-duplicate by alert ID and never sum per-ID counts.
- **Alert read shape.** Find every server's watcher in one read of the watcher class with `Name IN ('<health service IDs>')`: a watcher's `Name` is its health service's ID (probe, 50 ms). Then prefer one criteria read for all servers over two or three per-ID reads per server. `MonitoringObjectId IN ('<computer>','<health service>','<watcher>')` counted 4 / 9, and `PrincipalName = '<server>' OR MonitoringObjectId = '<watcher>'` counted 4 / 12, matching the per-ID scopes (probe, 5–9 ms). SquaredUp ships the batched shape with a 100-object cap; the safe `IN` length is unverified. Story 004 shows the counted partial alert reader. [Alert operations](../src/CookdownCommunity.Scom.Mcp.Adapter/Operations/Alerts/AlertOperations.cs)
- **Wrong IDs.** An unknown or unseen ID counts 0 with no error, so take IDs from the server row, never by name.
- **Permissions.** `GetSummary`, `GetAllManagementServers` and `GetPartialAgentManagedComputers` are Administration reads. Microsoft lists them under the Administrator profile, only Administrator has run them, and a refusal is expected as `UnauthorizedAccessEnterpriseManagementException` (unverified). Object and alert reads are not Administration reads, but a scoped role may see fewer objects without an error (unverified).
- **Partial failure.** Guard the server, agent and alert reads separately. List a failed or refused part in `unavailable` with its reason, as story 007 does. `TooManyAgents` or `TooManyServers` makes that count unavailable, never zero. [Story 007 spec](../specs/007-object-details/spec.md)
- **Caching.** Health, availability and alerts are state, read fresh. The lab costs record no need for a state cache; one added by a plan expires within 600 s, belongs to the connection and is dropped by `ClearCache()`. Class lookups are configuration and may use the area cache. [Constitution](../.specify/memory/constitution.md)

## Acceptance checks

1. Compare each visible management server's stored health, Health Service availability, reported version and open alerts with independent reads. Derive the two group-wide agent counts from the same fixture population. Check availability and health independently when classifying agents.
2. Exercise an unavailable or over-bound agent read. Report the affected counts as unavailable and retain successfully observed server status. A missing count must be distinguishable from an observed zero.

## Suggested lab fixture

- **Today.** The probe found SCOM01 and all four agents available, `Success` and out of maintenance, so the lab has no gray agent.
- **Over-bound.** Set the agent bound below 4. C37 refused live at bound 3 and returned no rows, with no lab write.
- **Gray.** The prototype's Q05 run stopped AGENT02's health service for 480 s, using a temporary pack's agent task and a self-removing scheduled task. The agent went gray within about 143 s (60 s heartbeat, 3 missed), recovered by itself, and SCOM closed the heartbeat alert. The run is a write that other lab users notice: book a reserved slot, away from story 006's maintenance on AGENT02 or SQL01.
- **Maintenance.** Story 006's fixture puts an agent in maintenance, which gives the neither-gray-nor-healthy case. [Lab guide](../tests/fixtures/lab/README.md)

## Questions considered during design

- Which objects define "server alerts": the management server object alone (4 open, 8 in all on 2026-11-20), or the host scope, computer `Recursive` plus watcher `OneLevel` (4 and 12), which takes in roles on the same machine such as SQL.
- Whether agent counts come from the Administration sweep (route A) or capped Agent-class readers (route B).
- Whether "healthy" means available and `Success`, and whether the remainder (available but Warning, Critical or Not monitored, maintenance included) is returned so the counts add up to the total.
- Whether gateways are reported alongside management servers.
- The agent and server bounds, and whether server alerts are an open count or capped rows.
- Under a non-Administrator role, whether a refused server list falls back to the ManagementServer class reader, which has no computer ID and needs extra property reads for the version.
