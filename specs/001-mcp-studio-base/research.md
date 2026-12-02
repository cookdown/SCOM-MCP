# Research: SCOM connection proof on the Cookdown SCOM MCP base

**Reader**: whoever implements and runs this story. Each decision says how strong its evidence is: *verified* (run or reflected on this machine), *documented* (vendor docs or known framework behaviour, not run here) or *unverified*.

## R1. MCP host on net48

- **Decision**: `ModelContextProtocol` 2.2.0, `Microsoft.Extensions.Hosting` 10.0.10 and `Microsoft.NETFramework.ReferenceAssemblies` 1.0.3 in a `net48`, x64 exe. These are cookdown's pins, and all three are in the local NuGet cache.
- **Evidence**: *verified* that it compiles. On 2026-11-17 a throwaway probe built clean (0 warnings) with a structured-content tool, `AddListToolsFilter`, `ListToolsResult.TimeToLive` and `CacheScope.Private`. The netstandard2.0 build of `ModelContextProtocol.Core` 2.2.0 documents `McpServerToolAttribute.UseStructuredContent`. *Unverified* that it runs: see R2. Cookdown's README says it runs in Claude Desktop, but there is no proof record behind that.
- **Alternatives rejected**: 2.4.0 is also cached. It was not chosen because 2.2.0 is the version cookdown compiled against.

## Catalogue cache and launch modes

The source host at `a6a2ffc` chose a 30-minute private lifetime for the tool schemas. The catalogue is fixed for the lifetime of its stdio process. PR 20 set the lifetime to zero when it introduced four startup catalogues. This made repeated discovery fetch the same schemas. Only the catalogue receives this hint. Operational-state reads and per-connection configuration caches follow their existing [freshness and recovery rules](../../.specify/memory/constitution.md).

Restore `ttlMs = 1800000` and `cacheScope = private`. Keep the default MCP name and version. Append SemVer build metadata to the advertised version in the other three modes: `+sdk-only`, `+writes` or `+writes.sdk-only`. Offline help reports the same version. A version-aware cache can distinguish two launches of the same executable with different arguments. Dispatch still uses the current process's registered tools. The TypeScript SDK can persist list responses across clients and namespaces them using the connected server identity and the private cache partition. [Client cache options](https://ts.sdk.modelcontextprotocol.io/v2/api/%40modelcontextprotocol/client/client/client.html)

Verified on 2026-12-02 with `@modelcontextprotocol/client` 2.4.0 over stdio. Four clients sequentially shared one response store and the same user partition. In each mode, three calls to `listTools()` sent three wire requests to merged main and one to the patched host. The new clients saw 24, 23, 26 and 25 tools respectively, with the expected write and warehouse tools in every case. The [host-mode regression test](../../tests/Test-HostModes.ps1) pins the cache hints, version metadata, offline help and rejection of direct calls to disabled tools.

## R2. Defender blocks newly built executables on the development workstation

- **Finding**: *verified*. Starting the probe exe failed with "Access is denied", both from `%TEMP%` and from a folder under the repo. The Defender log shows event 1121 for attack surface reduction rule `01443614-CD74-433A-B99E-2ECDC07BFC25`. That rule blocks executables that do not meet a prevalence, age or trusted-list test, and it is set by IT.
- **Consequence**: the acceptance example needs a machine where the built exe is allowed to run, can reach the lab management server, and can run the server as account A. That might be a lab machine without the rule, or this workstation with an IT exclusion. If no such machine is available when the story runs, that is the story's first blocking condition: record `blocked` and stop. Working around the rule is out of scope and not ours to do.
- **Alternatives rejected**: loading the assembly into another process to dodge the rule, which would bypass a deliberate control.

## R3. Where the build finds the SCOM SDK

- **Decision**: per the owner (2026-11-17), the build machine has `SCOM_SDK_PATH` set. `Directory.Build.props` sets `ScomSdkPath` from `-p:ScomSdkPath=...` or from `SCOM_SDK_PATH`, and nothing else. A target fails the build with a clear message if it is empty or has no `Microsoft.EnterpriseManagement.Core.dll`. The same variable is also the first folder `ScomSdkResolver` searches at run time.
- **Evidence**: *verified* that the SDK is at `C:\Program Files\Microsoft System Center\Operations Manager\Console\SDK Binaries` (assembly version 7.0.5000.0) on the development workstation, and that `SCOM_SDK_PATH` is not set in this session yet.
- **Alternatives rejected**: cookdown's probing of four install folders at build time. The owner's answer makes it unnecessary (Principle V).

