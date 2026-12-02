# Getting started with Claude Code on Windows

Use Claude Code from a native Windows terminal on the machine that can reach your SCOM management server. Cookdown SCOM MCP’s installer registers the local executable with Claude Code for your Windows user.

## Register Cookdown SCOM MCP

1. Check that `claude --version` runs and that you can start a Claude Code session. Install the Microsoft SCOM SDK on this machine. Follow the shared instructions to extract the administrator’s ZIP to a permanent folder or build the host in Release. [Install from ZIP](Install-from-ZIP.md) · [Build from source](Getting-Started.md#build-from-source)
2. Open PowerShell as the Windows user who runs Claude Code. From the extracted folder containing `cookdown-scom-mcp.exe`, run the command below. From a source checkout, run `.\tools\setup\Install-CookdownScomMcp.ps1 -Client Code` at the repository root.

   ```powershell
   .\Install-CookdownScomMcp.ps1 -Client Code
   ```

3. Supply the management server and SDK folder. Choose **Integrated** to use your Windows identity, or **Saved account** to enter a SCOM account in Windows Credential Manager. Integrated removes the saved entry at the selected target. Check the management group and account printed by setup. If several clients share the default credential target, changing it affects each of them. The installer accepts `-DisableDataWarehouse` and `-EnableWrites` to change the default mode. [Credential and setup options](https://github.com/cookdown/SCOM-MCP/blob/main/tools/setup/README.md)
4. Run `claude mcp get cookdown-scom-mcp` and look for **Connected**. Start a fresh `claude` session and enter `/mcp` to inspect the server. If you set a custom `-Name`, use it in the command.

## Check which account SCOM sees

> Use Cookdown SCOM MCP’s `scom_test_connection`. Report the management server, management group and account SCOM sees.

Look for `isConnected: true` and compare `managementServer`, `managementGroup` and `identity` with the environment you intended to use. Then ask for a small, read-only result.

> Use `scom_list_recent_alerts` with a limit of 5. How many alerts visible to my account were raised in the past 24 hours, up to that limit?

An empty list is a valid result. If `truncated` is true, more rows matched. For an error, check the reported SCOM identity, management server and SDK path. Claude account usage limits can also stop a chat before it calls a connected tool. [Connection results](Test-Connection.md) · [Troubleshooting](Troubleshooting.md) · [Claude Code MCP help](https://code.claude.com/docs/en/mcp)

## Remove the registration

In the installation folder, run `.\Install-CookdownScomMcp.ps1 -Remove -Client Code`. Pass the original `-Name` and `-CredentialTarget` values if you set them. Removal also deletes the selected saved credential. If another client needs that credential, remove just the Claude Code registration with `claude mcp remove --scope user cookdown-scom-mcp`.

## Verification

On 28 November 2026, Claude Code 2.1.332 called `scom_test_connection` through a registration produced by the extracted ZIP. SCOM returned the expected management group and saved account. On 29 November the same CLI reported **Connected** for a fresh Cookdown SCOM MCP 0.1.0 installation. A separate MCP check using that entry returned both the expected identity and five recent alerts. A Claude usage limit interrupted that day’s chat before its first tool call. [Package test](https://github.com/squaredup/cookdown-mcp-for-scom/blob/f60e901ea2527e186280296404f008771804de09/specs/027-package-script/tests/test-package-happy.ps1)
