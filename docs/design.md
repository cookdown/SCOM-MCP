# Design notes

## SDK or data warehouse

The tools read from two different places, and that split is the main thing to understand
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
resolution selection, SQL construction, knowledge article rendering and result limits all live
there, with no reference to the SCOM SDK, which means most of the codebase builds and tests on
any machine. Only the thin `ScomConnection` / `EntityResolver` / `DataWarehouseLocator` /
repository seam needs Windows and a live management group.

That boundary is also why the MAML renderer lives in `Core` rather than beside the SDK call
that fetches the article: it is the fiddliest logic in the server and the part most in need of
tests, and putting it there is what makes those tests runnable without SCOM.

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

Everything below the alert layer acts on "an object", and the name a person has is not the id
the SDK wants. Resolution therefore lives in one place, `EntityResolver`, rather than in each
tool: if `scom_get_health` and `scom_get_state_changes` each decided what counted as a match,
the same phrasing would mean two different things.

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

Both are bounded by what the question is actually for. `scom_get_health` prunes healthy
subtrees rather than walking and filtering them, which is sound because a healthy monitor rolls
up healthy children — so the pruning costs no answers and usually reduces hundreds of monitors
to the handful that are failing. `scom_get_state_changes` reads the currently unhealthy
monitors unless told which one to read, and caps how many it will examine, reporting which ones
it covered.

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

Seven tools cover triage: find the alert, read what it means, identify the object, find the
failing monitor, and check it is not simply in maintenance. The rest is planned, read-first:

- **Estate health** — agents by state and version, management servers, group membership
- **Configuration** — installed management packs, rules and monitors, overrides
- **Reporting** — alert statistics for tuning, availability over a window
- **Topology** — classes, relationships, containment hierarchy
- **Writes**, gated behind tool annotations and a confirmation round trip: update alert
  resolution state and owner, set maintenance mode, and run SCOM tasks. Task execution is
  arbitrary remote code execution by design, so it will ship disabled with an opt-in allow-list
  of task IDs.

Also planned: the class hierarchy and installed management pack list exposed as MCP resources
with a cache TTL, so a model can orient itself without spending tool calls.
