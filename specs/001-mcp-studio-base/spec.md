# Feature Specification: SCOM connection proof on the Cookdown SCOM MCP base

**Created**: 2026-11-17

**Status**: Implemented

**Input**: Owner draft "MCP Studio base and SCOM connection shell" (2026-11-17), reshaped to one story in the clarification round (see [Decisions](#decisions)).

**Source**: SCOM MCP class diagram (whiteboard), layers "MCP host" and "Adapter"; reference implementation `cookdown-scom-mcp` (`Program.cs`, `Scom/ScomConnection.cs`, `Scom/ScomSdkResolver.cs`, `Options/ScomOptions.cs`, `Cookdown.Scom.Mcp.csproj`).

## Goal

From an MCP client, a developer calls `scom_test_connection` and learns whether the server holds a live connection to the configured SCOM management group, and as which identity.

**Pass**: against the lab management group the call returns `isConnected: true` with the group name and the identity SCOM reports for the session. **Fail**: anything else.

## Domain handoff

| Item | Value |
|---|---|
| Known SDK call | `new ManagementGroup(settings)`, where `settings = new ManagementGroupConnectionSettings(managementServer)`. The constructor connects. Then `ManagementGroup.IsConnected`, `ManagementGroup.Name` and `ManagementGroup.GetUserName()`. |
| Known target | The lab management group. Server, group and account names are supplied in local configuration and appear only sanitised in the story's record. |
| Expected output | `{ "isConnected": true, "managementServer": "<name>", "managementGroup": "<ManagementGroup.Name>", "identity": "<DOMAIN\\user>" }` |
| Likely trap | The reported identity is not the one SCOM saw. The reference implementation logs `WindowsIdentity.GetCurrent().Name` (the process account), which is wrong as soon as `SCOM_USERNAME` names a different account. Echoing `SCOM_USERNAME` is the same mistake in another form. |

`GetUserName()` and `GetUserSid()` were confirmed to exist on `ManagementGroup` (inherited from `EnterpriseManagementGroup`) in the SDK installed on the development machine. What `GetUserName()` returns when explicit credentials are supplied has not been observed; the acceptance example is what observes it.

## Clarifications

### Session 2026-11-17

- Q: Should the server also connect as its own Windows account when `SCOM_USERNAME` and `SCOM_PASSWORD` are both unset, or should both be required? → A: Keep Windows account mode (FR-015 unchanged; not exercised, so reported as unverified).
- Q: Which failure should the one failure-path test prove? → A: Wrong password against the live lab, run by hand after the happy path; the server must answer a second call. Replaces the stub-factory test.
- Q: How long is the working session that timeboxes this story? → A: Half a day (about four hours).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Test the SCOM connection from an MCP client (Priority: P1)

As a developer, I build the solution, register the exe in an MCP client, call one tool and learn whether the server holds a live connection to the configured SCOM management group.

**Why this priority**: it proves the host and the adapter layer (factory, wrapper, SDK loading) end to end before any real SCOM tool is built.

**Independent Test**: register the built exe in Claude Desktop with the management server and the two credential variables for a lab account, then call `scom_test_connection`.

**Acceptance Scenarios**:

1. **Happy path (the acceptance example, run by hand against the lab)**. **Given** the server runs under Windows account A, with `SCOM_USERNAME` and `SCOM_PASSWORD` set for a different lab account B and the management server set to the lab server, **When** `scom_test_connection` is called from Claude Desktop, **Then** it returns `isConnected: true`, the lab server name, the lab group's name, and `identity` equal to account B as SCOM reports it.
2. **Named failure path: wrong password (run by hand against the lab, straight after the happy path)**. **Given** the same lab server and account B with a wrong `SCOM_PASSWORD`, **When** `scom_test_connection` is called from Claude Desktop, **Then** it returns `{ "isConnected": false, "error": "<message>" }` carrying SCOM's reason, **and** a second call is answered by the same server process.

**Trap detection in the acceptance example**: account A differs from account B, so an implementation that reports the process account returns the wrong value. `SCOM_USERNAME` is written in a letter case that differs from the account's directory form. If the returned identity is character-for-character the variable's value, the proof cannot tell SCOM's answer from an echo, and the identity check is recorded as unverified.

### Edge Cases

These behaviours are required (see the requirement numbers) but neither test exercises them. The story's record reports each as unverified.

- SDK assemblies not found (FR-020).
- A failed connect followed by a later call (FR-017).
- Only one of `SCOM_USERNAME` and `SCOM_PASSWORD` set (FR-016).
- Neither variable set (FR-015).
- The connection drops after it was made (FR-021).
- The server starts on a machine with no SCOM SDK (FR-009).
- The management server is not set (FR-022).
- An unreachable management server, or an account with no SCOM rights (FR-019).

## Stop condition

The story stops when both tests have run and one verdict is recorded: `proved`, `disproved` or `blocked`. If something blocks the story (for example the MCP library does not load on `net48`, the SDK does not load, or the lab cannot be reached), the first blocking condition is recorded and work stops for a scope decision. The story does not expand to work around the block. The timebox is one working session of half a day (about four hours), with a checkpoint if the MCP library, the SDK or the lab blocks.

## Out of scope

- `studio_ping` and any tool other than `scom_test_connection`.
- Alerts (`AlertTools`, `IAlertOperations`) and every other operation area.
- Caching (`MemoryCache`, `InvalidateCaches`).
- Data warehouse.
- Delegated identity (C01) and credentials from the registry or any credential store.
- The interval health check and `Reconnect()`.
- More than one management group or more than one connection.
- Proving the server in VS Code or any client other than Claude Desktop.

## Requirements *(mandatory)*

### Functional Requirements

**Host**

- **FR-001**: The exe MUST target `net48`, x64. The SCOM SDK's WCF client cannot run on .NET 8+ (missing `EndpointIdentity.CreateSpnIdentity` and an `EndpointAddress` constructor), per cookdown's csproj.
- **FR-002**: The host MUST use `ModelContextProtocol` 2.x (netstandard2.0 target, implements the 2026-07-28 MCP revision) and `Microsoft.Extensions.Hosting` for `Host.CreateApplicationBuilder`.
- **FR-003**: Server and tools MUST be registered through .NET dependency injection: `AddMcpServer(...).WithStdioServerTransport().WithToolsFromAssembly()`.
- **FR-004**: `ServerInfo` MUST set name, title and version (from the assembly version).
- **FR-005**: Logging MUST be cleared and re-added as console logging with `LogToStandardErrorThreshold = Trace`. Stdout carries MCP traffic only.
- **FR-006**: The management server name MUST be settable without rebuilding, in any of three places: `appsettings.json` (`Scom:ManagementServer`), an environment variable prefixed `SCOM_` (`SCOM_Scom__ManagementServer`, matching cookdown's `AddEnvironmentVariables("SCOM_")`), or a launch argument to the exe (`--Scom:ManagementServer=<name>`). All three bind through the host's standard configuration; the launch arguments reach it by passing `args` to `Host.CreateApplicationBuilder`. The management server is the only setting in this story.
- **FR-007**: `tools/list` advertises a private 30-minute lifetime. Each distinct startup catalogue has a distinct MCP server name/version pair so a client can reuse the schemas across calls and rediscover them after a mode change. See [catalogue cache research](research.md#catalogue-cache-and-launch-modes).
- **FR-008**: The host MUST expose `scom_test_connection`. This story defines the connection diagnostic.

**SDK loading**

- **FR-009**: The host MUST install an SDK assembly resolver (`AppDomain.AssemblyResolve`) as the first line of `Main`, before any method that mentions a SCOM type is JIT-compiled. Cookdown's `ScomSdkResolver` is reused as is: `SCOM_SDK_PATH`, then the exe folder, then `Server\SDK Binaries` and `Console\SDK Binaries` under each System Center install, newest first. With no SDK on the machine the server MUST still start, and logs one warning.
- **FR-010**: SDK references (`Microsoft.EnterpriseManagement.Core`, `.OperationsManager`) MUST be `Private=false`. The binaries are not redistributable and MUST NOT reach the build output. The build reads `ScomSdkPath` and fails with a clear message if it is missing.

**Connection shell**

- **FR-011**: The adapter MUST define `IAuthorisedScomConnectionFactory.Create(options) : IAuthorisedScomConnection`.
- **FR-012**: `IAuthorisedScomConnection` MUST expose `UseManagementGroup<T>(Func<ManagementGroupConnection, T>) : T` and nothing that returns the SDK `ManagementGroup`.
- **FR-013**: `ManagementGroupConnection` MUST hold the SDK `ManagementGroup` privately and expose `IsConnected` (passing through `ManagementGroup.IsConnected`), `ManagementGroupName`, `ManagementServer` and the session identity.
- **FR-014**: The session identity MUST be read from the connected group (`ManagementGroup.GetUserName()`). It MUST NOT be taken from `SCOM_USERNAME` or from the process's Windows identity.
- **FR-015**: The initial credentials MUST come from two environment variables, not the registry: `SCOM_USERNAME` (`DOMAIN\user`) and `SCOM_PASSWORD`. They are read with `Environment.GetEnvironmentVariable` at connect time and are not bound into the options object. When both are set, the connection is opened as `new ManagementGroup(settings)` with `Domain` and `UserName` split from `SCOM_USERNAME` and `Password` as a read-only `SecureString` built from `SCOM_PASSWORD`. When neither is set, the settings carry the server name only and the process's Windows identity is used. The password MUST NOT be logged or returned.
- **FR-016**: When only one of the two variables is set, no connect is attempted and the tool returns `isConnected: false` naming the missing variable.
- **FR-017**: The factory and connection MUST be singletons. The connection is created lazily on first use, under a lock, reused by later calls and disposed with the host. A failed connect MUST NOT be cached; the next call tries again.
- **FR-018**: The Core project MUST target `netstandard2.0` only.
- **FR-019**: A tool type MUST expose `scom_test_connection(IAuthorisedScomConnection)` returning the success or failure shape in the acceptance scenarios. Failures MUST be caught and returned, never thrown to the client.
- **FR-020**: When the SDK assemblies are not found, the tool returns `isConnected: false` with the resolver's "not found" message listing the folders searched (cookdown `NotFoundMessage`).
- **FR-021**: After a connection drops, the next call attempts recovery as described in [story 028](../../docs/028-connection-recovery.md).
- **FR-022**: The management server is required and has no default. When it is not set, the server still starts, no connect is attempted, and the tool returns `isConnected: false` naming the missing setting. The server MUST NOT try `localhost` or any other host in its place.

### Key Entities

| Class | Layer | Role in this spec | Cookdown equivalent |
|---|---|---|---|
| `Program` | MCP host | Installs resolver, builds host, registers server, tools, factory | `Program` |
| `ConnectionTools` | MCP host | `scom_test_connection` | none |
| `ScomSdkResolver` | MCP host | Loads SDK from the machine at run time | `ScomSdkResolver` (copy) |
| `ScomConnectionOptions` | Core | `ManagementServer` (required, no default); credentials are not held here | `ScomOptions` (trimmed) |
| `IAuthorisedScomConnectionFactory` | Adapter | Creates the connection from options | none |
| `IAuthorisedScomConnection` | Adapter | Runs a callback against the wrapper | `IScomConnection` (narrowed) |
| `ManagementGroupConnection` | Adapter | Wraps SDK group; exposes `IsConnected`, names and session identity | `ScomConnection` (minus health check) |
| `ManagementGroup` | SCOM SDK | Constructor connects; `IsConnected`, `Name`, `GetUserName()` | same |

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: The built exe loads in Claude Desktop and lists `scom_test_connection`.
- **SC-002**: Against the lab management group, one call returns `isConnected: true` with the group's name and the identity SCOM reports, and that identity is the configured lab account, not the process account.
- **SC-003**: With a wrong password, the same call returns `isConnected: false` with a reason, and the server answers the next call.
- **SC-004**: The story closes with one verdict and one documentation page that records the verdict, the effective identity, the sanitised result and every case left unverified.

## Documentation

One page, written in the same change: [proof.md](proof.md), plus the terse overview [docs/001-scom-connection-test.md](../../docs/001-scom-connection-test.md) once the verdict is in (constitution 1.1.0). The proof covers prerequisites (.NET Framework 4.8, x64), build, registering in Claude Desktop, where logs go, the three ways to set the management server (FR-006), `SCOM_SDK_PATH` and the folders searched, `SCOM_USERNAME` and `SCOM_PASSWORD` (set in the client's MCP config `env` block), what happens when they are unset, what `scom_test_connection` returns, and the proof record.

## Assumptions

- The lab management group, a lab account with SCOM rights and a second Windows account to run the server under are available for the acceptance example.
- Connecting as the process's Windows identity when neither credential variable is set counts as a configured identity (the absence of the variables is the configuration), not a fallback.
- The failure-path test makes two failed logons for the lab account, because a failed connect is retried on each call (FR-017). The lab's account lockout threshold allows this.
- Both tests are run by hand against the lab. This story leaves no automated test.

## Decisions

- 2026-11-17: Core targets `netstandard2.0` only.
- 2026-11-17: Simple login reads initial credentials from `SCOM_USERNAME` and `SCOM_PASSWORD` instead of the registry. Delegated identity stays with C01.
- 2026-11-17 (clarification): The draft's two stories become one story whose outcome is the connection proof. The host is built as the means to it. `studio_ping` is dropped because nothing in the story uses it. Tests are the lab happy path and the failure path.
- 2026-11-17 (clarification): The likely trap is that the reported identity is not the one SCOM saw.
- 2026-11-17: The management server can be set in `appsettings.json`, by environment variable or by launch argument, because no development machine has SCOM on `localhost`. Further configurability waits for a later story.
- 2026-11-17: The management server is required, with no `localhost` default. A missing setting is reported by the tool, not papered over.
