# Research: list alert resolution states (story 003)

**Reader**: the implementer. Each entry is a decision the plan relies on, with the evidence behind it. The [spec](spec.md) holds the domain handoff and the out-of-scope list.

## R1. The SDK call and what it returns

- **Decision**: one call, `ManagementGroup.OperationalData.GetMonitoringAlertResolutionStates()`, which returns `IList<MonitoringAlertResolutionState>` (namespace `Microsoft.EnterpriseManagement.Monitoring`). Read `ResolutionState` (`byte`), `Name` (`string`) and `IsSystem` (`bool`) from each item. Treat a `null` return as an empty list. Order by `ResolutionState` in the Adapter.
- **Rationale**: the prototype's C02 operation (`target-operations/examples/C02-ResolutionStates.cs` and `D11-ResolutionStates.cs`) uses exactly this call, with the `null` guard, and orders numerically. Its lab test, `ResolutionStateCatalogueTests`, asserts that the system states are exactly the seven defaults, that custom states have `IsSystem` false, and that names come back as the console shows them. The call has no parameters, no paging and no server-side filter, so there is no leaner `Partial*` option to prefer (architecture constraint "stay lean").
- **Not verified here**: this machine has no `SCOM_SDK_PATH`, so the signature was not reflected locally. The build verifies it, because the Adapter compiles against the SDK.
- **Alternatives rejected**: the SDK enum `SystemMonitoringAlertResolutionState`. It is a static table, so it is the likely trap. Its names also disagree with the catalogue: the prototype test asserts that the enum's `Resolved` member is 255, which the catalogue calls `Closed`. Names come only from the catalogue.

## R2. Where the result type lives and how it serialises

- **Decision**: Core gets `Alerts/ResolutionState.cs`: an immutable class with `int Code`, `string Name` and `bool IsSystem`, set through its constructor. `GetResolutionStates()` returns `IReadOnlyList<ResolutionState>`. This realises the Adapter design's `ResolutionStateList` without adding a wrapper type. The Host's tool result, `ResolutionStatesResult` (in `Tools/AlertTools.cs`, beside the tool, as `ConnectionTestResult` is beside its tool), has `resolutionStates` and `error`, each left out when null, with `[JsonPropertyName]` as in story 001.
- **Rationale**: Core stays `netstandard2.0` with no package references. The element type needs no JSON attributes. The MCP SDK serialises with Microsoft's `System.Text.Json` (`ModelContextProtocol.Core` 2.2.0 depends on `System.Text.Json` 10.0.10 for `netstandard2.0`). Its documented `McpJsonUtilities.DefaultOptions` turn on `JsonSerializerDefaults.Web` (camelCase) and `JsonIgnoreCondition.WhenWritingNull`. So `Code`, `Name` and `IsSystem` appear as `code`, `name` and `isSystem`. This was checked in the package's XML docs, not at runtime. The happy-path test asserts on those exact names, so a wrong assumption fails the proof rather than passing silently. `Code` is an `int` so the output schema shows a plain integer; the Adapter converts from `byte`.
- **Alternatives rejected**: a `ResolutionStateList` class in Core (nothing needs more than a list; Principle V). Adding `System.Text.Json` to Core for attributes (a new dependency for something the defaults already do). A second, Host-only element type that maps from Core (duplicates the shape).

## R3. The area's cache

- **Decision**: `BaseManagementGroupOperation.Cache` is a protected `ConcurrentDictionary<string, object>`. `ClearCache()` calls `Cache.Clear()`. `AlertOperations.GetResolutionStates()` uses `Cache.GetOrAdd("ResolutionStates", _ => Load())` and casts the result back to `IReadOnlyList<ResolutionState>`. `Load()` reads, orders and converts to Core objects, then wraps the array in a `ReadOnlyCollection`.
- **Rationale**:
  - What is cached is our own immutable Core list, not SDK objects, so it is safe to hand to every caller and to share between threads.
  - `GetOrAdd` does not store a value when the factory throws, so a failed read is retried on the next call. A `Lazy<T>` in the default mode would remember the exception.
  - Under a race, two callers may both read the catalogue once. That is harmless for a small configuration read, and it keeps the code free of locks.
  - The cache belongs to the area, the area to one `ManagementGroupConnection`, and the connection to one `AuthorisedScomConnection`, so it goes when the connection is discarded (FR-011). Nothing calls `ClearCache()` in this story.
