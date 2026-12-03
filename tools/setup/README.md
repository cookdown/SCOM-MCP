# Setup script

Run `Install-CookdownScomMcp.ps1` as the Windows user who runs your MCP client. It finds the SCOM SDK, registers the host with the Claude clients it detects, and runs `scom_test_connection`. Setup needs no elevation.

## From a package

1. Compare the ZIP's SHA-256 with the supplied hash using `Get-FileHash`. Unblock the downloaded ZIP with `Unblock-File` before extracting it.
2. Extract it to a permanent folder, such as `%LOCALAPPDATA%\Programs`. The client registration stores the executable's path. Each machine needs .NET Framework 4.8 and the Microsoft SCOM SDK, available from the Operations Manager console or a separate `SDK Binaries` folder.
3. Open PowerShell in the extracted folder containing the executable and run the setup script.

```powershell
.\Install-CookdownScomMcp.ps1
```

From a source checkout, build the host in Release and run `.\tools\setup\Install-CookdownScomMcp.ps1` from the repository root.

## Sign in and verify

- **Integrated** (default) uses the Windows identity of the host process and deletes any existing credential under the selected target.
- **Saved account** stores the `DOMAIN\user` you enter in your Windows Credential Manager. The default target is `cookdown-scom-mcp`.
- **Cancel** exits setup.

Enter the management server and choose the SDK location. Check that the connection reports the intended group and identity. Restart Claude Desktop to load the registration. If the connection check fails, correct the settings and rerun setup. Registration and credential changes have already been applied.

If setup detects `SCOM_USERNAME` or `SCOM_PASSWORD`, check the location it reports. These variables take precedence over both sign-in choices. Keep passwords out of client configuration files.

The sign-in choice applies to the SDK. Integrated SQL warehouse reads use the launching Windows
account. [Host configuration and SQL permissions](../../docs/configuration.md)

## Script options

This example configures Claude Code with integrated authentication and supplies every required input for unattended setup.

```powershell
.\Install-CookdownScomMcp.ps1 -ManagementServer scom01.contoso.com -UseWindowsIdentity -SdkPath 'C:\SCOM\SDK Binaries' -Client Code
```

For a separate SCOM account, pass a `PSCredential` with `-Credential`. Use `-WhatIf` to preview changes or `Get-Help .\Install-CookdownScomMcp.ps1 -Full` for all options.

The default registration provides SDK and SQL reads. Add `-DisableDataWarehouse` to prevent
warehouse discovery and SQL calls. Add `-EnableWrites` to expose alert updates and supported
action execution under the SCOM account's permissions. Both switches can be used together.
Rerun setup with the chosen switches and restart the client to update the tool catalogue.

For `-Client None`, configure the executable in your client and pass the corresponding
`--disable-data-warehouse` or `--enable-writes` launch arguments there.
[Manual registration](https://github.com/cookdown/SCOM-MCP/wiki/Getting-Started#register-the-host-manually)

## Remove or move the host

Run the following before deleting the installation. If you used a custom `-Name` or `-CredentialTarget`, pass the same values.

```powershell
.\Install-CookdownScomMcp.ps1 -Remove
```

This deletes the selected credential and client registrations. Setup backs up an existing Claude Desktop configuration before editing it. To move the host, run setup again from the new permanent location.
