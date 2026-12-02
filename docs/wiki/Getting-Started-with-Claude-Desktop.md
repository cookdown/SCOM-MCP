# Getting started with Claude Desktop on Windows

Claude Desktop can launch Cookdown SCOM MCP on the Windows machine where you use the desktop app. The server connects to the management server using that machine’s SCOM SDK. You can use your Windows sign-in or a separate SCOM account.

## Install the MCPB extension

1. Get the signed `cookdown-scom-mcp.mcpb` and its checksum from your administrator. Make sure the Windows machine has the SCOM SDK. [Downloads and checksums](https://github.com/cookdown/SCOM-MCP/blob/main/docs/releasing.md#getting-the-v1-packages)
2. Open the bundle and set the management server. Set the SDK folder if needed. **Disable SQL warehouse history** and **Enable SCOM write operations** are independent options. [Host options](Getting-Started.md#choose-host-options)
3. Restart Desktop and verify the intended group and account in a new chat. [Make your first call from Desktop](#make-your-first-call-from-desktop)

## Register from the ZIP

1. Install and open Claude Desktop once under your usual Windows account. Install the SCOM SDK locally, then extract the Cookdown SCOM MCP ZIP to a permanent folder or build the host in Release. [Install from ZIP](Install-from-ZIP.md) · [Build from source](Getting-Started.md#build-from-source)
2. Open PowerShell under the same Windows account. In the extracted folder containing `cookdown-scom-mcp.exe`, run the command below. From a source checkout, run `.\tools\setup\Install-CookdownScomMcp.ps1 -Client Desktop` at the repository root.

   ```powershell
   .\Install-CookdownScomMcp.ps1 -Client Desktop
   ```

3. Supply the management server and SDK folder. Choose **Integrated** for your Windows identity or **Saved account** to store a separate SCOM account in Windows Credential Manager. Integrated removes any saved entry for the selected target. Check the group and identity in the setup summary. Setup backs up the existing Desktop configuration before adding Cookdown SCOM MCP. [Setup options](https://github.com/cookdown/SCOM-MCP/blob/main/tools/setup/README.md)
4. Fully quit Claude Desktop, including its Windows notification-area icon if it is still running. Reopen it, choose **Claude** if the sidebar is in Code mode, and start a new chat. Open **+ → Plugins** in the composer and look for `cookdown-scom-mcp`. Some versions label this menu **Connectors**. To check the local server status and logs, open **Settings → Desktop app → Extensions → Manage** and find **Local MCP servers**. Older versions show this under **Settings → Developer → This computer**. [Claude Desktop local MCP help](https://support.claude.com/en/articles/10949351-getting-started-with-local-mcp-servers-on-claude-desktop)

## Make your first call from Desktop

> Use Cookdown SCOM MCP’s `scom_test_connection`. Which management server, group, and SCOM identity do you see?

Open the tool result and check `isConnected: true` and the expected `managementServer`, `managementGroup` and `identity`. Setup already checks the host from PowerShell. This call confirms that Desktop has loaded the intended registration. Then try a read-only question.

> Use `scom_list_recent_alerts` with a limit of 5. Show me up to five alerts raised in the past 24 hours.

An empty list means the account saw no alerts raised during that window. If Cookdown SCOM MCP is missing, check that you fully restarted Desktop and that the executable is still in its registered folder. If it appears but the connection fails, check the SDK location and credential source. [Connection results](Test-Connection.md) · [Troubleshooting](Troubleshooting.md)

## Remove the registration

From the installation folder, run `.\Install-CookdownScomMcp.ps1 -Remove -Client Desktop` and restart Desktop. If you set `-Name` or `-CredentialTarget`, pass the original values. Removal also deletes the selected credential, which can affect other clients sharing that target.

## Historical ZIP verification

On 29 November 2026, the Cookdown SCOM MCP 0.1.0 ZIP installer registered the executable for Claude Desktop 6.28899.6.0 on Windows and connected using a saved SCOM account. A separate MCP check using that new registration discovered 22 tools, confirmed the management group and identity, and returned five recent alerts.

In the running Desktop app, **+ → Plugins** showed an existing Cookdown SCOM MCP registration for the same lab. A fresh chat reached the Claude usage limit shared with Claude Code before making either requested tool call. An in-chat read from the newly installed registration after restarting Desktop still needs verification.

The same ZIP passed its checksum check on a second Windows machine with the SCOM SDK. That machine lacked Claude Desktop, and its remote PowerShell session could not access Windows Credential Manager. The remaining integrated sign-in check needs a Windows desktop session with Claude Desktop installed. [Setup verification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/f60e901ea2527e186280296404f008771804de09/specs/026-setup-script/proof.md)
