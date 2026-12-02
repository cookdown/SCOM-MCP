---

description: "Task list for the SCOM connection proof on the Cookdown SCOM MCP base"
---

# Tasks: SCOM connection proof on the Cookdown SCOM MCP base

**Input**: Design documents from `specs/001-mcp-studio-base/`

**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md), [contracts/scom_test_connection.md](contracts/scom_test_connection.md), [quickstart.md](quickstart.md)

**Tests**: Exactly two, both run by hand against the lab (constitution Principle VI, spec acceptance scenarios 1 and 2). No test project.

**Build machine note**: This repo will be built on a machine that has no access to the cookdown reference source (`cookdown-scom-mcp`). Every snippet the tasks need from it is copied into [Appendix: cookdown reference snippets](#appendix-cookdown-reference-snippets) at the end of this file. Tasks say which snippet to use and what to change. Do not look for the cookdown repo.

**Organization**: One user story (US1). Setup and foundational phases exist only to hold the project skeleton and the two files every other file depends on.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies on incomplete tasks)
- **[Story]**: Which user story this task belongs to (US1 only)

## Names used throughout

| Item | Value |
|---|---|
| Solution | `Cookdown.Scom.Mcp.slnx` (repo root) |
| Core project | `src/Cookdown.Scom.Mcp.Core/Cookdown.Scom.Mcp.Core.csproj`, namespace `Cookdown.Scom.Mcp.Core`, `netstandard2.0` |
| Adapter project | `src/Cookdown.Scom.Mcp.Adapter/Cookdown.Scom.Mcp.Adapter.csproj`, namespace `Cookdown.Scom.Mcp.Adapter`, `net48` |
| Host project | `src/Cookdown.Scom.Mcp.Host/Cookdown.Scom.Mcp.Host.csproj`, namespace `Cookdown.Scom.Mcp.Host`, `net48` x64, `AssemblyName` `cookdown-scom-mcp` |
| Built exe | `src/Cookdown.Scom.Mcp.Host/bin/Release/net48/cookdown-scom-mcp.exe` |
| Config section | `Scom`, key `ManagementServer` |
| Credential variables | `SCOM_USERNAME` (`DOMAIN\user`), `SCOM_PASSWORD` |
| Build-time SDK variable | `SCOM_SDK_PATH` |

---

## Phase 1: Setup (project skeleton)

**Purpose**: Solution, build properties and the three project files, so that `dotnet build` at the repo root resolves.

