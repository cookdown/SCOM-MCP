# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Preparing 1.0.0

- The signed build produces a ZIP, a Claude Desktop bundle and matching checksums. Maintainers retrieve them from Actions while the repository is private and from private Azure Blob Storage once the source is public. [Download a signed build](docs/releasing.md#download-a-signed-build)
- Operators can report bugs, request features and share community feedback through the [Raising an issue guide](docs/wiki/Raising-an-issue.md).

## 0.1.x

First release. An MCP server that reads a SCOM management group: what is alerting now, why it
is alerting, and how a counter has behaved over time.

### Added

- **MCP server over stdio**, targeting .NET Framework 4.8 because the SCOM SDK's WCF client
  cannot run on .NET 8 or later. Diagnostics go to `stderr`; `stdout` carries only the
  protocol.
- **`scom_query_alerts`** — live alerts from the SCOM SDK, filtered by severity, resolution
  state, name, entity and time raised. Criteria are built from an allow-list and escaped.
- **`scom_get_alert`** — everything SCOM holds about one alert: description, the monitor or
  rule and management pack behind it, custom fields, the context that tripped the threshold,
  the audit trail, and the management pack's product knowledge rendered from MAML to Markdown.
- **`scom_find_objects`** — monitored objects by name, health state, maintenance mode or
  class. The entry point that turns a server name into the object id the health tools take.
- **`scom_get_health`** — the tree of monitors beneath an object, which is the console's
  Health Explorer: what is actually failing, rather than that something is. Healthy subtrees
  are pruned rather than walked and filtered.
- **`scom_get_state_changes`** — health transitions over a window, which is what tells a
  condition that broke once from one that is flapping.
- **`scom_get_maintenance_mode`** — what is in maintenance, who set it, why, and when it ends,
  so that silence can be told from health and an expiring window can be seen coming.
- **`scom_get_performance_series`** — performance counter history from the SCOM data
  warehouse, choosing raw, hourly or daily aggregates to suit the requested window. The SQL is
  fully parameterised. `SCOM_RAW_RETENTION` and `SCOM_HOURLY_RETENTION` let that choice
  reflect a deployment's actual grooming rather than SCOM's defaults.
- **Connection to the management group** established lazily and self-healing, so a management
  server that is briefly unreachable does not require a client restart. It connects as the
  Windows user running the server, so SCOM's own role-based scoping applies and no credentials
  are stored.
- **Data warehouse discovery** through the management group, needing only read permission.
- **`ScomSdkResolver`**, which loads Microsoft's SCOM SDK assemblies from the machine's own
  SCOM installation at runtime and tolerates a generation mismatch with the one the server was
  compiled against. Those assemblies are Microsoft's and not redistributable, so they are in
  no release artifact and the packaging script fails the build if one reaches the output.
- **One way to name an object.** Every tool below the alert layer accepts an id, display name,
  path or FQDN, resolved in one place. A name that matches several objects is reported with its
  candidates rather than guessed at, because a computer, its operating system and its health
  service all answer to the computer's name.
- **Bounded results.** Every tool takes a limit and reports truncation, and a truncated
  performance result keeps the most recent samples from every matching series rather than
  filling the budget from the first entity alphabetically.
- **Tool annotations and described results.** Every tool declares the MCP `readOnlyHint`,
  `idempotentHint` and `openWorldHint` annotations, carries a human-readable title, and returns
  structured content against a described output schema, so a client can tell what a tool will
  do before calling it and what each field means afterwards.
- **MCPB bundle and zip packaging**, Authenticode signed, published as a GitHub release with
  checksums.
- **Desktop extension config exposes the SDK path and retention settings**, alongside the
  management server, so a machine without the operations console installed can point at a copy
  of the SDK Binaries, and retention can be matched to a deployment's actual grooming, without
  hand-editing environment variables.
- **Environment variables are `SCOM_SCREAMING_SNAKE_CASE`** — the OS convention — rather than
  mixing that with `SCOM_PascalCase`.

[Unreleased]: https://github.com/cookdown/SCOM-MCP/commits/main
