# Getting started with ChatGPT

Choose the instructions for the place where you chat. On a Windows desktop with local MCP settings, the app can start Cookdown SCOM MCP directly. A browser workspace connects through an administrator-configured private tunnel. Both routes need a Windows host that can reach SCOM. [Windows prerequisites and ZIP](Install-from-ZIP.md) · [OpenAI MCP configuration](https://learn.chatgpt.com/docs/extend/mcp)

## Prepare the Windows host

Extract the package to a permanent folder. Open PowerShell there as the Windows user who will run the local client or tunnel. Choose a distinct credential target for this connection.

```powershell
.\Install-CookdownScomMcp.ps1 -Client None -CredentialTarget cookdown-chatgpt
```

Enter the management server and select the SDK folder. For a saved account, pick **Saved account** and use an account scoped to the SCOM data you need. The installer saves its credential in this Windows user’s vault. For **Integrated**, the installer removes any credential at the selected target. To use the Windows identity, omit the explicit target in your client settings and ensure the default Cookdown SCOM MCP vault entry and environment credential overrides are absent. Check the identity reported by setup. [How Cookdown SCOM MCP chooses an account](https://github.com/cookdown/SCOM-MCP/blob/main/docs/configuration.md#management-server-and-scom-credentials)

## ChatGPT desktop with local computer access

1. In the desktop app, open **Settings → MCP servers → Add server**. Select **STDIO**, name the entry `cookdown-chatgpt` and enter the absolute path to `cookdown-scom-mcp.exe`. On installations that share Codex host settings, you can also register the entry with the local Codex CLI. Register it once on the host you selected. [Codex registration](Getting-Started-with-Codex.md)
2. Set `SCOM_Scom__ManagementServer` to your management server and `SCOM_SDK_PATH` to your SDK folder. For the saved-account example, set `SCOM_CREDENTIAL_TARGET` to `cookdown-chatgpt`. Keep passwords out of client settings.
3. Save and select **Restart**. Open a new local chat, use `/mcp` to find the server, and [make the first two calls](#check-from-chatgpt). If your surface offers **Plugins** for hosted connections, follow the web instructions below. [Desktop settings](https://learn.chatgpt.com/docs/extend/mcp?surface=app)

## ChatGPT web with a private tunnel

The workspace needs permission to create a private custom MCP connection. Ask the workspace administrator for a tunnel associated with the intended ChatGPT workspace and a restricted runtime key with **Tunnels Read + Use**. For a trial, limit the connection to one operator and give the Windows host a read-only SCOM account. Calls through a shared Cookdown SCOM MCP process use that process’s SCOM identity. [Workspace permissions](https://help.openai.com/en/articles/12584461-connecting-custom-mcp-servers-in-chatgpt) · [Secure MCP Tunnel](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels)

1. On the Windows host, install the official Windows `tunnel-client` and make it available in PowerShell. Supply the assigned tunnel ID as `CONTROL_PLANE_TUNNEL_ID` and load the runtime key as `CONTROL_PLANE_API_KEY` using your organisation’s secret manager. Keep the key out of the profile, command history and chat. [Official downloads](https://github.com/openai/tunnel-client/releases/latest)
2. Open PowerShell 7 in the extracted Cookdown SCOM MCP folder. Supply the management server and SDK folder. The example below uses the **saved account** configured above and quotes the executable path so installation folders can contain spaces. Substitute your SDK path and server. For **Integrated** sign-in, replace the credential-target assignment with `Remove-Item Env:SCOM_CREDENTIAL_TARGET -ErrorAction SilentlyContinue` before starting the tunnel.

   ```powershell
   $env:SCOM_Scom__ManagementServer = 'scom01.example.org'
   $env:SCOM_SDK_PATH = 'C:\SCOM\SDK Binaries'
   $env:SCOM_CREDENTIAL_TARGET = 'cookdown-chatgpt'
   $exePath = (Resolve-Path '.\cookdown-scom-mcp.exe').Path
   $command = '"{0}"' -f $exePath.Replace('\', '/')
   tunnel-client init --profile cookdown-chatgpt --sample sample_mcp_stdio_local --tunnel-id $env:CONTROL_PLANE_TUNNEL_ID --mcp-command $command
   tunnel-client doctor --profile cookdown-chatgpt --explain
   tunnel-client run --profile cookdown-chatgpt
   ```

3. Keep the tunnel client running. In ChatGPT, open **Plugins → + → Add custom MCP server**, choose **Tunnel**, select the assigned tunnel, complete the workspace’s authentication step, and review the discovered tools. Install the private connection for the test operator. [Connect and test in ChatGPT](https://help.openai.com/en/articles/12584461-connecting-custom-mcp-servers-in-chatgpt)
4. In a new chat, select the plugin with `@`. If the tunnel is absent, ask the administrator to verify the workspace association and your tunnel permissions. If discovery succeeds but SCOM cannot connect, check the SDK, network access and Windows identity on the tunnel machine. [SCOM troubleshooting](Troubleshooting.md)

## Check from ChatGPT

> Call `scom_test_connection` once. Which management server, group and account does SCOM report?

Expect `isConnected` to be true. Compare `managementServer`, `managementGroup` and `identity` with the values your SCOM administrator expects. Then ask, “Show me the five newest alerts raised in the past 24 hours.” An empty list is valid. [Connection tool](Test-Connection.md) · [Recent alerts](List-Recent-Alerts.md)

## Disconnect

Remove the local entry in desktop MCP settings, or disconnect the private plugin and stop the dedicated tunnel process with Ctrl+C. Retire a dedicated hosted tunnel and runtime key through the workspace administrator when the trial ends. If this guide created the saved account, remove it from the same Windows user’s vault after all clients using it have disconnected.

```powershell
.\Install-CookdownScomMcp.ps1 -Remove -Client None -CredentialTarget cookdown-chatgpt
```

## Verification

On 29 November 2026, the official Windows OpenAI tunnel client v0.0.21 launched the packaged Cookdown SCOM MCP 0.1.0 executable in its local test mode. Through the tunnel, tool discovery succeeded, the reported management server, group and identity matched the Fast Lab fixture, and the recent-alert query returned five rows in newest-first order. The test used a saved Windows credential and a loopback connection. Hosted ChatGPT plugin discovery and a call from the desktop chat UI still need a check on those surfaces. [OpenAI’s local tunnel test mode](https://github.com/openai/tunnel-client/blob/v0.0.21/docs/development.md#mcp-tunnel-proxy-test-patterns)
