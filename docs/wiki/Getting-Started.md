# Getting started

Start on a 64-bit Windows computer that can reach your SCOM management server. You need .NET Framework 4.8, the Microsoft Operations Manager SDK (supplied with the console), and an account with access to your management group. Get the ZIP and SHA-256 from your administrator and extract it to a permanent folder, or build the host from source. Client registrations refer to the executable in that folder. [Install from ZIP](Install-from-ZIP.md) · [Build from source](#build-from-source)

## Choose your client

| Client | Setup | Fast Lab verification through 29 November 2026 |
| --- | --- | --- |
| [Claude Code](Getting-Started-with-Claude-Code.md) | Register for your Windows user with the installer. | A packaged install reached SCOM from Claude Code on 28 November. The fresh registration reported **Connected** on 29 November. |
| [Claude Desktop](Getting-Started-with-Claude-Desktop.md) | Run the installer, then quit and reopen Desktop. | The saved configuration returned the expected connection and five recent alerts. A Claude usage limit stopped the in-app attempt before a tool ran. |
| [Codex](Getting-Started-with-Codex.md) | Register the executable with the native Windows CLI. | A fresh Codex chat verified the connection and returned five recent alerts. |
| [ChatGPT](Getting-Started-with-ChatGPT.md) | Use a local desktop host or a private Secure MCP Tunnel for web. | OpenAI’s local tunnel test returned the expected connection and five alerts. Desktop and web chat checks remain open. |
| [Microsoft Copilot](Getting-Started-with-Microsoft-Copilot.md) | Check your product. Microsoft 365 Copilot and Copilot Studio need a remote endpoint. | Compatibility guidance. A hosted Cookdown integration is under consideration. |
| [GitHub Copilot](Getting-Started-with-GitHub-Copilot.md) | Register the local Windows command in VS Code or Copilot CLI. | Copilot CLI chat verified the connection. VS Code’s MCP client verified the connection and read recent alerts through its local tool API. |

Verify the group and account from inside your chosen client before using it on shift.

## Build from source

On 64-bit Windows, you need the .NET SDK to build, .NET Framework 4.8 to run the host, and the Microsoft SCOM SDK. The Operations Manager console supplies the SDK assemblies. Your host must be able to reach the management server.

From the repository root, set the path to your SDK folder and build the host.

```powershell
$env:SCOM_SDK_PATH = 'C:\Program Files\Microsoft System Center\Operations Manager\Console\SDK Binaries'
dotnet build .\src\Cookdown.Scom.Mcp.Host\Cookdown.Scom.Mcp.Host.csproj -c Release
```

Use the Release build from `src\Cookdown.Scom.Mcp.Host\bin\Release\net48` in your client guide. When the guide runs the installer from the ZIP, use `.\tools\setup\Install-CookdownScomMcp.ps1` from the repository root and keep the same client options. [Setup options](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/tools/setup/README.md)

## Register the host manually

For a client that supports local stdio servers, use the executable in `src\Cookdown.Scom.Mcp.Host\bin\Release\net48` or the extracted ZIP. Keep it with its companion files. For example, a Claude Desktop entry in `claude_desktop_config.json` looks like this. Substitute your executable path and management server.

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

If the SDK is in a custom folder, set `SCOM_SDK_PATH` in the host's environment. For a separate SCOM account, save it in the client user's Windows Credential Manager. With no configured credentials or default vault entry, the host uses its Windows identity. Restart the client after changing its settings. [Credential setup and precedence](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/docs/025-credential-manager-connection.md)

## Check your connection

> Which management group am I connected to, and which account does SCOM see?

Check that `scom_test_connection` returns `isConnected: true` and the expected `managementServer`, `managementGroup` and `identity`. If any differ, see [Troubleshooting](Troubleshooting.md).

Then try “Show me the five newest alerts raised in the last 24 hours.” An empty list means no visible alerts matched that window. [Review recently raised alerts](Review-Recent-Alerts.md)
