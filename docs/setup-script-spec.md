# Setup script specification

Design brief for [credential lookup](../specs/025-credential-manager-connection/spec.md) and [per-user setup](../specs/026-setup-script/spec.md). The [setup instructions](../tools/setup/README.md) describe the shipped sign-in choices, parameters and registration behavior.

`tools/setup/Install-CookdownScomMcp.ps1` is an interactive PowerShell script that sets up one Windows user to run the server. It does four things in order:

1. Selects integrated authentication or saves the supplied SCOM account to Windows Credential Manager.
2. Finds the SCOM SDK, using a Windows folder browser when it can't find it automatically.
3. Writes the server's configuration and registers the server with the user's MCP client.
4. Proves the setup by running `scom_test_connection` through the server.

The password is never stored on disk in plain text, never shown on screen, and never passed on a command line. The script depends on one host change, described under [Host change](#host-change-this-depends-on): the server reads the credential from Credential Manager. `SCOM_USERNAME` and `SCOM_PASSWORD` stay as a test-only path.

## Who runs it and where

- A person runs it at a desktop session, signed in as the Windows account that the MCP client will run under. Credential Manager is per user, so a credential saved by any other account is invisible to the server.
- It runs on Windows PowerShell 5.1, which every machine that can run the .NET Framework 4.8 host already has. It also runs on PowerShell 7 when the session is STA, which the folder browser needs. If the session is not STA, the script relaunches itself with `-STA`.
- It does not need elevation. It writes only to the user's credential vault, the user's MCP client configuration and the folder that holds the server exe. If that folder is under Program Files, writing `appsettings.json` there does need elevation; see [Design questions](#questions-considered-during-design).
- It ships beside `cookdown-scom-mcp.exe` and defaults `-ExePath` to the exe in its own folder. A copy downloaded from the internet carries a zone identifier, so the run instructions say `Unblock-File` first, or use `powershell -ExecutionPolicy Bypass -File …`.

## Steps

### 0. Preflight

- Print the current account (`DOMAIN\user`) and confirm: "The SCOM credential will be saved for this Windows account. Your MCP client must run as this account."
- Check that `cookdown-scom-mcp.exe` exists at `-ExePath`, and that .NET Framework 4.8 is installed: registry `HKLM\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full`, `Release` ≥ 528040.
- Read any existing `appsettings.json` beside the exe, any existing Credential Manager entry and any existing MCP client entry. Offer their values as defaults, so a second run is a quick review.

### 1. Management server

- Prompt for the management server, defaulting to the current `Scom:ManagementServer` value.
- Resolve the name, then test TCP 5724, the SDK Data Access Service port, with a 5-second timeout. A failure is a warning with the option to continue, not a stop: the person may be setting up before the network path is open.

### 2. Credential

Ask which identity the server should use:

- **A SCOM account** (default): the credential is saved to Credential Manager.
- **My Windows sign-in**: nothing is saved. The server connects as the account the MCP client runs under. If an entry exists under the target name, offer to delete it; otherwise the host would keep using it.

For a SCOM account:

1. Prompt with `Get-Credential`, with the message "Account for SCOM management server <server> (DOMAIN\user)". Prefill the username from any existing entry.
2. Require `DOMAIN\user` form, which is what the host accepts today. On any other form, including `user@domain`, explain and prompt again. Cancel exits without changes.
3. If an entry already exists, show its username, not its password, and ask before replacing it.
4. Save the entry as a generic credential with `CredWrite` (advapi32, declared through `Add-Type`):
   - `Type` = `CRED_TYPE_GENERIC` (1); `Persist` = `CRED_PERSIST_LOCAL_MACHINE` (2), so it survives sign-out and does not roam.
   - `TargetName` = `-CredentialTarget`, default `cookdown-scom-mcp`.
   - `UserName` = `DOMAIN\user`; `Comment` = "Cookdown SCOM MCP: <server>".
   - Blob = the password as UTF-16 with no terminator. Unpack the `SecureString` with `Marshal.SecureStringToGlobalAllocUnicode`, pass that pointer as `CredentialBlob`, and call `ZeroFreeGlobalAllocUnicode` in a `finally`. `CredentialBlobSize` = `Length × 2`.
5. On a `CredWrite` failure, report the Win32 error and stop. Don't fall back to another store.

The script never converts the password to a managed `string`. It doesn't write it to any file, transcript or log, or pass it to `cmdkey`, an environment variable or a child process.

### 3. SDK location

1. Detect candidates in the host's own order (`src/CookdownCommunity.Scom.Mcp.Host/Sdk/ScomSdkResolver.cs`):
   - the existing `SCOM_SDK_PATH`;
   - the exe folder;
   - each `…\Operations Manager\Server\SDK Binaries`, then `…\Console\SDK Binaries`, under `Microsoft System Center` and each `*System Center 20*` root, newest first, in Program Files and Program Files (x86).
2. Note whether the GAC already holds the SDK (`%WINDIR%\Microsoft.NET\assembly\GAC_MSIL\Microsoft.EnterpriseManagement.Core`). That is true where the operations console is installed. If it does, say so and make the path optional, because the host resolves from the GAC first.
3. Show the first valid candidate with its `Microsoft.EnterpriseManagement.Core.dll` file version, and offer **Use this folder**, **Browse…** or (when the GAC has it) **Skip**.
4. **Browse** opens `System.Windows.Forms.FolderBrowserDialog`:
   - Description: "Select the SCOM 'SDK Binaries' folder (copied from your management server or installed with the console)".
   - `SelectedPath` starts at the detected candidate, or at Program Files; `ShowNewFolderButton` = false.
   - Show it with a hidden, topmost owner form so it doesn't open behind the console window.
   - Cancel returns to the choice in step 3.
5. Check the chosen folder:
   - **Missing files:** it must contain `Microsoft.EnterpriseManagement.Core.dll`, `.OperationsManager.dll` and `.Runtime.dll`. Name any that are missing and ask again.
   - **32-bit copy:** read each DLL's architecture with `[Reflection.AssemblyName]::GetAssemblyName`, which doesn't load the assembly. Reject `X86`, because the host is x64 and skips 32-bit copies.
   - **Blocked files:** if any DLL has a `Zone.Identifier` stream, which happens with copies from a share or a download, offer `Unblock-File`. The host can't load blocked copies.
   - Show the Core file version so the person can compare it with the management server's.
6. With no desktop session (Server Core) or when `-SdkPath` is given, skip the dialog and apply the same checks to the typed or given path.

### 4. Configure

Before changing any file, copy it to `<name>.bak-<yyyyMMdd-HHmmss>`. Merge into existing JSON rather than replacing it, and keep every key and server entry the script doesn't own. On Windows PowerShell 5.1, call `ConvertTo-Json` with `-Depth 10`: the default depth of 2 silently flattens nested settings.

- **`appsettings.json`** beside the exe: set `Scom:ManagementServer`.
- **MCP client registration**, one entry named `cookdown-scom-mcp`:
  - `command`: the absolute exe path.
  - `env`: `SCOM_SDK_PATH`, when a path was chosen, and `SCOM_CREDENTIAL_TARGET`, when the target name isn't the default.
  - If an existing entry carries `SCOM_USERNAME` or `SCOM_PASSWORD`, remove them and say so, since they would override Credential Manager (see [Host change](#host-change-this-depends-on)).
  - Never write a password, even an encrypted one.
- **Claude Desktop:** `%APPDATA%\Claude\claude_desktop_config.json`, or the packaged-app copy under `%LOCALAPPDATA%\Packages\Claude_*\LocalCache\Roaming\Claude\`. Update every copy found.
- **Claude Code:** when `claude` is on PATH, run `claude mcp remove --scope user cookdown-scom-mcp` and then `claude mcp add --scope user --transport stdio cookdown-scom-mcp -e SCOM_SDK_PATH=<path> -- "<exe>"`.
- `SCOM_SDK_PATH` lives in the client entry, not in a machine or user environment variable. It then reaches only this server, and it takes effect without signing out.

### 5. Connection check

Unless `-SkipCheck` is given:

1. Start the exe with the same environment the client entry sets.
2. Over stdio, send `initialize`, then `notifications/initialized`, then `tools/call` for `scom_test_connection`. Wait up to 60 s.
3. Capture stderr as well. The host's `loaded the SCOM SDK (version …) from …` line confirms which SDK it bound.
4. On success, show the management group name the tool returns.
5. On failure, show the tool's error:
   - For an authentication failure, offer to re-enter the credential (back to step 2).
   - For a missing SDK, go back to step 3.
   - For anything else, keep the configuration and print what to check.
6. Always stop the process, including after a timeout.

### 6. Summary

Print the following, and never the password:

- the Windows account set up;
- the credential source (Credential Manager target with its stored username, or Windows sign-in);
- the management server;
- the SDK folder and version;
- each client configured;
- each backup made;
- the check result.

End with "Restart Claude Desktop to pick up the change" when Desktop was configured.

## Parameters

| Parameter | Purpose |
|---|---|
| `-ExePath` | Server exe; defaults to the one beside the script. |
| `-ManagementServer` | Skips the server prompt. |
| `-Credential <PSCredential>` | Skips `Get-Credential`, for unattended runs; uses the same `CredWrite` path. |
| `-UseWindowsIdentity` | Saves no credential. |
| `-CredentialTarget` | Credential Manager target name; default `cookdown-scom-mcp`. |
| `-SdkPath` | Skips detection and the dialog; the folder checks still apply. |
| `-Client Desktop,Code,None` | Which clients to register; default: every client detected. |
| `-SkipCheck` | Skips step 5. |
| `-Remove` | Deletes the credential entry and the client registrations, with confirmation. Leaves `appsettings.json` and other servers alone. |

The script declares `SupportsShouldProcess`, so `-WhatIf` lists every change without making it. Running it again is safe: every step replaces its own earlier result.

## Host change this depends on

This is a small story of its own and must land before the script's check can pass with a saved credential. Credential Manager is the path for real MCP sessions. The environment variables stay, unchanged, for the test harness.

- **Where the credential comes from**, decided once at connect time in `AuthorisedScomConnection.Validate`:
  1. `SCOM_USERNAME` and `SCOM_PASSWORD`, when set. This is the test path, with today's checks unchanged. The lab launchers, the WinRM launcher and the `.claude/scom-*.json` profiles keep working as they are.
  2. Otherwise, the Credential Manager entry named by `SCOM_CREDENTIAL_TARGET`, or `cookdown-scom-mcp` when that is unset.
  3. Otherwise, the host's Windows identity.
- **An explicit target must exist.** When `SCOM_CREDENTIAL_TARGET` is set, no environment credentials are set and the entry is missing, fail with an error that names the target. Fall back to the Windows identity only when no target is set and the default entry is absent; a silent identity switch is worse than an error.
- **Read without a managed string.** Call `CredRead` (advapi32) with `CRED_TYPE_GENERIC`. Copy the blob into a `SecureString` one UTF-16 code unit at a time from the unmanaged pointer (`Marshal.ReadInt16`), make it read-only, then `CredFree`. Apply the same `DOMAIN\user` check to the stored username.
- **Say which source was used.** Write one stderr line at connect, e.g. `cookdown-scom-mcp: SCOM credential from Credential Manager entry 'cookdown-scom-mcp'`, `… from environment variables` or `… from this Windows account`, alongside the existing SDK line. Name the target and the source in errors, never a username or password. Report an empty blob as an error.
- **Action preview binding.** `ExecuteActionTools` binds preview tokens to `Environment.GetEnvironmentVariable("SCOM_USERNAME")` (`src/CookdownCommunity.Scom.Mcp.Host/Tools/ExecuteActionTools.cs:72`). That would become empty for everyone. Bind to the resolved credential's username instead, or to the Windows account when none is saved, so a token from one identity can't confirm an action under another.
- Update the doc comments on `ScomConnectionOptions` and `ManagementGroupConnection`, and the README's credential section.

## Dev and lab machines

- **Testing is unchanged.** The test harness, the WinRM launcher, the fixture scripts and the `.claude/scom-*.json` profiles keep passing `SCOM_USERNAME` and `SCOM_PASSWORD`, and the host keeps honouring them.
- **Interactive MCP sessions on a dev machine use Credential Manager.** Set them up with the script, or save the account with `cmdkey /generic:cookdown-scom-mcp /user:DOMAIN\user /pass`. Leaving `/pass` without a value makes cmdkey prompt, so the password stays off the command line.
- **Environment credentials win.** A shell or Claude profile that still exports `SCOM_USERNAME` and `SCOM_PASSWORD` overrides the saved entry for every host it launches. The stderr source line shows which one was used.

## Acceptance checks

1. **Fresh user:**
   - On a fresh user, run the script, enter a SCOM account and browse to a copied `SDK Binaries` folder. Then restart Claude Desktop: `scom_test_connection` succeeds from the client.
   - `cmdkey /list` shows the target.
   - No file under `%APPDATA%`, `%LOCALAPPDATA%\Packages\Claude_*`, the exe folder or `%APPDATA%\Microsoft\Windows\PowerShell\PSReadLine\ConsoleHost_history.txt` contains the password.
2. **Different account:** running again with a different account replaces the entry. The client config still holds exactly one `cookdown-scom-mcp` entry.
3. **Bad SDK folders:**
   - A folder without `Microsoft.EnterpriseManagement.Runtime.dll` is rejected by name.
   - A 32-bit copy is rejected.
   - A copy with zone identifiers is offered `Unblock-File`, and loads after it.
4. **Wrong password:** step 5 fails with SCOM's authentication error and offers to re-enter. A corrected entry then passes.
5. **Existing config:** a `claude_desktop_config.json` that already holds other servers keeps them unchanged, and a backup exists.
6. **Remove:** `-Remove` deletes the entry and the registrations, and leaves other servers and `appsettings.json` in place.
7. **Unattended:** `-ManagementServer … -Credential $c -SdkPath … -Client None` completes with no dialog or prompt.
8. **Host credential sources:**
   - With `SCOM_USERNAME` and `SCOM_PASSWORD` set, the host uses them even when an entry exists, and the existing lab harness runs pass unchanged.
   - With only the default entry saved, the host connects as its account and logs the source on stderr.
   - With no entry and no target set, it connects as the Windows identity.
   - With `SCOM_CREDENTIAL_TARGET` naming a missing entry, it fails, naming the target.
   - An action preview issued under one identity cannot be confirmed under another.

## Questions considered during design

- **Clients.** Register with Claude Desktop and Claude Code as proposed, or only print a configuration snippet for the person to paste.
- **Install location.** If the exe sits under Program Files, `appsettings.json` there needs elevation. Either require the exe in a user-writable folder, or move the management server into the client entry's `env` (`SCOM_Scom__ManagementServer`) and skip `appsettings.json` entirely.
- **Connection check.** Drive MCP over stdio from PowerShell, as proposed, which tests exactly what the client will run; or add a host `--check` flag, which is simpler for the script but adds a second entry path to the host.
- **Several management groups.** One target name and one client entry per group (`-CredentialTarget`, plus a server-name suffix), or out of scope for now.
- **Packaging.** No release package exists yet. Decide whether the script ships in `tools/setup/` in the repo, in a zip beside the exe, or both.
