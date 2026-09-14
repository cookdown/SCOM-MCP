# Cookdown SCOM MCP

**Ask an AI assistant about your SCOM environment, in plain English.**

This is an open source [MCP](https://modelcontextprotocol.io) server for Microsoft System Center
Operations Manager. MCP — the Model Context Protocol — is a standard way to give an AI assistant
access to a system it would otherwise know nothing about. Install this server, and assistants
like Claude Desktop or Claude Code can read your management group and answer questions such as:

> _"What critical alerts came in overnight that nobody has picked up?"_
>
> _"Show me processor time on SQL01 over the last month — has it been creeping up?"_
>
> _"Anything unresolved on the Exchange servers older than a week?"_

The assistant works out which queries to run and summarises what it finds. You do not write
criteria expressions, and you do not need to know any of the below to use it.

> **Status: early days.** Seven read-only tools are implemented. More are coming — see the
> [roadmap](docs/design.md#roadmap).

**It only ever reads.** There is no way for the assistant to acknowledge an alert, set
maintenance mode, or change anything at all. Writes are planned, but they will be opt-in.

## What it can do today

A "tool" is one thing the assistant is allowed to do. This server provides seven:

| Tool                          | What the assistant can do with it                                                                |
| ----------------------------- | ------------------------------------------------------------------------------------------------- |
| `scom_query_alerts`           | Query live alerts by severity, resolution state, name, entity and time raised.                   |
| `scom_get_alert`              | Read one alert in full: description, context, custom fields, history, and the product knowledge. |
| `scom_find_objects`           | Find monitored objects by name, health state, maintenance mode or class.                         |
| `scom_get_health`             | Read the tree of monitors beneath an object — the console's Health Explorer.                     |
| `scom_get_state_changes`      | Read an object's health transitions over time, which is how flapping shows up.                   |
| `scom_get_maintenance_mode`   | See what is in maintenance mode, who set it, why, and when it ends.                              |
| `scom_get_performance_series` | Read performance counter history, picking raw, hourly or daily data automatically.               |

Between them they cover the loop an operator runs by hand: find the alert, read what it means,
identify the machine, and find the monitor that is actually failing.

Everything except performance history comes from the SCOM SDK; performance history comes from
the data warehouse. That split is familiar to anyone who has written a SCOM report, and the
[design notes](docs/design.md#sdk-or-data-warehouse) explain why it matters here.

## Before you start

You will need:

- **A Windows machine** that can reach a SCOM management server. Your own workstation is fine —
  it does not have to run _on_ a management server.
- **The SCOM operations console installed on that machine.** This is how the server gets
  Microsoft's SCOM SDK assemblies, which Microsoft does not permit anyone to redistribute, so
  the download cannot include them. No console? There is a
  [way round it](docs/scom-sdk.md#at-runtime) using a copy of `SDK Binaries` from your
  management server.
- **.NET Framework 4.8**, which is already on Windows 10 1903+ and Windows Server 2019+.
- **A SCOM account with at least Read-Only Operator rights.** Which is to say, your own — the
  server runs as you, and shows you exactly what the console would.

Performance history needs one extra permission on the data warehouse database that SCOM rights
do not cover. It is two lines of SQL, and it is easiest to sort out when something fails — see
[Troubleshooting](#troubleshooting).

## Install

### Claude Desktop

1. Download `cookdown-scom-mcp.mcpb` from the
   [latest release](https://github.com/cookdown/SCOM-MCP/releases/latest).
2. Open the file. Claude Desktop recognises it and asks you to confirm the install.
3. When prompted, enter the name of your management server, for example
   `scom-ms01.contoso.com`.
4. Start a new conversation and ask it something about your environment.

### Claude Code, or another MCP client

1. Download and unzip `cookdown-scom-mcp.zip` from the
   [latest release](https://github.com/cookdown/SCOM-MCP/releases/latest).
2. Register the executable with your client. In Claude Code:

   ```bash
   claude mcp add scom --env SCOM_SERVER=scom-ms01.contoso.com -- C:\path\to\cookdown-scom-mcp.exe
   ```

   Or, in any client that takes MCP configuration as JSON:

   ```json
   {
     "mcpServers": {
       "scom": {
         "command": "C:\\path\\to\\cookdown-scom-mcp.exe",
         "env": {
           "SCOM_SERVER": "scom-ms01.contoso.com"
         }
       }
     }
   }
   ```

`SCOM_SERVER` is the only setting most people need. The rest are in the
[configuration reference](docs/configuration.md).

### Checking what you downloaded

You are putting this next to a management server, so it is worth thirty seconds. Compare the
file against `SHA256SUMS.txt` from the same release:

```powershell
Get-FileHash .\cookdown-scom-mcp.mcpb -Algorithm SHA256
```

The executable is also Authenticode signed, and the signer is **Squared Up Ltd**: Cookdown
builds and maintains this server, Squared Up Ltd holds the copyright and publishes it, so
Squared Up is the name Windows shows you.

## Your first questions

Good ones to start with, because you can check the answers against the console:

- _"List critical alerts raised in the last 24 hours."_
- _"What are the top unresolved alerts by age?"_
- _"Take the oldest critical alert and tell me what the management pack says to do about it."_
- _"Why is <a server you know> unhealthy?"_
- _"Has anything been flapping on <a server you know> this week?"_
- _"What is in maintenance mode, and what comes out of it in the next two hours?"_
- _"Chart available memory on <a server you know> for the past week."_

Two things worth knowing when you read the answers:

- **You will only ever see what your SCOM account can see.** The server does not hold
  credentials of its own or make any access decision — it connects as you and lets SCOM apply
  your role scoping, exactly as the console does. So an empty result can mean "not visible to
  you" rather than "nothing there".
- **The assistant can be wrong.** It is summarising real data, but it is still a language model,
  so treat anything surprising as a lead to verify in the console rather than a finding.

## Troubleshooting

| What you see                                         | What it means                                                                                                                                                                      |
| ---------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Alert queries work, performance queries fail         | The data warehouse needs a SQL permission that SCOM rights do not grant. Two lines for a DBA — see [data warehouse permissions](docs/configuration.md#data-warehouse-permissions). |
| A warning at startup about SCOM SDK assemblies       | The machine has no operations console. Point `SCOM_SDK_PATH` at a copy of `SDK Binaries` — see [SCOM SDK assemblies](docs/scom-sdk.md#at-runtime).                                 |
| A performance series starts later than you asked for | Your grooming is shorter than the server assumes. Set the retention variables to match — see [retention settings](docs/configuration.md#retention-settings).                       |
| `MissingMethodException`                             | The management group is older than SCOM 2016, the practical minimum. See [SCOM versions](docs/scom-sdk.md#scom-versions).                                                          |
| Results look thin, or objects you expect are missing | Most likely role scoping. Check the same query in the console as the same user.                                                                                                    |
| _"matched N monitored objects, so it is ambiguous"_  | Expected, not a fault. A computer, its operating system and its health service all answer to the computer's name, so the assistant is asked to pick one of the ids it was handed.  |
| A health question comes back with no monitors at all  | Healthy monitors are left out unless asked for, so an object with nothing wrong has nothing to report. Ask for the healthy ones to see the whole tree.                              |

Still stuck? [Open an issue](https://github.com/cookdown/SCOM-MCP/issues) — the startup log,
which names the SDK version it loaded and the management group it reached, is the most useful
thing to include.

## Security

The short version: no credentials are stored or transmitted, nothing is written to SCOM, and
nothing leaves your network except the data your assistant sends to its own model provider —
which is the same consideration as pasting console output into a chat window.

Two things to weigh before deploying:

- **Run it as a Read-Only Operator**, not an administrator. The server deliberately makes no
  access decisions of its own, so the account's scoping is the control.
- **SCOM alert text is untrusted input.** It originates on monitored systems, and an assistant
  reads it. [SECURITY.md](SECURITY.md) sets out the full threat model.

Found a vulnerability? Please report it privately, as described in [SECURITY.md](SECURITY.md).

## Going further

| If you want to…                                    | Read                                             |
| -------------------------------------------------- | ------------------------------------------------ |
| Tune settings, grooming, or warehouse discovery    | [Configuration reference](docs/configuration.md) |
| Understand how the SCOM SDK is found and versioned | [SCOM SDK assemblies](docs/scom-sdk.md)          |
| Know why it is built this way, and what is next    | [Design notes](docs/design.md)                   |
| Verify a download, or build artifacts yourself     | [Releases](docs/releasing.md)                    |
| Contribute code                                    | [CONTRIBUTING.md](CONTRIBUTING.md)               |

Contributions are very welcome, and you do not need a SCOM estate to make one: most of the
logic lives in a `Core` project with no SCOM dependency, which builds and tests on any OS.

```bash
git clone https://github.com/cookdown/SCOM-MCP.git
cd SCOM-MCP
dotnet test    # Core tests — no SCOM, no Windows needed
```

[CONTRIBUTING.md](CONTRIBUTING.md) covers the rest, including how to build the full server.

## Licence

MIT — see [LICENSE](LICENSE). Bundled third-party components are listed in
[THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

Microsoft's SCOM SDK assemblies are **not** included in this repository or in anything it
releases. They are not redistributable, so the server loads them from the SCOM installation on
your own machine, under your own System Center licence.

Authored by Cookdown. Published by Squared Up Ltd. Microsoft, System Center and SCOM are
trademarks of the Microsoft group of companies. This project is not affiliated with, endorsed
by, or sponsored by Microsoft.