- [X] T001 [P] Create `.gitignore` at the repo root with: `bin/`, `obj/`, `*.user`, `.vs/`, `.idea/`, `.vscode/`, `TestResults/`, `appsettings.json` (a local one may hold a lab server name; research R5), and `*.dll` with the comment `# Never commit Microsoft's SCOM SDK assemblies`. Base it on [snippet G](#g-gitignore).
- [X] T002 [P] Create `Directory.Build.props` at the repo root. One `PropertyGroup` with `LangVersion` `latest`, `Nullable` `enable`, `ImplicitUsings` `disable`, `TreatWarningsAsErrors` `true`. A second `PropertyGroup` that sets `ScomSdkPath` from `$(SCOM_SDK_PATH)` only when `ScomSdkPath` is empty, so `-p:ScomSdkPath=...` still wins. Copy only the first `ScomSdkPath` line of [snippet A](#a-directorybuildprops); do **not** copy the four `Exists(...)` fallback lines (research R3: the build machine has `SCOM_SDK_PATH` set, and the build must not search). Do not copy the `Product`, `Company`, `RepositoryUrl` or documentation-file properties.
- [X] T003 [P] Create `src/Cookdown.Scom.Mcp.Core/Cookdown.Scom.Mcp.Core.csproj`: SDK-style, `<TargetFramework>netstandard2.0</TargetFramework>` (single target, FR-018), `RootNamespace` `Cookdown.Scom.Mcp.Core`. No package references and no SCOM SDK reference.
- [X] T004 [P] Create `src/Cookdown.Scom.Mcp.Adapter/Cookdown.Scom.Mcp.Adapter.csproj`: `TargetFramework` `net48`, `PlatformTarget` `x64`, `RootNamespace` `Cookdown.Scom.Mcp.Adapter`. `PackageReference` `Microsoft.NETFramework.ReferenceAssemblies` `1.0.3` with `PrivateAssets="all"`. `ProjectReference` to the Core project. The two SDK `Reference` items (`Microsoft.EnterpriseManagement.Core`, `Microsoft.EnterpriseManagement.OperationsManager`) with `HintPath` `$(ScomSdkPath)\<name>.dll` and `<Private>false</Private>`, plus the `ValidateScomSdkPath` target, both from [snippet B](#b-cookdown-host-csproj). Reword the first `Error` text to: `SCOM_SDK_PATH is not set. Set it (or pass -p:ScomSdkPath=...) to a folder containing Microsoft.EnterpriseManagement.Core.dll.` Keep the second `Error` as is. Keep the comment explaining why `Private=false` is load-bearing. This is the only project that references the SDK (FR-010, research R8).
- [X] T005 [P] Create `src/Cookdown.Scom.Mcp.Host/Cookdown.Scom.Mcp.Host.csproj`: `OutputType` `Exe`, `TargetFramework` `net48` (keep cookdown's comment on why, FR-001), `PlatformTarget` `x64`, `RootNamespace` `Cookdown.Scom.Mcp.Host`, `AssemblyName` `cookdown-scom-mcp`, `Version` `0.1.0`. Package references exactly as [snippet B](#b-cookdown-host-csproj): `Microsoft.NETFramework.ReferenceAssemblies` 1.0.3 (`PrivateAssets="all"`), `ModelContextProtocol` 2.2.0, `Microsoft.Extensions.Hosting` 10.0.10. `ProjectReference` to Core and to Adapter. **No** SDK `Reference` items and no `System.Data` reference. Add this target (research R8):
  ```xml
  <!-- Safety invariant: Microsoft's SCOM SDK binaries are not redistributable. Private=false in the
       Adapter keeps them out; this catches a later project-reference change that would ship them. -->
  <Target Name="AssertNoScomSdkInOutput" AfterTargets="Build">
    <ItemGroup>
      <_ScomSdkInOutput Include="$(OutDir)Microsoft.EnterpriseManagement*.dll" />
    </ItemGroup>
    <Error Condition="'@(_ScomSdkInOutput)' != ''"
           Text="SCOM SDK assemblies reached the build output and must not ship: @(_ScomSdkInOutput)" />
  </Target>
  ```
- [X] T006 Create `Cookdown.Scom.Mcp.slnx` at the repo root listing the three projects (depends on T003–T005):
  ```xml
  <Solution>
    <Folder Name="/src/">
      <Project Path="src/Cookdown.Scom.Mcp.Core/Cookdown.Scom.Mcp.Core.csproj" />
      <Project Path="src/Cookdown.Scom.Mcp.Adapter/Cookdown.Scom.Mcp.Adapter.csproj" />
      <Project Path="src/Cookdown.Scom.Mcp.Host/Cookdown.Scom.Mcp.Host.csproj" />
    </Folder>
  </Solution>
  ```
  `.slnx` needs .NET SDK 9.0.200 or later. If the build machine's SDK is older, create `Cookdown.Scom.Mcp.sln` with `dotnet new sln -n Cookdown.Scom.Mcp` and `dotnet sln add` instead, and keep only one solution file in the root.

---

## Phase 2: Foundational (blocking prerequisites)

**Purpose**: The options class the Adapter and host both bind to, and the SDK resolver that must exist before `Program` can be written.

- [X] T007 [P] Create `src/Cookdown.Scom.Mcp.Core/ScomConnectionOptions.cs`: `public sealed class ScomConnectionOptions` in namespace `Cookdown.Scom.Mcp.Core`, with `public const string SectionName = "Scom";` and `public string? ManagementServer { get; set; }`. **No default value** (FR-022: never `"localhost"`). No credential properties (FR-015: credentials are not bound into options). Doc comment: bound from section `Scom` via `appsettings.json` beside the exe, `SCOM_Scom__ManagementServer`, or `--Scom:ManagementServer=<name>`. This is cookdown's `ScomOptions` ([snippet H](#h-scomoptionscs)) with every other property removed.
- [X] T008 [P] Create `src/Cookdown.Scom.Mcp.Host/ScomSdkResolver.cs` by copying [snippet D](#d-scomsdkresolvercs) **verbatim** (FR-009 says reuse as is), with only these changes: namespace `Cookdown.Scom.Mcp.Host`. Keep cookdown's `cookdown-scom-mcp` strings in `NotFoundMessage` and `ReportOnce` unchanged: the product name matches cookdown's (owner decision, 2026-11-18). Keep it `internal static`. It must not mention any SDK type (it loads assemblies by name only).

**Checkpoint**: Core and Adapter build with `SCOM_SDK_PATH` set (`dotnet build src/Cookdown.Scom.Mcp.Adapter -c Release`). The host will not build until T015 adds `Main`; that error is expected until then.

---

## Phase 3: User Story 1 - Test the SCOM connection from an MCP client (Priority: P1) 🎯 MVP

**Goal**: From Claude Desktop, `scom_test_connection` reports whether the server holds a live connection to the configured management group, and as which identity SCOM sees.

**Independent Test**: Register the built exe in Claude Desktop with the management server and the two credential variables for lab account B, run Claude Desktop as account A, and call `scom_test_connection` ([quickstart.md](quickstart.md)).

### Implementation for User Story 1

- [X] T009 [P] [US1] Create `src/Cookdown.Scom.Mcp.Adapter/ManagementGroupConnection.cs` (FR-013, FR-014, research R4). `public sealed class ManagementGroupConnection`:
  - `private readonly ManagementGroup _managementGroup;` (SDK type `Microsoft.EnterpriseManagement.ManagementGroup`). Never exposed: no property, method or cast returns it (FR-012).
  - `internal ManagementGroupConnection(ManagementGroup managementGroup, string managementServer)`. In the constructor set `ManagementServer = managementServer`, `ManagementGroupName = managementGroup.Name`, and `Identity = managementGroup.GetUserName()`. The identity is read **once, here, straight after connect** (R4) and **never** from `SCOM_USERNAME` or `WindowsIdentity.GetCurrent()` (FR-014; this is the story's trap).
  - Public read-only: `bool IsConnected => _managementGroup.IsConnected;` (live pass-through, FR-021: no reconnect), `string ManagementServer`, `string ManagementGroupName`, `string Identity`.
  - `internal void Dispose()` that disposes `_managementGroup` inside `try { } catch (Exception) { }` (disposing a broken connection commonly throws; see the `Dispose` in [snippet E](#e-scomconnectioncs)). Do not make the class `IDisposable` publicly; only the Adapter disposes it.
  - No logging in the Adapter (plan, Principle V).
- [X] T010 [P] [US1] Create `src/Cookdown.Scom.Mcp.Adapter/IAuthorisedScomConnection.cs` (FR-012): `public interface IAuthorisedScomConnection : IDisposable` with one member, `T UseManagementGroup<T>(Func<ManagementGroupConnection, T> callback);`. Doc comment: the callback must materialise its result inside the call and must not keep the `ManagementGroupConnection` (constitution, scoped access). Nothing on this interface returns an SDK type.
- [X] T011 [P] [US1] Create `src/Cookdown.Scom.Mcp.Adapter/IAuthorisedScomConnectionFactory.cs` (FR-011): `public interface IAuthorisedScomConnectionFactory { IAuthorisedScomConnection Create(ScomConnectionOptions options); }`.
- [X] T012 [US1] Create `src/Cookdown.Scom.Mcp.Adapter/AuthorisedScomConnection.cs` (FR-015, FR-016, FR-017, FR-022, research R6). `internal sealed class AuthorisedScomConnection : IAuthorisedScomConnection`. Adapt the `GetOrConnect` / `Connect` / `Dispose` structure from [snippet E](#e-scomconnectioncs), dropping the timer, health check, `Reconnect()`, logger and `WindowsIdentity`. Depends on T009–T011.
  - Constructor `AuthorisedScomConnection(ScomConnectionOptions options)` stores options only. **Nothing throws in the constructor** (R6: DI resolves this before the tool's `try`).
  - Fields: `readonly object _connectLock`, `volatile ManagementGroupConnection? _connection`, `bool _disposed`.
  - `UseManagementGroup<T>(callback)`: throw `ObjectDisposedException` if disposed; `var connection = GetOrConnect(); return callback(connection);`.
  - `GetOrConnect()`: return `_connection` if not null. Otherwise `lock (_connectLock)`: re-check disposed; if `_connection` is still null, run `Validate(...)` then `_connection = Connect(...)`; return it. Only a **successful** connect is published; an exception leaves `_connection` null so the next call tries again (FR-017; this is why it is not `Lazy<T>`).
  - `Validate` runs before any connect, in this order, each throwing `InvalidOperationException` with the message shown (contract "Configuration messages"):
    1. `options.ManagementServer` null or whitespace → `"The SCOM management server is not set. Set Scom:ManagementServer in appsettings.json beside the exe, the SCOM_Scom__ManagementServer environment variable, or the --Scom:ManagementServer=<name> launch argument."` No default, no `localhost` (FR-022).
    2. Read `Environment.GetEnvironmentVariable("SCOM_USERNAME")` and `("SCOM_PASSWORD")` here, at connect time (FR-015). Exactly one set (non-empty) → `"SCOM_USERNAME is set but SCOM_PASSWORD is not. Set both, or neither to connect as the server's Windows account."` or the mirror message naming `SCOM_USERNAME` as missing (FR-016).
    3. Username set but contains no `\` → `"SCOM_USERNAME must be in DOMAIN\\user form."` Do **not** echo the value.
  - `Connect(string server, string? userName, string? password)` marked `[MethodImpl(MethodImplOptions.NoInlining)]` (R6: the SDK assembly loads when this method is JIT-compiled, and that failure must surface inside the tool's `try`). Body: `var settings = new ManagementGroupConnectionSettings(server);` If both credentials set: split `userName` at the **first** `\` into `settings.Domain` and `settings.UserName`; build a `SecureString` by `AppendChar` over `password`, call `MakeReadOnly()`, assign `settings.Password`. If neither is set, leave the settings with the server only (process's Windows identity). Then `var group = new ManagementGroup(settings);` (constructor connects), and `return new ManagementGroupConnection(group, server);`. If constructing `ManagementGroupConnection` throws, dispose `group` before rethrowing.
  - The password is never logged, never put in an exception message, never returned (FR-015).
  - `Dispose()`: as in snippet E, set `_disposed`, take `_connection` under `_connectLock`, null it, then call its `Dispose()` outside the lock.
- [X] T013 [US1] Create `src/Cookdown.Scom.Mcp.Adapter/AuthorisedScomConnectionFactory.cs` (FR-011): `public sealed class AuthorisedScomConnectionFactory : IAuthorisedScomConnectionFactory` whose `Create(options)` returns `new AuthorisedScomConnection(options)`. It must not connect or validate (R6). Depends on T012.
- [X] T014 [P] [US1] Create `src/Cookdown.Scom.Mcp.Host/ConnectionTools.cs` (FR-008, FR-019, FR-020, contract, research R7). Follow the tool-type pattern in [snippet F](#f-alerttools-tool-type-pattern).
  - Result class in the same file: `public sealed class ConnectionTestResult` with `[JsonPropertyName("isConnected")] public bool IsConnected { get; set; }` and four `string?` properties `ManagementServer` (`"managementServer"`), `ManagementGroup` (`"managementGroup"`), `Identity` (`"identity"`), `Error` (`"error"`), each also carrying `[JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]`. Plain `get; set;`: no records, no `init` (no `IsExternalInit` shim needed on net48). `System.Text.Json` arrives through `ModelContextProtocol`.
  - `[McpServerToolType] public sealed class ConnectionTools` with constructor `ConnectionTools(IAuthorisedScomConnection connection)`.
  - Method `public ConnectionTestResult TestConnection()` with `[McpServerTool(Name = "scom_test_connection", Title = "Test the SCOM connection", ReadOnly = true, Idempotent = true, OpenWorld = false, UseStructuredContent = true)]` and a `[Description]` such as: "Reports whether this server holds a live connection to the configured SCOM management group, the group's name, and the identity SCOM reports for the session. Connects on first use."
  - Body: in a `try`, `return _connection.UseManagementGroup(c => new ConnectionTestResult { IsConnected = c.IsConnected, ManagementServer = c.ManagementServer, ManagementGroup = c.ManagementGroupName, Identity = c.Identity });`. The adapter is called **only inside** the `try`.
  - `catch (Exception ex) when (IsMissingScomSdk(ex))` → `new ConnectionTestResult { IsConnected = false, Error = ScomSdkResolver.NotFoundMessage }` (FR-020).
  - `catch (Exception ex)` → `new ConnectionTestResult { IsConnected = false, Error = ex.Message }`. Never rethrow, never `isError` (FR-019).
  - `private static bool IsMissingScomSdk(Exception ex)`: walk `ex` and its `InnerException` chain; true if any is a `FileNotFoundException` or `FileLoadException` whose `FileName` starts with `Microsoft.EnterpriseManagement` (ordinal, ignore case).
  - Must not reference any SDK type (constitution: SDK stays in the Adapter).
- [X] T015 [US1] Create `src/Cookdown.Scom.Mcp.Host/Program.cs` adapted from [snippet C](#c-programcs) (FR-002–FR-007, FR-009, FR-017, research R5). Depends on T008, T013, T014. Changes from the snippet:
  - Namespace `Cookdown.Scom.Mcp.Host`. Remove the `DataWarehouse` and `Options` usings; add `using Cookdown.Scom.Mcp.Adapter;`, `using Cookdown.Scom.Mcp.Core;` and `using Microsoft.Extensions.Options;`.
  - Keep `ScomSdkResolver.Install();` as the **first line** of `Main`, and keep `Run` marked `NoInlining` (FR-009). Startup failure text: `"cookdown-scom-mcp failed to start: "`.
  - Replace `Host.CreateApplicationBuilder(args)` with `Host.CreateApplicationBuilder(new HostApplicationBuilderSettings { Args = args, ContentRootPath = AppContext.BaseDirectory })` (R5: an MCP client launches the exe from its own folder, so the default content root would miss `appsettings.json` beside the exe). Keep `builder.Configuration.AddEnvironmentVariables("SCOM_");` after it.
  - Keep the logging lines exactly (FR-005).
  - `builder.Services.Configure<ScomConnectionOptions>(builder.Configuration.GetSection(ScomConnectionOptions.SectionName));`
  - Replace cookdown's service registrations with:
    ```csharp
    builder.Services.AddSingleton<IAuthorisedScomConnectionFactory, AuthorisedScomConnectionFactory>();
    builder.Services.AddSingleton<IAuthorisedScomConnection>(sp =>
        sp.GetRequiredService<IAuthorisedScomConnectionFactory>()
          .Create(sp.GetRequiredService<IOptions<ScomConnectionOptions>>().Value));
    ```
    The container disposes the connection when the host stops (FR-017).
  - `ServerInfo`: `Name = "cookdown-scom-mcp"`, `Title = "Cookdown SCOM"`, `Version = ThisAssembly.Version` (FR-004). Drop `ServerInstructions` (not used by this story).
  - Keep `.WithStdioServerTransport().WithToolsFromAssembly().WithRequestFilters(filters => filters.AddListToolsFilter(AddToolListCacheHints))`, `AddToolListCacheHints`, `ToolListTimeToLive`, `WarnIfScomSdkMissing` and the `ThisAssembly` class unchanged (FR-003, FR-007, FR-009).
  - Nothing writes to stdout (stdout is MCP traffic only).
- [X] T016 [US1] On the build machine, with `SCOM_SDK_PATH` set, run `dotnet build -c Release` at the repo root. It must finish with 0 warnings and 0 errors, and `src/Cookdown.Scom.Mcp.Host/bin/Release/net48/` must contain `cookdown-scom-mcp.exe` and no `Microsoft.EnterpriseManagement*.dll` (the T005 target enforces this). If the host fails with `CS0012` asking for an SDK assembly, an SDK type has leaked into the Adapter's public surface: fix the leak in the Adapter rather than adding SDK references to the host.

### Tests for User Story 1 (manual, against the lab)

Run on a machine where a newly built exe is allowed to run (research R2). If none is available, skip T017–T018, record the verdict `blocked` with that reason in T020, and stop. Note the start time before T017.

- [X] T017 [US1] Test 1, happy path and identity trap: follow [quickstart.md "Test 1"](quickstart.md#test-1-happy-path-identity-trap) with the exe path `<repo>\src\Cookdown.Scom.Mcp.Host\bin\Release\net48\cookdown-scom-mcp.exe`, Claude Desktop running as account A, and `SCOM_USERNAME` for account B typed in a letter case that differs from its directory form. Pass: `isConnected: true`, the lab group name, `identity` is B (not A), and `identity` differs in case from what was typed (otherwise record the identity check as unverified). Save the sanitised result for T019.
- [X] T018 [US1] Test 2, wrong password: follow [quickstart.md "Test 2"](quickstart.md#test-2-failure-path-wrong-password). Set a wrong `SCOM_PASSWORD`, restart Claude Desktop, call `scom_test_connection` twice. Pass: both calls return `{ "isConnected": false, "error": "<SCOM's reason>" }` and the second call is answered by the same server process. Save the sanitised results for T019.

**Checkpoint**: both tests have run (or the story is blocked). Record the verdict next.

---

## Phase 4: Polish & Cross-Cutting Concerns

- [X] T019 [P] Write `specs/001-mcp-studio-base/proof.md`, the story's single canonical record (Principle VII, spec "Documentation", SC-004), titled "Running the server and testing the SCOM connection". Cover: prerequisites (.NET Framework 4.8, x64, SCOM SDK on the machine); building (`SCOM_SDK_PATH`, `dotnet build -c Release`, the two build failures); registering in Claude Desktop (the `claude_desktop_config.json` block from quickstart with the real exe path); where logs go (stderr, which Claude Desktop writes to its MCP log); the three ways to set the management server and their precedence (`SCOM_Scom__ManagementServer` beats `--Scom:ManagementServer=`, which beats `appsettings.json` beside the exe; research R5), with an example `appsettings.json` to create (`{ "Scom": { "ManagementServer": "<server>" } }`); the run-time SDK search order from `ScomSdkResolver` (`SCOM_SDK_PATH`, exe folder, `Server\SDK Binaries` then `Console\SDK Binaries` under each System Center install, newest first); `SCOM_USERNAME` and `SCOM_PASSWORD` set in the client's `env` block, and what happens when both, one, or neither is set; what `scom_test_connection` returns (link to the contract, do not repeat it); the domain handoff (link to the spec). Leave a "Proof record" section for T020.
- [X] T020 Keep the run verdict, effective identity, sanitised results, assertion lines and timings under ignored `tests/.out/`. Document the rerun procedure and unverified coverage in the [verification guide](proof.md). Depends on T017, T018, T019.

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: none. T006 depends on T003–T005.
- **Foundational (Phase 2)**: T007 needs T003; T008 needs T005.
- **User Story 1 (Phase 3)**: needs Phase 2. Within it: T009, T010, T011 in parallel (T010 and T011 need T009's type name only, so they can be written together); T012 after T009–T011; T013 after T012; T014 in parallel with T012–T013 (it only needs T010's interface and T008); T015 after T013 and T014; T016 after T015; T017 after T016; T018 after T017.
- **Polish (Phase 4)**: T019 can be written any time after T015 (it documents behaviour, not results). T020 after T017, T018 and T019.

### Parallel Opportunities

- T001–T005 (five separate files).
- T007 with T008.
- T009, T010, T011, then T014 alongside T012/T013.
- T019 alongside T016–T018.

---

## Parallel Example: User Story 1

```text
Task: "Create ManagementGroupConnection in src/Cookdown.Scom.Mcp.Adapter/ManagementGroupConnection.cs"
Task: "Create IAuthorisedScomConnection in src/Cookdown.Scom.Mcp.Adapter/IAuthorisedScomConnection.cs"
Task: "Create IAuthorisedScomConnectionFactory in src/Cookdown.Scom.Mcp.Adapter/IAuthorisedScomConnectionFactory.cs"

# then, while T012/T013 are in progress:
Task: "Create ConnectionTools in src/Cookdown.Scom.Mcp.Host/ConnectionTools.cs"
```

---

## Implementation Strategy

The story is the MVP; there is nothing after it (Principle IV).

1. Phase 1 and 2: skeleton, options, resolver.
2. Phase 3 T009–T016: adapter, tool, host, clean build.
3. **Stop if blocked**: if the MCP library, the SDK or the lab blocks (or no machine may run the exe, R2), record `blocked` with the first blocking condition and stop for a scope decision. Do not work around it.
4. T017–T018: the two lab tests.
5. T019–T020: the proof record and the verdict, then the `docs/001-scom-connection-test.md` overview.

Timebox: half a day (about four hours), with a checkpoint at any block.

---

## Notes

- Out of scope, do not add: `studio_ping` or any other tool, alerts, `IOperations`, caching, data warehouse, a health-check timer, `Reconnect()`, registry or credential-store credentials, a shipped `appsettings.json`, build-time SDK folder search, a test project, logging in the Adapter.
- The password must never appear in a log line, exception message or tool result.
- Text from SCOM (`managementGroup`, `error`) is returned as data fields only.

---

## Appendix: cookdown reference snippets

Copied on 2026-11-18 from `cookdown-scom-mcp` (Squared Up's own reference implementation) so the build machine does not need it. These are the **originals**; each task says what to change. Do not copy parts the tasks exclude.

### A. Directory.Build.props

Source: `Directory.Build.props`. T002 uses the first `ScomSdkPath` line only.

```xml
<Project>

  <PropertyGroup>
    <LangVersion>latest</LangVersion>
    <Nullable>enable</Nullable>
    <ImplicitUsings>disable</ImplicitUsings>
    <TreatWarningsAsErrors>true</TreatWarningsAsErrors>
    <GenerateDocumentationFile>true</GenerateDocumentationFile>
    <PublishDocumentationFiles>false</PublishDocumentationFiles>
    <NoWarn>$(NoWarn);CS1591</NoWarn>
    <Product>Cookdown SCOM MCP</Product>
    <Company>Squared Up Ltd</Company>
    <Authors>Squared Up Ltd</Authors>
    <Copyright>Copyright (c) Squared Up Ltd</Copyright>
  </PropertyGroup>

  <PropertyGroup>
    <ScomSdkPath Condition="'$(ScomSdkPath)' == '' and '$(SCOM_SDK_PATH)' != ''">$(SCOM_SDK_PATH)</ScomSdkPath>
    <ScomSdkPath Condition="'$(ScomSdkPath)' == '' and Exists('$(ProgramFiles)\Microsoft System Center\Operations Manager\Server\SDK Binaries')">$(ProgramFiles)\Microsoft System Center\Operations Manager\Server\SDK Binaries</ScomSdkPath>
    <ScomSdkPath Condition="'$(ScomSdkPath)' == '' and Exists('$(ProgramFiles)\Microsoft System Center\Operations Manager\Console\SDK Binaries')">$(ProgramFiles)\Microsoft System Center\Operations Manager\Console\SDK Binaries</ScomSdkPath>
    <ScomSdkPath Condition="'$(ScomSdkPath)' == '' and Exists('$(ProgramFiles)\Microsoft System Center 2016\Operations Manager\Server\SDK Binaries')">$(ProgramFiles)\Microsoft System Center 2016\Operations Manager\Server\SDK Binaries</ScomSdkPath>
    <ScomSdkPath Condition="'$(ScomSdkPath)' == '' and Exists('$(ProgramFiles)\Microsoft System Center 2016\Operations Manager\Console\SDK Binaries')">$(ProgramFiles)\Microsoft System Center 2016\Operations Manager\Console\SDK Binaries</ScomSdkPath>
  </PropertyGroup>

</Project>
```

### B. cookdown host csproj

Source: `src/Cookdown.Scom.Mcp/Cookdown.Scom.Mcp.csproj`. In this repo the package references go to the Host (T005) and the SDK references plus `ValidateScomSdkPath` go to the Adapter (T004).

```xml
<Project Sdk="Microsoft.NET.Sdk">

  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <!--
      Not a preference: the SDK's WCF client cannot run on .NET 8+ (missing
      EndpointIdentity.CreateSpnIdentity and an EndpointAddress constructor). See the README.
    -->
    <TargetFramework>net48</TargetFramework>
    <RootNamespace>Cookdown.Scom.Mcp</RootNamespace>
    <AssemblyName>cookdown-scom-mcp</AssemblyName>
    <PlatformTarget>x64</PlatformTarget>
  </PropertyGroup>

  <ItemGroup>
    <PackageReference Include="Microsoft.NETFramework.ReferenceAssemblies" Version="1.0.3" PrivateAssets="all" />
    <!-- v2.x implements the 2026-07-28 MCP revision and ships a netstandard2.0 target. -->
    <PackageReference Include="ModelContextProtocol" Version="2.2.0" />
    <!-- ModelContextProtocol only brings Hosting.Abstractions; the Host builder lives here. -->
    <PackageReference Include="Microsoft.Extensions.Hosting" Version="10.0.10" />
  </ItemGroup>

  <ItemGroup>
    <ProjectReference Include="..\Cookdown.Scom.Mcp.Core\Cookdown.Scom.Mcp.Core.csproj" />
  </ItemGroup>

  <!--
    Private=false is load-bearing: these assemblies are not redistributable, so they must not
    reach the build output. Dropping it would silently ship Microsoft binaries under an MIT
    licence that cannot cover them; packaging/build-bundle.ps1 fails the build if it happens.
    Compiling against them is not shipping them. ScomSdkResolver loads the machine's own copy
    at runtime.
  -->
  <ItemGroup>
    <Reference Include="Microsoft.EnterpriseManagement.Core">
      <HintPath>$(ScomSdkPath)\Microsoft.EnterpriseManagement.Core.dll</HintPath>
      <Private>false</Private>
    </Reference>
    <Reference Include="Microsoft.EnterpriseManagement.OperationsManager">
      <HintPath>$(ScomSdkPath)\Microsoft.EnterpriseManagement.OperationsManager.dll</HintPath>
      <Private>false</Private>
    </Reference>
  </ItemGroup>

  <ItemGroup>
    <Reference Include="System.Data" />
  </ItemGroup>

  <Target Name="ValidateScomSdkPath" BeforeTargets="ResolveAssemblyReferences">
    <Error Condition="'$(ScomSdkPath)' == ''"
           Text="The SCOM SDK assemblies could not be located. Install the SCOM operations console, or set SCOM_SDK_PATH to a folder containing Microsoft.EnterpriseManagement.Core.dll. See README 'SCOM SDK assemblies'." />
    <Error Condition="!Exists('$(ScomSdkPath)\Microsoft.EnterpriseManagement.Core.dll')"
           Text="ScomSdkPath '$(ScomSdkPath)' does not contain Microsoft.EnterpriseManagement.Core.dll." />
  </Target>

</Project>
```

### C. Program.cs

Source: `src/Cookdown.Scom.Mcp/Program.cs`. T015 lists the changes.

```csharp
using System;
using System.Runtime.CompilerServices;
using System.Threading.Tasks;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using ModelContextProtocol.Protocol;
using ModelContextProtocol.Server;
using Cookdown.Scom.Mcp.DataWarehouse;
using Cookdown.Scom.Mcp.Options;
using Cookdown.Scom.Mcp.Scom;

namespace Cookdown.Scom.Mcp;

/// <summary>Entry point for the Cookdown SCOM MCP server.</summary>
internal static class Program
{
    /// <summary>Generous: the tool set is fixed at build time.</summary>
    private static readonly TimeSpan ToolListTimeToLive = TimeSpan.FromMinutes(30);

    private static async Task<int> Main(string[] args)
    {
        // Must precede Run, which mentions ScomConnection: the CLR resolves an assembly
        // while JIT-ing the method that mentions it. See ScomSdkResolver.
        ScomSdkResolver.Install();

        try
        {
            await Run(args).ConfigureAwait(false);
            return 0;
        }
        catch (Exception ex)
        {
            await Console.Error.WriteLineAsync("cookdown-scom-mcp failed to start: " + ex).ConfigureAwait(false);
            return 1;
        }
    }

    [MethodImpl(MethodImplOptions.NoInlining)]
    private static async Task Run(string[] args)
    {
        var builder = Host.CreateApplicationBuilder(args);

        builder.Configuration.AddEnvironmentVariables("SCOM_");

        // stdout is the protocol channel: a stray Console.WriteLine corrupts the session.
        builder.Logging.ClearProviders();
        builder.Logging.AddConsole(options => options.LogToStandardErrorThreshold = LogLevel.Trace);

        builder.Services.Configure<ScomOptions>(builder.Configuration.GetSection(ScomOptions.SectionName));

        // Singletons: connecting is expensive and the warehouse never moves. Nothing here is
        // per-request — the protocol is stateless and session state would be a bug.
        builder.Services.AddSingleton<ScomConnection>();
        builder.Services.AddSingleton<IScomConnection>(sp => sp.GetRequiredService<ScomConnection>());
        builder.Services.AddSingleton<IDataWarehouseLocator, DataWarehouseLocator>();
        builder.Services.AddSingleton<IPerformanceRepository, PerformanceRepository>();

        builder.Services
            .AddMcpServer(options =>
            {
                options.ServerInfo = new Implementation
                {
                    Name = "cookdown-scom-mcp",
                    Title = "Cookdown SCOM",
                    Version = ThisAssembly.Version,
                };

                options.ServerInstructions = "...";   // cookdown's instructions text; dropped in this story
            })
            .WithStdioServerTransport()
            .WithToolsFromAssembly()
            .WithRequestFilters(filters => filters.AddListToolsFilter(AddToolListCacheHints));

        var host = builder.Build();

        WarnIfScomSdkMissing(host.Services.GetRequiredService<ILoggerFactory>());

        await host.RunAsync().ConfigureAwait(false);
    }

    /// <summary>
    /// A warning, not a refusal to start: the GAC cannot be probed, so absence from every
    /// candidate folder would wrongly block installations that work.
    /// </summary>
    private static void WarnIfScomSdkMissing(ILoggerFactory loggerFactory)
    {
        if (ScomSdkResolver.FindSdkDirectory() is not null)
        {
            return;
        }

        loggerFactory
            .CreateLogger(typeof(ScomSdkResolver).FullName!)
            .LogWarning("{Message}", ScomSdkResolver.NotFoundMessage);
    }

    /// <summary>
    /// The 2026-07-28 revision expects cacheable results to carry <c>ttlMs</c> and
    /// <c>cacheScope</c>, and clients warn when they are missing. Private scope because a
    /// shared cache buys nothing for a single user's subprocess.
    /// </summary>
    private static McpRequestHandler<ListToolsRequestParams, ListToolsResult> AddToolListCacheHints(
        McpRequestHandler<ListToolsRequestParams, ListToolsResult> next) =>
        async (request, cancellationToken) =>
        {
            var result = await next(request, cancellationToken).ConfigureAwait(false);
            result.TimeToLive = ToolListTimeToLive;
            result.CacheScope = CacheScope.Private;
            return result;
        };
}

internal static class ThisAssembly
{
    public static string Version =>
        typeof(Program).Assembly.GetName().Version?.ToString(3) ?? "0.0.0";
}
```

### D. ScomSdkResolver.cs

Source: `src/Cookdown.Scom.Mcp/Scom/ScomSdkResolver.cs`. T008 copies it verbatim apart from the namespace and two `cookdown-scom-mcp` strings.

```csharp
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Reflection;

namespace Cookdown.Scom.Mcp.Scom;

/// <summary>
/// Loads Microsoft's SCOM SDK assemblies from the machine's own SCOM install.
/// </summary>
/// <remarks>
/// We ship none of them — they are not redistributable — so the reference cannot be satisfied
/// from our own folder. The installed generation rarely matches the one we compiled against,
/// which is why this is an <c>AssemblyResolve</c> hook: what a handler returns is not identity
/// checked. Where the console is installed the GAC usually resolves first and this never runs.
/// </remarks>
internal static class ScomSdkResolver
{
    public const string PathVariable = "SCOM_SDK_PATH";

    /// <summary>Matches the whole family: the SDK's own dependencies must resolve too.</summary>
    private const string AssemblyNamePrefix = "Microsoft.EnterpriseManagement";

    private static readonly object Sync = new object();

    private static IReadOnlyList<string>? _candidates;
    private static bool _reportedResolution;

    /// <summary>
    /// Must run before any SCOM type is mentioned: the CLR resolves an assembly while JIT-ing
    /// the method that mentions it, so a hook installed in that method is already too late.
    /// </summary>
    public static void Install()
    {
        AppDomain.CurrentDomain.AssemblyResolve += Resolve;
    }

    /// <summary>
    /// Diagnostic only. A null is not proof the SDK is missing — the GAC cannot be probed.
    /// </summary>
    public static string? FindSdkDirectory()
    {
        foreach (var candidate in Candidates())
        {
            if (File.Exists(Path.Combine(candidate, "Microsoft.EnterpriseManagement.Core.dll")))
            {
                return candidate;
            }
        }

        return null;
    }

    /// <summary>Spelled out, because the alternative is FileNotFoundException on an assembly name.</summary>
    public static string NotFoundMessage =>
        "Microsoft's SCOM SDK assemblies (Microsoft.EnterpriseManagement.*) were not found on this " +
        "machine. They are Microsoft's and are not redistributable, so this server does not ship " +
        "them. Either install the SCOM operations console, or copy the 'SDK Binaries' folder from " +
        "your management server and point " + PathVariable + " at it (or copy its contents next to " +
        "cookdown-scom-mcp.exe). Searched: " + string.Join("; ", Candidates()) + ".";

    private static Assembly? Resolve(object sender, ResolveEventArgs args)
    {
        var requested = new AssemblyName(args.Name).Name;

        if (requested is null ||
            !requested.StartsWith(AssemblyNamePrefix, StringComparison.OrdinalIgnoreCase))
        {
            return null;
        }

        // Satellite assemblies are asked for per culture and never present.
        if (requested.EndsWith(".resources", StringComparison.OrdinalIgnoreCase))
        {
            return null;
        }

        foreach (var candidate in Candidates())
        {
            var path = Path.Combine(candidate, requested + ".dll");

            if (!File.Exists(path))
            {
                continue;
            }

            try
            {
                var assembly = Assembly.LoadFrom(path);
                ReportOnce(candidate, assembly);
                return assembly;
            }
            catch (BadImageFormatException)
            {
                // 32-bit copy from an old console install. Keep looking.
            }
            catch (FileLoadException)
            {
                // Locked, or blocked by a zone identifier. Keep looking.
            }
        }

        return null;
    }

    private static IReadOnlyList<string> Candidates()
    {
        if (_candidates is not null)
        {
            return _candidates;
        }

        lock (Sync)
        {
            return _candidates ??= BuildCandidates();
        }
    }

    private static IReadOnlyList<string> BuildCandidates()
    {
        var candidates = new List<string>();

        Add(candidates, Environment.GetEnvironmentVariable(PathVariable));

        // Normal binding already looked here, so a copy present means a generation mismatch.
        Add(candidates, AppDomain.CurrentDomain.BaseDirectory);

        var programFiles = Environment.GetEnvironmentVariable("ProgramFiles");
        var programFilesX86 = Environment.GetEnvironmentVariable("ProgramFiles(x86)");

        foreach (var root in new[] { programFiles, programFilesX86 })
        {
            if (string.IsNullOrWhiteSpace(root))
            {
                continue;
            }

            foreach (var installRoot in SystemCenterRoots(root!))
            {
                // Management server before console: its SDK matches the management group.
                Add(candidates, Path.Combine(installRoot, "Server", "SDK Binaries"));
                Add(candidates, Path.Combine(installRoot, "Console", "SDK Binaries"));
            }
        }

        return candidates;
    }

    /// <summary>
    /// Enumerated, not hard-coded: SCOM 2019+ install under "Microsoft System Center", 2016
    /// under "Microsoft System Center 2016". Newest first.
    /// </summary>
    private static IEnumerable<string> SystemCenterRoots(string programFiles)
    {
        var current = Path.Combine(programFiles, "Microsoft System Center", "Operations Manager");

        if (Directory.Exists(current))
        {
            yield return current;
        }

        string[] versioned;

        try
        {
            versioned = Directory.GetDirectories(programFiles, "*System Center 20*");
            Array.Sort(versioned, StringComparer.OrdinalIgnoreCase);
            Array.Reverse(versioned);
        }
        catch (IOException)
        {
            yield break;
        }
        catch (UnauthorizedAccessException)
        {
            yield break;
        }

        foreach (var root in versioned)
        {
            var operationsManager = Path.Combine(root, "Operations Manager");

            if (Directory.Exists(operationsManager))
            {
                yield return operationsManager;
            }
        }
    }

    private static void Add(List<string> candidates, string? path)
    {
        if (string.IsNullOrWhiteSpace(path))
        {
            return;
        }

        string full;

        try
        {
            full = Path.GetFullPath(path!);
        }
        catch (ArgumentException)
        {
            return;
        }
        catch (NotSupportedException)
        {
            return;
        }
        catch (PathTooLongException)
        {
            return;
        }

        if (!candidates.Contains(full, StringComparer.OrdinalIgnoreCase))
        {
            candidates.Add(full);
        }
    }

    /// <summary>
    /// Which SDK bound is the first question in any support case, and resolution happens too
    /// late for startup logging to answer it.
    /// </summary>
    private static void ReportOnce(string directory, Assembly assembly)
    {
        if (_reportedResolution)
        {
            return;
        }

        lock (Sync)
        {
            if (_reportedResolution)
            {
                return;
            }

            _reportedResolution = true;
        }

        // stdout is the protocol channel.
        Console.Error.WriteLine(string.Format(
            CultureInfo.InvariantCulture,
            "cookdown-scom-mcp: loaded the SCOM SDK (version {0}) from {1}",
            assembly.GetName().Version,
            directory));
    }
}
```

### E. ScomConnection.cs

Source: `src/Cookdown.Scom.Mcp/Scom/ScomConnection.cs`. T012 and T009 adapt `GetOrConnect`, `Connect` and `Dispose`. **Do not copy**: `WindowsIdentity.GetCurrent().Name` (this is the identity trap, FR-014), the timer, the `_checkDue` health check, `Reconnect()`, the logger, or the default `localhost` server. Note that cookdown's `Connect` passes no credentials; this story adds them (FR-015).

```csharp
using System;
using System.Security.Principal;
using System.Threading;
using Microsoft.EnterpriseManagement;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using Cookdown.Scom.Mcp.Options;

namespace Cookdown.Scom.Mcp.Scom;

public sealed class ScomConnection : IScomConnection, IDisposable
{
    private readonly ScomOptions _options;
    private readonly ILogger<ScomConnection> _logger;
    private readonly object _connectLock = new object();
    private readonly object _checkLock = new object();
    private readonly string _identity;

    private volatile ManagementGroup? _managementGroup;
    private Timer? _checkTimer;
    private volatile bool _checkDue;
    private bool _disposed;

    public ScomConnection(IOptions<ScomOptions> options, ILogger<ScomConnection> logger)
    {
        _options = options.Value;
        _logger = logger;
        _identity = WindowsIdentity.GetCurrent().Name;   // WRONG for this story: the process account, not SCOM's
    }

    // ... ManagementGroup property with the interval health check and Reconnect() omitted (out of scope) ...

    /// <summary>
    /// Hand-rolled because every thread-safe <see cref="Lazy{T}"/> mode is wrong here:
    /// ExecutionAndPublication caches the failure and rethrows it for the life of the process,
    /// PublicationOnly opens two connections and drops one undisposed.
    /// </summary>
    private ManagementGroup GetOrConnect()
    {
        var connected = _managementGroup;

        if (connected is not null)
        {
            return connected;
        }

        lock (_connectLock)
        {
            if (_disposed)
            {
                throw new ObjectDisposedException(nameof(ScomConnection));
            }

            return _managementGroup ??= Connect();
        }
    }

    private ManagementGroup Connect()
    {
        _logger.LogInformation(
            "Connecting to SCOM management server {ManagementServer} as {Identity}.",
            _options.ManagementServer,
            _identity);

        var settings = new ManagementGroupConnectionSettings(_options.ManagementServer);
        var managementGroup = new ManagementGroup(settings);

        _checkTimer = new Timer(
            _ => _checkDue = true,
            state: null,
            dueTime: _options.ConnectionCheckInterval,
            period: Timeout.InfiniteTimeSpan);

        _logger.LogInformation("Connected to management group {ManagementGroupName}.", managementGroup.Name);

        return managementGroup;
    }

    public void Dispose()
    {
        if (_disposed)
        {
            return;
        }

        _disposed = true;
        _checkTimer?.Dispose();

        ManagementGroup? connected;

        // Under the lock, or an attempt in flight publishes a live connection after shutdown.
        lock (_connectLock)
        {
            connected = _managementGroup;
            _managementGroup = null;
        }

        if (connected is null)
        {
            return;
        }

        try
        {
            connected.Dispose();
        }
        catch (Exception ex)
        {
            // Disposing an already-broken connection commonly throws.
            _logger.LogDebug(ex, "Ignoring error while disposing the SCOM connection.");
        }
    }
}
```

For reference, cookdown's narrower seam, which this story replaces with `IAuthorisedScomConnection.UseManagementGroup<T>` (it exposes the SDK group, which the constitution forbids):

```csharp
public interface IScomConnection
{
    /// <summary>Reconnected transparently if the link dropped.</summary>
    ManagementGroup ManagementGroup { get; }
}
```

### F. AlertTools tool-type pattern

Source: `src/Cookdown.Scom.Mcp/Tools/AlertTools.cs` (head only). T014 follows the attribute and constructor-injection pattern.

```csharp
using System.ComponentModel;
using ModelContextProtocol.Server;

[McpServerToolType]
public sealed class AlertTools
{
    private readonly IScomConnection _connection;
    private readonly ILogger<AlertTools> _logger;

    public AlertTools(IScomConnection connection, ILogger<AlertTools> logger)
    {
        _connection = connection;
        _logger = logger;
    }

    [McpServerTool(
        Name = "scom_query_alerts",
        Title = "Query SCOM alerts",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description("Query open or historical alerts from SCOM's live operational database. ...")]
    public async Task<AlertQueryResult> QueryAlertsAsync(
        [Description("Only alerts with these severities. Defaults to Warning and Critical.")]
        AlertSeverity[]? severities = null,
        /* ... */)
    { /* ... */ }
}
```

### G. .gitignore

Source: `.gitignore`. T001 trims it and adds `appsettings.json`.

```gitignore
# Build output
bin/
obj/
artifacts/
*.user

# Never commit Microsoft's SCOM SDK assemblies — see README "SCOM SDK assemblies"
lib/scom-sdk/
*.dll

# Tooling
.vs/
.idea/
.vscode/
*.DotSettings.user
TestResults/

# OS
.DS_Store
```

### H. ScomOptions.cs

Source: `src/Cookdown.Scom.Mcp/Options/ScomOptions.cs`. T007 keeps `SectionName` and `ManagementServer` only, and removes the `"localhost"` default.

```csharp
using System;

namespace Cookdown.Scom.Mcp.Options;

/// <summary>
/// Bound from the <c>Scom</c> section — environment variables prefixed <c>SCOM_</c>, or
/// <c>appsettings.json</c>.
/// </summary>
public sealed class ScomOptions
{
    public const string SectionName = "Scom";

    public string ManagementServer { get; set; } = "localhost";

    /// <summary>The SDK's connection can drop silently, so it is re-checked on an interval.</summary>
    public TimeSpan ConnectionCheckInterval { get; set; } = TimeSpan.FromSeconds(15);

    /// <summary>Overrides discovery through the management group.</summary>
    public string? DataWarehouseConnectionString { get; set; }

    public TimeSpan DataWarehouseQueryTimeout { get; set; } = TimeSpan.FromSeconds(60);

    public TimeSpan RawDataRetention { get; set; } = TimeSpan.FromDays(10);

    public TimeSpan HourlyDataRetention { get; set; } = TimeSpan.FromDays(400);
}
```
