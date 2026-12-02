# Contributing

We welcome feedback from anyone using Cookdown SCOM MCP. Tell us what worked, what got in the way, or which SCOM task you would like help with. [Share feedback](https://github.com/cookdown/SCOM-MCP/issues/new?template=feedback.md) · [Report a bug or request a feature](https://github.com/cookdown/SCOM-MCP/issues/new/choose)

## Projects and prerequisites

The repository is split so that most of it builds anywhere, and only a small part needs SCOM:

| Project                                   | Needs SCOM to build? | Needs SCOM to test?              |
| ----------------------------------------- | -------------------- | -------------------------------- |
| `CookdownCommunity.Scom.Mcp.Core` | No | No |
| `CookdownCommunity.Scom.Mcp.Core.Tests`   | No                   | No                               |
| `CookdownCommunity.Scom.Mcp.Adapter` and `CookdownCommunity.Scom.Mcp.Host` | SCOM SDK | Windows for stdio checks, plus a management group for live tests |

The Adapter references Microsoft's `Microsoft.EnterpriseManagement.*` assemblies. They
are Microsoft's to license, so they are not in this repository and a build cannot fetch them
from anywhere public. Building that project needs a copy — most easily a machine with the
**SCOM operations console** installed, which supplies them under `Program Files`.

Users need a copy too, for the same reason — the release ships no Microsoft assemblies, and the
server loads them from the machine's own SCOM install at runtime. That is usually already true
where it runs. See [SCOM SDK assemblies](docs/scom-sdk.md).

If you don't have SCOM, you can still work productively:

```bash
dotnet build src/CookdownCommunity.Scom.Mcp.Core/CookdownCommunity.Scom.Mcp.Core.csproj
dotnet test  tests/CookdownCommunity.Scom.Mcp.Core.Tests/CookdownCommunity.Scom.Mcp.Core.Tests.csproj
```

### Checks CI will run

Warnings are errors here, and .NET analyzers are on, so most style and correctness feedback
arrives from the compiler. Formatting comes from `.editorconfig` — run it before pushing:

```bash
dotnet format src/CookdownCommunity.Scom.Mcp.Core/CookdownCommunity.Scom.Mcp.Core.csproj
dotnet format tests/CookdownCommunity.Scom.Mcp.Core.Tests/CookdownCommunity.Scom.Mcp.Core.Tests.csproj
```

CI runs the same with `--verify-no-changes`. If you touch the release scripts or a workflow,
[PSScriptAnalyzer](https://github.com/PowerShell/PSScriptAnalyzer) and
[actionlint](https://github.com/rhysd/actionlint) cover those:

```bash
pwsh -c "Invoke-ScriptAnalyzer -Path ./packaging -Recurse -Settings ./PSScriptAnalyzerSettings.psd1"
actionlint
```

A rule that does not suit this project is turned off in `.editorconfig` or
`PSScriptAnalyzerSettings.psd1` with a comment explaining why. Please follow that rather than
suppressing inline, so the reasoning stays in one place.

Criteria building, warehouse resolution selection, SQL construction, result shaping and limits
all live in `Core`, deliberately, so that they are reviewable and testable without a SCOM
estate. Please put new logic there whenever it does not strictly need the SDK — it keeps the
project contributable.

### Build against the SCOM 2016 SDK

The generation you compile against sets the **minimum SCOM version the binary supports**, since
the server loads the user's own copy at runtime: build against a 2022 console's SDK and every
customer below 2022 gets a `MissingMethodException`. Compiling old and running new is the safe
direction, so prefer the **2016 SDK (7.0.5000.0)** even where a newer console is installed —
which is what release builds use. Point the build at it explicitly:

```bash
export SCOM_SDK_PATH=/path/to/SDK\ Binaries   # or $env:SCOM_SDK_PATH on Windows
dotnet build src/CookdownCommunity.Scom.Mcp.Host/CookdownCommunity.Scom.Mcp.Host.csproj -c Release
```

Run the stdio mode and help checks on Windows with PowerShell 7.4 or later. They exercise the
production executable without contacting a live management group or warehouse.

```powershell
./tests/Test-HostModes.ps1 -HostExecutable src/CookdownCommunity.Scom.Mcp.Host/bin/Release/net48/cookdown-scom-mcp.exe
./tests/Test-OperatorToolHelp.ps1 -HostExecutable src/CookdownCommunity.Scom.Mcp.Host/bin/Release/net48/cookdown-scom-mcp.exe
```

For live acceptance, use an authorized lab and the packaged executable.
[Migration acceptance matrix](docs/migration-plan.md#scomlab-acceptance-matrix)

## Standards

- Target the current MCP specification. New tools declare accurate annotations
  (`ReadOnly`, `Idempotent`, `Destructive`, `OpenWorld`) and structured output.
- Never build a SCOM criteria string or SQL statement by concatenating caller input. Property
  and column names come from allow-lists; values are escaped or parameterised. See
  `AlertCriteria` and `PerformanceQueryBuilder` for the established patterns, and add tests
  that assert an injection payload is neutralised.
- Every tool takes a bounded limit and reports truncation. An unbounded result exhausts the
  model's context window, which is a correctness bug, not a performance one.
- Nothing writes to `stdout` except the protocol. Diagnostics go to `stderr` via `ILogger`.
- Comments are terse and explain _why_, not what. If the code says it, don't repeat it; if a
  choice would look wrong to the next reader, say why in a line or two.
- Tests are named `Given_When_Then`, so a failure reads as a sentence in the runner output.
- New dependencies on the server need justification: it is deployed onto management servers by
  cautious administrators.

## Pull requests

Documentation fixes and code changes are welcome. GitHub fills in the description when you open a pull request. [Pull request template](.github/PULL_REQUEST_TEMPLATE.md)

- Branch from `main`.
- Keep the change focused, and say in the description what you verified and how — especially
  whether it was exercised against a live management group, since CI cannot do that.
- New behaviour needs tests. If the change is in the server project and cannot be unit tested,
  say so explicitly and describe the manual verification.
