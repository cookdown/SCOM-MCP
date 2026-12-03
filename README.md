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

The default launch is read-only. Recent performance comes through the SCOM SDK and SQL warehouse
history is available on request. Add `--disable-data-warehouse` to turn off warehouse access, or
`--enable-writes` to expose alert updates and supported actions under the configured SCOM account.
The switches can be used together. [Configuration reference](docs/configuration.md)

## What it can do today

| Operator question | Tools |
| --- | --- |
| Which alerts need attention? | `scom_find_alerts` finds active alerts of any age and supports state, severity, name, object and raised-time filters. `scom_list_recent_alerts` includes recently raised closed alerts. `scom_get_alert` can read the raising workflow, context, audit history, custom fields and knowledge. |
| Which object and monitor are involved? | `scom_find_objects` finds estate-wide candidates with distinct object IDs. Read detail with `scom_get_object`, trace dependency health with `scom_get_object_health_tree`, or inspect the local Health Explorer hierarchy with `scom_get_health`. `scom_get_state_changes` reads individual monitor transitions. |
| Is the object in maintenance? | `scom_list_maintenance` shows current windows and can filter by name and scheduled end time. `scom_get_timeline` adds retained object or alert events. |
| Which configuration applies? | Inspect the management group, installed packs, applicable monitoring, effective Enabled settings and workflows. |
| How did a counter change? | `scom_list_performance_counters` and `scom_get_performance_data` use SDK samples. `scom_get_performance_series` reads optional raw, hourly or daily SQL history by counter name. |
| What can I do about this alert? | `scom_get_alert_actions` discovers applicable actions and console routes. With writes enabled, `scom_update_alert` can update one alert, and `scom_execute_action` can preview and run a supported action after approval. |

Ask for the installed tools or call `scom_get_help` with `{}`. It works offline and reflects
the current launch options. [Full tool catalogue](https://github.com/cookdown/SCOM-MCP/wiki/Tools), [Design notes](docs/design.md#sdk-or-data-warehouse)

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
- **A SCOM account with at least Read-Only Operator rights.** Use your Windows sign-in or a
  separate account saved in your Windows Credential Manager.

SQL warehouse history also requires SQL read permission. Integrated SQL uses the Windows account
launching the host, even if the SDK uses a separate saved account. [Data warehouse permissions](docs/configuration.md#data-warehouse-permissions)

## Install

### Claude Desktop

1. Get the signed `cookdown-scom-mcp.mcpb` and matching `SHA256SUMS.txt`
   from your administrator. [Package and download guide](docs/releasing.md)
2. Open the file. Claude Desktop recognises it and asks you to confirm the install.
3. Enter the name of your management server, for example `scom-ms01.contoso.com`.
   **Disable SQL warehouse history** and **Enable SCOM write operations** are independent choices.
4. Restart Claude Desktop after changing extension settings. In a new chat, verify the
   management group and SCOM identity with `scom_test_connection`.

### Claude Code, or another MCP client

1. Get the signed `cookdown-scom-mcp.zip` and matching `SHA256SUMS.txt` from
   your administrator, verify the checksum, and unzip the package. [Package and download guide](docs/releasing.md)
2. Keep the executable with the other extracted files. Use `Install-CookdownScomMcp.ps1 -Client Code`
   to register it for Claude Code, or register it directly.

   ```bash
   claude mcp add scom --env SCOM_SERVER=scom-ms01.contoso.com -- 'C:\path\to\cookdown-scom-mcp.exe'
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

To set a different mode, pass `-DisableDataWarehouse` or `-EnableWrites` to the setup script.
For manual registration, append the equivalent host switch after the executable in the CLI
command or add it to the JSON `args` array. Restart the client after changing modes.
[ZIP setup options](tools/setup/README.md), [Configuration reference](docs/configuration.md)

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
- _"How low did free disk space get on SQL01 over the weekend, and were there alerts around that time?"_

Two things worth knowing when you read the answers:

- **SCOM applies the configured account's role and scope.** An empty result can also mean
  the account has no visibility into the requested data. A separate SQL login scope applies to
  warehouse history.
- **The assistant can be wrong.** It is summarising real data, but it is still a language model,
  so treat anything surprising as a lead to verify in the console rather than a finding.

## Troubleshooting

| What you see                                         | What it means                                                                                                                                                                      |
| ---------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| SDK reads work and SQL history returns an access error | Ask a DBA to check the SQL login and warehouse role. [Data warehouse permissions](docs/configuration.md#data-warehouse-permissions) |
| A warning at startup about SCOM SDK assemblies       | The machine has no operations console. Point `SCOM_SDK_PATH` at a copy of `SDK Binaries` — see [SCOM SDK assemblies](docs/scom-sdk.md#at-runtime).                                 |
| A performance series starts later than you asked for | Your grooming is shorter than the server assumes. Set the retention variables to match — see [retention settings](docs/configuration.md#retention-settings).                       |
| `MissingMethodException`                             | The management group is older than SCOM 2016, the practical minimum. See [SCOM versions](docs/scom-sdk.md#scom-versions).                                                          |
| Results look thin, or objects you expect are missing | Most likely role scoping. Check the same query in the console as the same user.                                                                                                    |
| _"matched N monitored objects, so it is ambiguous"_  | Expected, not a fault. A computer, its operating system and its health service all answer to the computer's name, so the assistant is asked to pick one of the ids it was handed.  |
| A health question comes back with no monitors at all  | Healthy monitors are left out unless asked for, so an object with nothing wrong has nothing to report. Ask for the healthy ones to see the whole tree.                              |

Still stuck? [Report a bug](https://github.com/cookdown/SCOM-MCP/issues/new?template=bug_report.yml) — the startup log,
which names the SDK version it loaded and the management group it reached, is the most useful
thing to include.

## Security

Use a Read-Only Operator for investigation. When writes are enabled, grant only the SCOM
permissions needed for the approved operations. Alert bodies, knowledge and action output are
untrusted data. Your MCP client can send tool results to its configured model provider.
[Security policy and threat model](SECURITY.md)

Found a vulnerability? Please report it privately, as described in [SECURITY.md](SECURITY.md).

## Going further

| If you want to…                                    | Read                                             |
| -------------------------------------------------- | ------------------------------------------------ |
| Tune settings, grooming, or warehouse discovery    | [Configuration reference](docs/configuration.md) |
| Understand how the SCOM SDK is found and versioned | [SCOM SDK assemblies](docs/scom-sdk.md)          |
| Know why it is built this way, and what is next    | [Design notes](docs/design.md)                   |
| Verify a download, or build artifacts yourself     | [Releases](docs/releasing.md)                    |
| Contribute code                                    | [CONTRIBUTING.md](CONTRIBUTING.md)               |

## Feedback and contributions

How did Cookdown SCOM MCP work on your last shift? Tell us which tool helped, where a walkthrough was unclear, or what you still had to do in the console. [Raising an issue](https://github.com/cookdown/SCOM-MCP/wiki/Raising-an-issue) explains how to share feedback, report a bug or request a feature.

Documentation and code contributions are welcome. Describe what you changed and how you checked it in the [pull request template](.github/PULL_REQUEST_TEMPLATE.md). You do not need a SCOM estate to contribute. Most of the
logic lives in `CookdownCommunity.Scom.Mcp.Core`, which builds and tests on any OS.

```bash
git clone https://github.com/cookdown/SCOM-MCP.git
cd SCOM-MCP
dotnet test tests/CookdownCommunity.Scom.Mcp.Core.Tests/CookdownCommunity.Scom.Mcp.Core.Tests.csproj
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
