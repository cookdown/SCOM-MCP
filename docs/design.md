# Design notes

## SDK or data warehouse

The two tools read from two different places, and that split is the main thing to understand
about SCOM. The **SDK** answers "what is true right now" and is the only route to writes. The
**data warehouse** answers "what happened over time" and pre-aggregates it, so a month of CPU
data is a few hundred rows rather than a few million.

Alerts must come from the SDK because the warehouse lags by an aggregation cycle; trends must
come from the warehouse because the operational database grooms history away.

## No authorization layer, by design

The server connects to SCOM as the Windows user that launched it and lets SCOM apply that
user's role scoping server-side. A user querying through this server sees exactly what they
would see in the operations console — no more. We never take a credential, never cache one, and
never make an access decision of our own.

This is the strongest argument for running as a local stdio process rather than a remote
service: identity is already correct, with nothing to plumb and nothing to get wrong. Note the
corollary when reading results: an empty result may mean "not visible to you" rather than
"does not exist".

## Warehouse discovery

The server finds the data warehouse through the management group rather than through
`Administration.Settings.GetDefaultValue`, because the latter requires SCOM administrator rights
and would fail for exactly the read-only operator this server expects to run as. See
[Configuration](configuration.md#data-warehouse-discovery).

## Repository layout

```
src/CookdownCommunity.Scom.Mcp/                net48 — the MCP server: stdio host, SCOM SDK, warehouse access
src/CookdownCommunity.Scom.Mcp.Core/           netstandard2.0 + net10.0 — logic with no SCOM dependency
tests/CookdownCommunity.Scom.Mcp.Core.Tests/   net10.0 — runs on any OS
```

The `Core` boundary is load-bearing rather than cosmetic. Criteria building, warehouse
resolution selection, SQL construction and result limits all live there, with no reference to
the SCOM SDK, which means most of the codebase builds and tests on any machine. Only the thin
`ScomConnection` / `DataWarehouseLocator` / repository seam needs Windows and a live management
group.

## Why .NET Framework

Because the SCOM SDK leaves no choice. `Microsoft.EnterpriseManagement.*` is a .NET Framework
library whose WCF client does not work on .NET 8 or later — it needs
`EndpointIdentity.CreateSpnIdentity` and an `EndpointAddress` constructor that the modern WCF
client packages do not implement ([dotnet/wcf#5396](https://github.com/dotnet/wcf/issues/5396),
closed without a fix). There is no Node or Python binding either, so the alternatives are all
worse:

- **The SCOM REST API** (`/OperationsManager/data/...`) is real but narrow: alerts, state,
  objects, classes, rules and groups only. No task execution, no maintenance mode, no
  warehouse aggregates; docs frozen around 2020; requires the Web Console role.
- **The `OperationsManager` PowerShell module** requires the console installed on the user's
  machine, costs seconds per module load, and adds a serialization layer for no benefit.
- **A TypeScript server with a .NET sidecar** works, but means two runtimes on a SCOM box, two
  build chains and a hand-rolled IPC protocol — a lot of moving parts for a server whose whole
  job is wrapping a .NET Framework object model.

The official C# SDK removes most of the sting: v2 implements the current 2026-07-28 revision and
ships a `netstandard2.0` target, so net48 gets the latest protocol with no compromise.

## Roadmap

Two tools exist to prove the shape. The rest is planned, read-first:

- **Topology** — find and get objects, classes, groups, relationships, containment hierarchy
- **Health** — health state, monitor trees, monitor state changes, rules
- **Alerts** — single alert detail, resolution states, alert knowledge rendered as Markdown
- **History** — state/availability history, SLA and SLO results
- **Writes**, gated behind tool annotations and a confirmation round trip: update alert
  resolution state and owner, set maintenance mode, and run SCOM tasks. Task execution is
  arbitrary remote code execution by design, so it will ship disabled with an opt-in allow-list
  of task IDs.

Also planned: the class hierarchy and installed management pack list exposed as MCP resources
with a cache TTL, so a model can orient itself without spending tool calls.