## R4. SDK connection API

- **Decision**: `new ManagementGroupConnectionSettings(server)` with `Domain`, `UserName` and `Password` (a `SecureString`) set from the credential variables, then `new ManagementGroup(settings)`, which connects. After that, `Name`, `IsConnected` and `GetUserName()`. `ManagementGroup` is `IDisposable`.
- **Evidence**: *verified* by reflecting over the installed SDK. `ConnectionSettings` declares `UserName`, `Domain` and `Password`, all settable. `GetUserName()` and `GetUserSid()` come from `EnterpriseManagementGroup`. *Unverified*: what `GetUserName()` returns under explicit credentials, and in what letter case. Acceptance example 1 is what observes it.
- **Identity**: read once, straight after the connect succeeds, and held by `ManagementGroupConnection`. A connection's identity cannot change, and reading it later would fail once the connection drops.
- **Not used**: `SendReceiveTimeout` and `InactivityTimeout` are settable, but no timeout is in scope. The SDK defaults apply.

## R5. Configuration sources and content root

- **Decision**: `Host.CreateApplicationBuilder(new HostApplicationBuilderSettings { Args = args, ContentRootPath = AppContext.BaseDirectory })`, followed by `AddEnvironmentVariables("SCOM_")`.
- **Why the content root**: *documented*. The default content root is the current directory. An MCP client launches the exe from its own folder, so an `appsettings.json` beside the exe would be silently ignored.
- **Precedence** (*documented*; last added wins): `SCOM_Scom__ManagementServer` beats `--Scom:ManagementServer=...`, which beats `appsettings.json`. This is recorded in [proof.md](proof.md) and not otherwise built on.
- **Side effect**: the `SCOM_` prefix also loads `SCOM_USERNAME`, `SCOM_PASSWORD` and `SCOM_SDK_PATH` into configuration as `USERNAME`, `PASSWORD` and `SDK_PATH`. Nothing reads or logs them there. The adapter reads the credentials with `Environment.GetEnvironmentVariable` (FR-015).
- **No `appsettings.json` in the repo**: it is optional, and shipping one invites committing a lab server name. [proof.md](proof.md) shows the file to create beside the exe.
- **Evidence gap**: a probe of the content root and precedence was written but could not run (R2).

## R6. Failures stay inside the tool

- **Decision**: validation and connect both happen on the first `UseManagementGroup` call, never in a constructor or in `Create`. That covers the missing management server (FR-022), a half-set credential pair (FR-016), `SCOM_USERNAME` with no `\`, and the SDK connect itself. The MCP library resolves `IAuthorisedScomConnection` before the tool body runs, so anything thrown during resolution would reach the client as a protocol error.
- **Missing SDK** (FR-020): the CLR loads an SDK assembly when it JIT-compiles the first method that mentions an SDK type, and throws at that method's call site. The tool body therefore calls the adapter only inside its `try`, and the adapter's SDK-touching code sits in methods marked `NoInlining`. A `FileNotFoundException` or `FileLoadException` naming `Microsoft.EnterpriseManagement*` is mapped to `ScomSdkResolver.NotFoundMessage`. This is *unverified* and reported as such (spec edge case).
- **Failed connect not cached** (FR-017): a hand-rolled double-checked lock that publishes only a successful connection, as cookdown's `GetOrConnect` does, because `Lazy<T>` in ExecutionAndPublication mode caches the exception.

## R7. Tool result shape

- **Decision**: `[McpServerTool(Name = "scom_test_connection", UseStructuredContent = true)]` returning a plain class. Optional members carry `[JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]`, so the success and failure shapes match the contract exactly. There are no records or `init` accessors, so net48 needs no `IsExternalInit` shim.
- **Evidence**: *verified* that a structured-content tool returning a plain class compiles on net48 (probe). *Unverified*: the exact JSON on the wire.

## R8. Keeping SDK binaries out of the output

- **Decision**: the SDK `Reference` items are in the Adapter project only, with `Private=false`. An `AfterBuild` check in the host project fails the build if any `Microsoft.EnterpriseManagement*.dll` lands in its output. Principle V allows this because it is a safety invariant: the binaries are not redistributable.
- **Alternative rejected**: a check in a packaging script. There is no packaging in this story.
