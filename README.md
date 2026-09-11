# Cookdown SCOM MCP

Cookdown's open source [Model Context Protocol](https://modelcontextprotocol.io) server for
Microsoft System Center Operations Manager.

It lets an MCP client — Claude Code, Claude Desktop, or anything else that speaks the protocol
— read a SCOM management group: what is alerting now, and how a counter has behaved over time.

Built against the [2026-07-28 MCP specification](https://modelcontextprotocol.io/specification/2026-07-28)
using the official [C# SDK](https://github.com/modelcontextprotocol/csharp-sdk) v2, and runs as
a local stdio process alongside SCOM.

> **Status: early scaffold.** Two tools are implemented end to end to prove the architecture.
> See [Roadmap](#roadmap).

## Tools

| Tool | Source | What it does |
| --- | --- | --- |
| `scom_query_alerts` | SCOM SDK | Query live alerts by severity, resolution state, name, entity and time raised. |
| `scom_get_performance_series` | Data warehouse | Read performance counter history, auto-selecting raw, hourly or daily aggregates. |

The split is deliberate and is the main thing to understand about SCOM. The **SDK** answers
"what is true right now" and is the only route to writes. The **data warehouse** answers "what
happened over time" and pre-aggregates it, so a month of CPU data is a few hundred rows rather
than a few million. Alerts must come from the SDK because the warehouse lags by an aggregation
cycle; trends must come from the warehouse because the operational database grooms history away.

## Requirements

- **Windows**, with network access to a SCOM management server
- **.NET Framework 4.8**, which ships with Windows 10 1903+ and Windows Server 2019+
- A **SCOM user account** — the server uses the identity it runs as, and takes no credentials
- **Microsoft's SCOM SDK assemblies on the machine** — the operations console installed, or a
  copy of `SDK Binaries` from your management server. They are not redistributable, so the
  download does not include them; see [SCOM SDK assemblies](#scom-sdk-assemblies).

It does not have to run *on* a management server.

### Data warehouse access is a separate permission

`scom_query_alerts` works with ordinary SCOM permissions. `scom_get_performance_series` reads
the warehouse database directly, and **SCOM operator rights do not grant that** — it is a SQL
Server permission. If performance queries fail while alerts work, this is why. Ask a DBA to run:

```sql
-- Against the SCOM data warehouse database (usually OperationsManagerDW)
CREATE USER [DOMAIN\username] FOR LOGIN [DOMAIN\username];
EXEC sp_addrolemember 'OpsMgrReader', 'DOMAIN\username';
```

The server detects this case and says so, rather than surfacing a raw SQL error.

## Authorization

There is none, by design.

The server connects to SCOM as the Windows user that launched it and lets SCOM apply that
user's role scoping server-side. A user querying through this server sees exactly what they
would see in the operations console — no more. We never take a credential, never cache one, and
never make an access decision of our own.

This is the strongest argument for running as a local stdio process rather than a remote
service: identity is already correct, with nothing to plumb and nothing to get wrong. Note the
corollary when reading results: an empty result may mean "not visible to you" rather than
"does not exist".

## Install

### One click, in Claude Desktop

Download `cookdown-scom-mcp.mcpb` from the
[latest release](https://github.com/cookdown/SCOM-MCP/releases/latest) and open it.
Claude Desktop installs it and prompts for your management server name.

The machine needs its own copy of the SCOM SDK assemblies, which a machine with the
operations console already has — see [Requirements](#requirements).

### Claude Code, or any config-driven client

Download and unzip `cookdown-scom-mcp.zip` from the
[latest release](https://github.com/cookdown/SCOM-MCP/releases/latest), then:

```bash
claude mcp add scom -- C:\path\to\cookdown-scom-mcp.exe
```

Or by hand, in your client's MCP configuration:

```json
{
  "mcpServers": {
    "scom": {
      "command": "C:\\path\\to\\cookdown-scom-mcp.exe",
      "env": {
        "SCOM_Scom__ManagementServer": "scom-ms01.contoso.com"
      }
    }
  }
}
```

Verify a download against `SHA256SUMS.txt` from the same release.

Release binaries are Authenticode signed by **Squared Up Ltd** — Cookdown authors and maintains
this server, Squared Up Ltd holds the copyright and publishes it, so Squared Up Ltd is the name
Windows shows you.

### From source

```powershell
git clone https://github.com/cookdown/SCOM-MCP.git
cd SCOM-MCP
dotnet build src\CookdownCommunity.Scom.Mcp\CookdownCommunity.Scom.Mcp.csproj -c Release
```

This requires the SCOM operations console on the build machine — see
[SCOM SDK assemblies](#scom-sdk-assemblies).

## Configuration

Every setting is optional. Configure via environment variables prefixed `SCOM_`, or an
`appsettings.json` beside the executable.

| Setting | Environment variable | Default | Notes |
| --- | --- | --- | --- |
| `Scom:ManagementServer` | `SCOM_Scom__ManagementServer` | `localhost` | The management server to connect to. |
| `Scom:ConnectionCheckInterval` | `SCOM_Scom__ConnectionCheckInterval` | `00:00:15` | How often to re-verify a connection's health. |
| `Scom:DataWarehouseConnectionString` | `SCOM_Scom__DataWarehouseConnectionString` | *(discovered)* | Overrides warehouse discovery. |
| `Scom:DataWarehouseQueryTimeout` | `SCOM_Scom__DataWarehouseQueryTimeout` | `00:01:00` | Timeout for warehouse queries. |
| `Scom:RawDataRetention` | `SCOM_Scom__RawDataRetention` | `10.00:00:00` | How long this deployment keeps raw performance samples. |
| `Scom:HourlyDataRetention` | `SCOM_Scom__HourlyDataRetention` | `400.00:00:00` | How long it keeps hourly aggregates. |

Set the retention settings to match your grooming. `scom_get_performance_series` chooses an
aggregation level from them, and a group that grooms raw samples at two days, asked for five,
would otherwise return a series that quietly starts two days ago.

The warehouse is normally discovered through the management group by reading the
`Microsoft.SystemCenter.DataWarehouse` instance, which needs only ordinary read permission.
The obvious alternative — `Administration.Settings.GetDefaultValue` — requires SCOM
administrator rights and so fails for exactly the read-only operator this server expects to run
as. Set the connection string explicitly only if discovery cannot work for you.

## Repository layout

```
src/CookdownCommunity.Scom.Mcp/         net48 — the MCP server: stdio host, SCOM SDK, warehouse access
src/CookdownCommunity.Scom.Mcp.Core/    netstandard2.0 + net10.0 — logic with no SCOM dependency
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
closed without a fix). There is no Node or Python binding either, so the alternatives to
.NET Framework are all worse:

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

## Developing

The server builds on macOS and Linux as well as Windows, which is useful because most of the
code does not need SCOM. It cannot *run* anywhere but Windows.

```bash
# Point the build at a copy of the SCOM SDK assemblies
export SCOM_SDK_PATH=/path/to/SDK\ Binaries

dotnet build          # whole solution, including the net48 server
dotnet test           # Core tests — no SCOM or Windows needed
```

On Windows with the operations console installed, `SCOM_SDK_PATH` is unnecessary: the build
finds the assemblies under `Program Files` automatically. Contributors who have neither can
still build and test `Core`, which holds most of the logic — see
[CONTRIBUTING.md](CONTRIBUTING.md).

### SCOM SDK assemblies

The `Microsoft.EnterpriseManagement.*` assemblies are Microsoft's, and no public licence grants
a right to redistribute them, so this project **ships none of them** — not in this repository,
and not in any release artifact. Compiling against them is a separate matter, and needs only a
licensed copy on the build machine. Enforced in three places: `<Private>false</Private>` on the
`Reference` items, a check in `packaging/build-bundle.ps1` that **fails the build** if one
reaches the output, and `*.dll` in `.gitignore` as a backstop.

Every third-party SCOM integration works this way, which is why the machine running the server
needs its own copy.

#### At runtime

Usually nothing to do: a machine with the operations console has these assemblies in the GAC and
normal binding finds them. Otherwise `ScomSdkResolver` looks in `%SCOM_SDK_PATH%`, then beside
`cookdown-scom-mcp.exe`, then the `Server` and `Console` `SDK Binaries` folders of any SCOM
install under `Program Files`.

So a machine without SCOM can still run the server: copy `SDK Binaries` from your management
server — your own licensed copy — and point `SCOM_SDK_PATH` at it, or drop the contents beside
the executable. The server logs which copy it loaded, and warns at startup if it finds none.

#### SCOM versions

We compile against the SCOM 2016 SDK (7.0.5000.0), deliberately old: an older SDK reaches more
management servers than a newer one. Three things can mismatch, handled differently:

| Mismatch | How it is handled |
| --- | --- |
| The installed SDK is a **different generation** from the one we compiled against | The strong-named reference will not bind, so `ScomSdkResolver` loads the installed copy explicitly. An `AssemblyResolve` hook is not version-checked, which is exactly why it is the mechanism. |
| The installed SDK is a **different version** from the **management server** it talks to | The SDK's wire protocol is compatible across generations, and an older client talking to a newer management server is the supported direction — the same thing SquaredUp Dashboard Server relies on. |
| The install lives in an **unexpected folder** | The folder name carries the generation only sometimes — 2019+ use `Microsoft System Center`, 2016 used `Microsoft System Center 2016` — so the resolver enumerates rather than guessing. Anything stranger: set `SCOM_SDK_PATH`. |

So **SCOM 2016 is the practical minimum** and newer is fine; older may be missing SDK members
this server calls, surfacing as a `MissingMethodException`. The startup log names the version
loaded, which is the first thing to check on any version problem.

#### At build time

1. `-p:ScomSdkPath=...`
2. `$SCOM_SDK_PATH`
3. `%ProgramFiles%\Microsoft System Center\Operations Manager\Server\SDK Binaries`
4. `%ProgramFiles%\Microsoft System Center\Operations Manager\Console\SDK Binaries`

Releases take them from a private Azure Storage container instead, so no build machine needs
SCOM installed — see [docs/publishing.md](docs/publishing.md). CI therefore only builds `Core`
on public runners, since the server project has nothing to compile against there.

## Roadmap

Two tools exist to prove the shape. The audit that informed this design mapped a much larger
surface, to be added read-first:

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

## Contributing

Issues and pull requests are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md). Most of the
codebase builds and tests without SCOM installed, which is deliberate: it keeps the project
contributable by people who do not have a management group to hand.

Security issues should be reported privately — see [SECURITY.md](SECURITY.md), which also sets
out the threat model. Two points there are worth reading before you deploy: run the server as a
Read-Only Operator rather than an administrator, and treat SCOM alert text as untrusted input,
because it originates from monitored systems.

## Releasing

Tag a version and CI does the rest — builds the artifacts, publishes a GitHub release, and
registers the new version with the official MCP registry as `com.cookdown/scom-mcp`:

```bash
git tag v0.1.0 && git push origin v0.1.0
```

First-time setup (domain verification and a SCOM-equipped build runner) is documented in
[docs/publishing.md](docs/publishing.md).

## Licence

MIT — see [LICENSE](LICENSE). Bundled third-party components are listed in
[THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

Microsoft's SCOM SDK assemblies are **not** included in this repository or in any artifact it
produces — they are not redistributable, so the server loads them from the SCOM installation on
the machine instead, and their use is governed by your own System Center licence. See
[SCOM SDK assemblies](#scom-sdk-assemblies) and
[THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

Authored by Cookdown. Published by Squared Up Ltd. Microsoft, System Center and SCOM are
trademarks of the Microsoft group of companies. This project is not affiliated with, endorsed
by, or sponsored by Microsoft.
