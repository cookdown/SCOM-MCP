# Third-party notices

## Components bundled in the distributable artifacts

### ModelContextProtocol (.NET SDK)

Licensed under the Apache License, Version 2.0.
Copyright © Model Context Protocol a Series of LF Projects, LLC.
<https://github.com/modelcontextprotocol/csharp-sdk>

A copy of the Apache License, Version 2.0 is available at
<https://www.apache.org/licenses/LICENSE-2.0>.

### Microsoft .NET libraries

The `Microsoft.Extensions.*`, `Microsoft.Bcl.*`, `Microsoft.Extensions.AI.Abstractions` and
`System.*` assemblies in the release artifact — among them `System.Text.Json`,
`System.IO.Pipelines`, `System.Collections.Immutable`, `System.Threading.Channels`,
`System.Diagnostics.DiagnosticSource`, `System.Net.ServerSentEvents`, `System.Memory` and
`System.Buffers` — are licensed under the MIT License.
Copyright © Microsoft Corporation.
<https://github.com/dotnet/runtime>, <https://github.com/dotnet/extensions>

Every assembly in the artifact is one of the above, or is built from this repository.

## Components NOT bundled

### Microsoft System Center Operations Manager SDK

`Microsoft.EnterpriseManagement.Core` and `Microsoft.EnterpriseManagement.OperationsManager`
are Microsoft's. No public licence grants a right to redistribute them, so **this project
ships neither of them**, in this repository or in any release artifact:

- The build *compiles against* a licensed copy on the build machine. Compiling against a
  library is not redistributing it.
- The `Reference` items that name them carry `<Private>false</Private>`, so they are not
  copied into the build output, and `packaging/build-bundle.ps1` fails the build if one ever
  reaches it.
- At runtime the server loads them from the machine's own SCOM installation — see
  `ScomSdkResolver` and the README section [SCOM SDK
  assemblies](README.md#scom-sdk-assemblies).

Your use of those assemblies is governed by your own System Center licence. Nothing in this
project grants any right to them.

# Publisher

Cookdown SCOM MCP is authored and maintained by Cookdown. Copyright is held by Squared Up Ltd,
which is also the publisher: release binaries are Authenticode signed by Squared Up Ltd, so that
is the publisher name Windows displays.

# Trademarks

Microsoft, System Center, System Center Operations Manager and SCOM are trademarks of the
Microsoft group of companies. This project is not affiliated with, endorsed by, or sponsored by
Microsoft. Product names are used only to identify the software this server interoperates with.
