# Install from the ZIP bundle

Download `cookdown-scom-mcp.zip` and `SHA256SUMS.txt` from the same release, or use the verified ZIP supplied by your administrator. The machine running the Cookdown SCOM MCP host needs 64-bit Windows, .NET Framework 4.8, network access to the management server and the Microsoft SCOM SDK. Install the Operations Manager console or obtain its `SDK Binaries` folder separately. [Downloads](https://github.com/cookdown/SCOM-MCP/releases/latest)

1. Compare the supplied hash with `Get-FileHash .\cookdown-scom-mcp.zip -Algorithm SHA256`. Run `Unblock-File .\cookdown-scom-mcp.zip`, then extract the archive to a permanent location such as `%LOCALAPPDATA%\Programs`.
2. Open PowerShell as the Windows user who will run the host, in the extracted folder containing `cookdown-scom-mcp.exe`. Choose your registration from the [client guides](Getting-Started.md#choose-your-client). The installer accepts `-Client Code` for Claude Code, `-Client Desktop` for Claude Desktop, and `-Client None` for clients you register yourself.
3. Choose **Integrated** (default) to use your Windows identity or **Saved account** to store a separate `DOMAIN\user` in your Windows Credential Manager. Selecting Integrated deletes any existing credential under the selected target.
4. Enter the management server, select the SDK location and review the connection check. Restart Claude Desktop if you use it, then [verify the group and account in your client](Getting-Started.md#check-your-connection).

By default setup registers the read-only mode with warehouse history available. Use `-DisableDataWarehouse` or `-EnableWrites` when registering a client. This example configures Claude Code with recent SDK performance and without SQL warehouse access.

```powershell
.\Install-CookdownScomMcp.ps1 -Client Code -DisableDataWarehouse
```

When registering the executable manually, add `--disable-data-warehouse` or `--enable-writes` to the client's command arguments. The two switches are independent. [Host options](Getting-Started.md#choose-host-options)

To uninstall, follow the removal steps for your client. For either Claude client, the installer can remove its registration and selected credential together. For a manually registered client, its guide explains how to remove the registration and any dedicated credential. Before deleting the host folder or a shared credential, check whether your other clients still use it. [Setup options](https://github.com/cookdown/SCOM-MCP/blob/main/tools/setup/README.md) · [Troubleshooting](Troubleshooting.md)
