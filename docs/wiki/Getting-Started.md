# Getting started

Start on a 64-bit Windows computer that can reach your SCOM management server. You need .NET Framework 4.8, the Microsoft Operations Manager SDK (supplied with the console), and an account with access to your management group. Use the Claude Desktop MCPB extension, extract the ZIP to a permanent folder for a local stdio client, or build the host from source. [Downloads and checksums](https://github.com/cookdown/SCOM-MCP/blob/main/docs/releasing.md#getting-the-v1-packages) · [Install from ZIP](Install-from-ZIP.md) · [Build from source](#build-from-source)

## Choose your client

| Client | Setup | Historical donor verification through 29 November 2026 |
| --- | --- | --- |
| [Claude Code](Getting-Started-with-Claude-Code.md) | Register for your Windows user with the installer. | A packaged install reached SCOM from Claude Code on 28 November. The fresh registration reported **Connected** on 29 November. |
| [Claude Desktop](Getting-Started-with-Claude-Desktop.md) | Open the MCPB or run the ZIP installer, then quit and reopen Desktop. | The saved configuration returned the expected connection and five recent alerts. A Claude usage limit stopped the in-app attempt before a tool ran. |
| [Codex](Getting-Started-with-Codex.md) | Register the executable with the native Windows CLI. | A fresh Codex chat verified the connection and returned five recent alerts. |
| [ChatGPT](Getting-Started-with-ChatGPT.md) | Use a local desktop host or a private Secure MCP Tunnel for web. | OpenAI’s local tunnel test returned the expected connection and five alerts. Desktop and web chat checks remain open. |
| [Microsoft Copilot](Getting-Started-with-Microsoft-Copilot.md) | Check your product. Microsoft 365 Copilot and Copilot Studio need a remote endpoint. | Compatibility guidance. A hosted Cookdown SCOM MCP integration is under consideration. |
| [GitHub Copilot](Getting-Started-with-GitHub-Copilot.md) | Register the local Windows command in VS Code or Copilot CLI. | Copilot CLI chat verified the connection. VS Code’s MCP client verified the connection and read recent alerts through its local tool API. |

Verify the group and account from inside your chosen client before using it on shift.

## Choose host options

| ZIP launch arguments | SDK reads and recent performance | SQL warehouse history | Alert updates and action execution |
| --- | --- | --- | --- |
| None | Available | Available on request | Hidden |
| `--disable-data-warehouse` | Available | Hidden | Hidden |
| `--enable-writes` | Available | Available on request | Available under the SCOM account's permissions |
| Both | Available | Hidden | Available under the SCOM account's permissions |

Select the equivalent checkboxes for the MCPB extension. The ZIP setup script takes
`-DisableDataWarehouse` and `-EnableWrites`. Restart the client after changing modes and ask for the
installed tools. Integrated warehouse access uses the launching Windows account even when the SDK
uses a separate saved account. [Configuration reference](https://github.com/cookdown/SCOM-MCP/blob/main/docs/configuration.md)

## Build from source

On 64-bit Windows, you need the .NET SDK to build, .NET Framework 4.8 to run the host, and the Microsoft SCOM SDK. The Operations Manager console supplies the SDK assemblies. Your host must be able to reach the management server.

From the repository root, set the path to your SDK folder and build the host.

```powershell
$env:SCOM_SDK_PATH = 'C:\Program Files\Microsoft System Center\Operations Manager\Console\SDK Binaries'
dotnet build .\src\CookdownCommunity.Scom.Mcp.Host\CookdownCommunity.Scom.Mcp.Host.csproj -c Release
```

Use the Release build from `src\CookdownCommunity.Scom.Mcp.Host\bin\Release\net48` in your client guide. When the guide runs the installer from the ZIP, use `.\tools\setup\Install-CookdownScomMcp.ps1` from the repository root and keep the same client options. [Setup options](https://github.com/cookdown/SCOM-MCP/blob/main/tools/setup/README.md)

## Register the host manually

For a client that supports local stdio servers, use the executable in `src\CookdownCommunity.Scom.Mcp.Host\bin\Release\net48` or the extracted ZIP. Keep it with its companion files. For example, a Claude Desktop entry in `claude_desktop_config.json` looks like this. Substitute your executable path and management server.

```json
{
  "mcpServers": {
    "scom": {
      "command": "C:\\Tools\\Cookdown\\cookdown-scom-mcp.exe",
      "args": ["--Scom:ManagementServer=scom.example.org"]
    }
  }
}
```

If the SDK is in a custom folder, set `SCOM_SDK_PATH` in the host's environment. For a separate SCOM account, save it in the client user's Windows Credential Manager. With no configured credentials or default vault entry, the host uses its Windows identity. For a different mode, add the corresponding startup options to `args`. Restart the client after changing its settings. [Credential setup and precedence](https://github.com/cookdown/SCOM-MCP/blob/main/docs/configuration.md#management-server-and-scom-credentials)

## Check your connection

> Which management group am I connected to, and which account does SCOM see?

Check that `scom_test_connection` returns `isConnected: true` and the expected `managementServer`, `managementGroup` and `identity`. If any differ, see [Troubleshooting](Troubleshooting.md).

Then try “Show me the five newest alerts raised in the last 24 hours.” An empty list means no visible alerts matched that window. [Review recently raised alerts](Review-Recent-Alerts.md)
