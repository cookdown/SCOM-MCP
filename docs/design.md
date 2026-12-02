# Design notes

## SDK or data warehouse

The **SDK** supplies alerts, current state, operational performance samples and retained events.
Alert updates and SCOM action execution also use the SDK. The **SQL data warehouse** extends
performance history with raw, hourly and daily data. Its coverage and freshness depend on
grooming, collection and aggregation.

## Identity and capabilities

The local stdio host uses a Windows or configured SCOM account. SCOM applies that account's role
and scope. SQL applies independent permissions and integrated SQL uses the launching Windows
identity. An empty SDK result is limited to what SCOM lets the account see.

Before the MCP server starts, the launcher registers only the methods allowed by its startup
options. One tool collection serves dispatch, discovery and offline help. With the warehouse off,
the locator and repository are absent. With writes off, action discovery gives console routes.
[Launch options and credential precedence](configuration.md)

## Warehouse discovery

The first warehouse call resolves any configured connection override or reads the warehouse
instance through the management group. An ordinary SCOM operator can read that instance within
role scope. A SQL permission denial pauses warehouse attempts for five minutes, independently of
the SDK connection lifecycle. [Warehouse discovery](configuration.md#data-warehouse-discovery)

## Repository layout

```
src/Cookdown.Scom.Mcp.Host/                     net48, x64 — stdio executable and tool contracts
src/Cookdown.Scom.Mcp.Adapter/                  net48, x64 — SCOM SDK and warehouse access
src/Cookdown.Scom.Mcp.Core/                     netstandard2.0 — domain models, limits and policy
src/CookdownCommunity.Scom.Mcp.Core/            netstandard2.0 + net10.0 — criteria, rendering and warehouse query logic
tests/CookdownCommunity.Scom.Mcp.Core.Tests/    net10.0 — cross-platform Core tests
tests/Test-HostModes.ps1                       Windows — offline tests of the built host
```

The Adapter owns the SDK connection, reconnection, credentials and warehouse I/O. The Core
projects keep criteria, SQL construction, data shaping and MAML rendering testable without an SDK
or live management group. The Host fixes the installed catalogue for the life of the process.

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

## Naming an object

SDK operations use monitored object IDs. The Adapter shares one resolver between `scom_get_health`
and `scom_get_state_changes` for callers that supply an object name or path.

A name that matches several objects is reported, not guessed at. This is the common case
rather than an edge one — a computer, its operating system, its health service and several of
its disks all answer to the computer's name — and picking the first would silently answer a
different question. The error carries the candidates and their full names, which include the
class, so the next call can be exact. That costs a round trip and is worth it: the alternative
is a confident answer about the wrong object.

## Bounding the walk

Two of these tools read structures with no natural size. A health tree can hold hundreds of
monitors, and state change history is stored per monitor, so reading "the object's history"
means one round trip per monitor.

`scom_get_health` reads the local object hierarchy and can include healthy monitors. The canonical
`scom_get_object_health_tree` follows Warning and Error branches across dependency roll-ups to
member objects. Some healthy roll-ups can hide unhealthy descendants, so pruning defines the
coverage of the default view. `scom_get_state_changes` reads retained history for selected monitors
and reports the scope and whether the result reached a cap.

## Knowledge articles

Product knowledge is authored as MAML and rendered by the console for a human. Handing that XML
to a model would spend most of the tokens on angle brackets, so `KnowledgeRenderer` reduces it
to Markdown: the author's headings, paragraphs and lists, and nothing else.

It is deliberately forgiving. The stored content is a fragment with several root elements
rather than a document, its namespace prefixes are not reliably declared, and packs converted
from Operations Manager 2005 hold HTML instead. So the XML path is tried with DTD processing
off, and anything that will not parse falls through to tag stripping — the failure mode is
plain text, never an error, because an article that renders badly is still worth more than no
article at all.

## Roadmap

The [tool catalogue](wiki/Tools.md) covers triage, group and estate health, monitoring configuration,
SDK and optional SQL performance, and opt-in alert updates and actions. Proposals for maintenance
management, management pack authoring and network-hosted deployments are tracked in the
[roadmap](wiki/Roadmap.md).
