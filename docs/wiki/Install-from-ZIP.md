# Install from the ZIP bundle

Use the versioned ZIP supplied by your administrator. The machine running the Cookdown host needs 64-bit Windows, .NET Framework 4.8, network access to the management server and the Microsoft SCOM SDK. Install the Operations Manager console or obtain its `SDK Binaries` folder separately.

1. Replace `<version>` with the archive version. If you received a SHA-256 hash, compare it with `Get-FileHash .\cookdown-scom-mcp-<version>.zip -Algorithm SHA256`. Run `Unblock-File .\cookdown-scom-mcp-<version>.zip`, then extract the archive to a permanent location such as `%LOCALAPPDATA%\Programs`.
2. Open PowerShell as the Windows user who will run the host, in the extracted folder containing `cookdown-scom-mcp.exe`. Choose your registration from the [client guides](Getting-Started.md#choose-your-client). The installer accepts `-Client Code` for Claude Code, `-Client Desktop` for Claude Desktop, and `-Client None` for clients you register yourself.
3. Choose **Integrated** (default) to use your Windows identity or **Saved account** to store a separate `DOMAIN\user` in your Windows Credential Manager. Selecting Integrated deletes any existing credential under the selected target.
4. Enter the management server, select the SDK location and review the connection check. Restart Claude Desktop if you use it, then [verify the group and account in your client](Getting-Started.md#check-your-connection).

To uninstall, follow the removal steps for your client. For either Claude client, the installer can remove its registration and selected credential together. For a manually registered client, its guide explains how to remove the registration and any dedicated credential. Before deleting the host folder or a shared credential, check whether your other clients still use it. [Setup options](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/tools/setup/README.md) · [Troubleshooting](Troubleshooting.md)