- **Alternatives rejected**: `MemoryCache` (the constitution reserves it for single-item lookups, which are out of scope). A typed `Lazy<IReadOnlyList<ResolutionState>>` field on `AlertOperations` (simpler for one entry, but it would leave the design's base-class `Cache` with nothing in it, and it caches failures).

## R4. How an area reaches the SDK group

- **Decision**: `ManagementGroupConnection` gets an `internal ManagementGroup Group` property. `AlertOperations` reads it through the base class's protected `Connection`. `Alerts` is a public property backed by `private readonly Lazy<IAlertOperations>`, created in the constructor as `new Lazy<IAlertOperations>(() => new AlertOperations(this))`.
- **Rationale**: `internal` keeps the group inside the Adapter assembly. The Adapter has no `InternalsVisibleTo`, so the Host still cannot reach it, which is what the constraint "the connection hides the SDK group" protects. The `AlertOperations` constructor only stores its argument and cannot throw, so the default thread-safe `Lazy` mode is enough.
- **Alternatives rejected**: passing the `ManagementGroup` straight into `AlertOperations` (it bypasses the base's `Connection`, which the design names); a public accessor (breaks the constraint).

## R5. Errors and a missing SDK

- **Decision**: `AlertTools.ListResolutionStates()` follows `scom_test_connection`: a `try` around `UseManagementGroup`, a missing-SDK catch that returns `ScomSdkResolver.NotFoundMessage`, and a catch-all that returns `ex.Message`. The missing-SDK check moves from a private method on `ConnectionTools` to `internal static bool IsMissingSdk(Exception)` on `ScomSdkResolver`, unchanged, and both tools call it.
- **Rationale**: FR-005 requires the same text for a missing SDK. Two callers is the concrete repeated need Principle V asks for. The method's body moves without change, so `scom_test_connection` behaves as before, and the regression check covers it.
- **Alternatives rejected**: copying the method into `AlertTools` (two copies of one rule).

## R6. Folder and namespace move

- **Decision**: move every file with `git mv` so history follows it, then change each namespace to match its folder (`Cookdown.Scom.Mcp.Adapter.Connection`, `Cookdown.Scom.Mcp.Adapter.Operations`, `Cookdown.Scom.Mcp.Adapter.Operations.Alerts`, `Cookdown.Scom.Mcp.Core.Configuration`, `Cookdown.Scom.Mcp.Core.Alerts`, `Cookdown.Scom.Mcp.Host.Tools`, `Cookdown.Scom.Mcp.Host.Sdk`). `Program.cs` stays in `Cookdown.Scom.Mcp.Host` and adds `using` lines. Do the move as its own step, build, and run story 001's two scripts before adding the new tool.
- **Rationale**:
  - SDK-style projects include files from subfolders automatically, so no `.csproj` changes.
  - `WithToolsFromAssembly()` finds tool types in any namespace, and serialised results carry no type names, so `scom_test_connection` is unchanged on the wire.
  - Running the regression check straight after the move separates move faults from new-tool faults.
  - The namespace `Cookdown.Scom.Mcp.Adapter.Connection` and the protected property `Connection` on `BaseManagementGroupOperation` share a name. Inside the class, member lookup finds the property first, so this compiles. Refer to the type as `ManagementGroupConnection` through a `using`, never as `Connection.ManagementGroupConnection`.
- **Alternatives rejected**: delete and re-add files (loses history); moving the new code in a separate story (the spec puts the move in this one).

## R7. Test configuration for the custom state

- **Decision**: the happy-path script reads `.claude/expected-resolution-state.json`, holding `{ "code": <1-254>, "name": "<name>" }`. Add that exact path to `.gitignore`. If the file is missing, or its code or name is missing, the script prints what is missing and exits 1 before calling the harness (FR-018).
- **Rationale**: an agent running the build unattended needs it in a file, not in shell variables someone has to set. It lives beside the profiles, but its name does not match `scom-*.json`, so the harness never lists it as a profile.
- **Alternatives rejected**: environment variables (easy to lose between shells); a value in the profile's `env` block (it would be passed to the server, and it mixes test expectations into server configuration); a `-CustomCode`/`-CustomName` parameter (story 002's test-script contract fixes `-Profile` as the only parameter).
- **Lab note**: the prototype's lab carries fixture custom states 160 and 161 (`Cookdown.Lab.Fixtures`). If this is the same lab, those rows will appear too, and FR-016 requires each to have `isSystem: false`. The owner still creates and records their own state, as the spec requires.

## R8. Custom state names in local results

The happy-path test compares the configured name and code to SCOM. Local summaries preserve lab names. The shared writer redacts secret fields and checks profile secrets before saving.

## R9. Prompts

- **Decision**:
  - Happy path: "Call the scom_list_resolution_states tool once, then report its result."
  - Wrong password: "Call the scom_list_resolution_states tool twice, one call after the other (not in parallel), then report both results."
- **Rationale**: these mirror story 001's prompts, which the harness has already run in the lab. The harness forces the single allowed tool, and the scripts count calls, so a model that does something else fails mechanically.
