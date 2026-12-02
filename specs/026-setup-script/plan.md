# Implementation Plan — 026 · Setup script

[Specification](spec.md) · [Rerun instructions](proof.md)

## Approach

No `src/` change. The story adds one script, its README, the tests and the docs.

**`tools/setup/Install-CookdownScomMcp.ps1`** is a single file that runs on Windows PowerShell 5.1 and PowerShell 7. That rules out 7-only syntax: no `??` or `?:`, no `-AsHashtable`, and no `ConvertFrom-Json -Depth`. It uses `[CmdletBinding(SupportsShouldProcess)]` and these parameters:

- `-ManagementServer`
- `-Credential [PSCredential]` or `-UseWindowsIdentity`
- `-SdkPath`
- `-ExePath`
- `-Client Desktop,Code,None`
- `-Name`, default `cookdown-scom-mcp`
- `-CredentialTarget`, default `cookdown-scom-mcp`
- `-SkipCheck`
- `-Remove`

The run is **unattended** when `-ManagementServer`, a credential choice, `-SdkPath` and `-Client` are all supplied, or when the session has no desktop. Unattended runs never prompt and stop on the first failed check. They do the following, in order:

1. **Collect, then validate (FR-001, FR-002).**
   - Print `[Security.Principal.WindowsIdentity]::GetCurrent().Name` as the vault owner, and confirm it in interactive runs.
   - Resolve `-ExePath`.
   - The credential comes from `Get-Credential` or `-Credential`, and the username must match `^[^\\]+\\[^\\]+$`.
   - The SDK folder (FR-004):
     - Find candidates in `ScomSdkResolver`'s order: `SCOM_SDK_PATH`, the exe folder, then `SDK Binaries` under the server and console installs. Note a GAC install.
     - Interactively, offer **Browse…** with `FolderBrowserDialog` (`System.Windows.Forms`), owned by the console window and starting at the candidate. If `[Threading.Thread]::CurrentThread.ApartmentState` isn't STA, the script relaunches itself with `-STA` and the same bound parameters.
     - The folder must contain the three assemblies.
     - None of the three may be an `X86` build, read from the PE machine type and the CLI `32BITREQUIRED` flag (see the reconciliation above).
     - `Get-Item -Stream Zone.Identifier` must find nothing on any of the three. Interactively, offer `Unblock-File`; unattended, the error names the file.
     - Read `Core`'s `FileVersionInfo.FileVersion`.
   - Find the clients: `Code` when `Get-Command claude -CommandType Application` resolves; `Desktop` when `%APPDATA%\Claude` or `%LOCALAPPDATA%\Packages\Claude_*\LocalCache\Roaming\Claude` exists.
   - Nothing has been written at this point.
2. **Save the credential (FR-003).**
   - An `Add-Type` C# helper (C# 5, which compiles on 5.1) declares `CredWriteW`, `CredReadW`, `CredDeleteW` and `CredFree`, using the declarations tested in story 025.
   - `Write(target, userName, SecureString)` calls `Marshal.SecureStringToGlobalAllocUnicode` and passes that pointer as the blob, with a size of `Length * 2` bytes: UTF-16LE with no terminator. It then calls `ZeroFreeGlobalAllocUnicode` in `finally`.
   - The entry is `CRED_TYPE_GENERIC` and `CRED_PERSIST_LOCAL_MACHINE`.
   - An existing entry (`CredRead` succeeds) is replaced after confirmation, or without one in an unattended run.
   - `-UseWindowsIdentity` deletes the target instead, treating 1168 as nothing to delete.
3. **Register (FR-005).** The entry is `{ "type": "stdio", "command": "<abs exe>", "args": [], "env": { … } }`:
   - `env` holds `SCOM_Scom__ManagementServer`, `SCOM_SDK_PATH` when a folder was chosen, and `SCOM_CREDENTIAL_TARGET` when the target isn't the default.
   - **Code.** Run `claude mcp remove --scope user <name>`, where not found is fine. Then run `claude mcp add --scope user --transport stdio <name>`, with `-e KEY=value` for each `env` value and `-- <exe>` (see the reconciliation above). A non-zero exit stops the run.
   - **Desktop.** For each `claude_desktop_config.json` found:
     - copy it to `…json.<yyyyMMdd-HHmmss>.bak`;
     - `ConvertFrom-Json`, then set `mcpServers.<name>`, keeping other keys and servers;
     - write it with `ConvertTo-Json -Depth 100` through `[IO.File]::WriteAllText` with `UTF8Encoding($false)`. Windows PowerShell's `-Encoding UTF8` would add a BOM, and Desktop's parser may reject one.

     If no file exists but the folder does, create one holding only `mcpServers`.
   - A replaced entry is rebuilt from scratch, so `SCOM_USERNAME` and `SCOM_PASSWORD` can't survive.
4. **Check (FR-006).** Unless `-SkipCheck`:
   - Start the exe with `ProcessStartInfo` and redirected stdio.
   - Its environment is the current one, without `SCOM_USERNAME`, `SCOM_PASSWORD` and `SCOM_CREDENTIAL_TARGET`, plus the entry's `env`.
   - Send `initialize` (id 1), `notifications/initialized` and `tools/call scom_test_connection` (id 2) as JSON lines.
   - Read stdout lines until id 2 arrives, with a 60-second deadline. Collect stderr asynchronously, then kill the process in `finally`.
   - Parse `structuredContent`, or the first text block's JSON.
   - Pass needs both `isConnected: true` and the expected stderr source line.
   - On failure:
     - unattended, exit 1 with the tool's `error`;
     - interactively, offer to re-enter the credential when the error looks like an authentication refusal (SCOM's "does not have sufficient permission" or a logon failure), or to choose another folder when the SDK wasn't found.
5. **Summary and removal (FR-007).**
   - The summary names: the account, the source and target, the server, the SDK folder and version (or GAC), the clients, the backups and the check result, with the group and identity.
   - `-Remove`, after confirmation:
     - deletes the target's entry;
     - runs `claude mcp remove --scope user <name>`;
     - removes `mcpServers.<name>` from each Desktop config, making a backup first;
     - leaves everything else.

**`tools/setup/README.md`** (FR-008) covers:

- `Unblock-File`, or `powershell -ExecutionPolicy Bypass -File …`;
- running as the Windows account that runs the MCP client;
- the `cmdkey /generic:… /pass` alternative;
- `-Remove`.

**Docs (Principle VII).**

- `docs/026-setup-script.md` is the overview.
- `user-wiki/Getting-Started.md` points to the script ahead of the `cmdkey` steps from story 025.
- `README.md` gains a one-line link.

## Live proof

[Fixture definition](../../tests/fixtures/README.md#setup-script). The timebox is one session, under the spec's [stop condition](spec.md#stop-condition).

**Fixture gate, before product edits:**

1. Copy the `SDK Binaries` folder, from the lab server or the agreed fallback, into a scratch folder. Check the three assemblies, that they aren't X86 builds, that they carry no zone stream, and record the Core version. Make the broken copy without `Runtime.dll`.
2. Confirm that `claude mcp add --scope user` registers `cookdown-scom-mcp-story026` with its `env`, that `claude mcp get` shows it, and that `claude mcp remove --scope user` deletes it. (Done on 23 November 2026, after the stdin form was refused.)
3. Confirm that both story names are absent before starting.

A failure of step 1 or 2 is the spec's `blocked` condition.

**Shared helper** `specs/026-setup-script/tests/SetupScriptCheck.ps1`. It uses the pattern of [story 025's helper](../025-credential-manager-connection/tests/CredentialManagerCheck.ps1), copied rather than dot-sourced, so the stories stay independent. It:

- reads the profile's server, B and the password, then refuses to run when A equals B;
- confirms that both story names are absent and that no Claude Code settings file sets `SCOM_USERNAME` or `SCOM_PASSWORD` in `env`;
- builds B's `PSCredential`, with the domain upper-cased and the user part lower-cased;
- clears `SCOM_USERNAME`, `SCOM_PASSWORD` and `SCOM_CREDENTIAL_TARGET` from its own process, and restores them in `finally`;
- runs the setup script in-process (`& tools/setup/Install-CookdownScomMcp.ps1 @params`) and captures its exit code and output;
- in `finally`, deletes any leftover story entry and registration as a fallback.

  The fallback cleanup is reported. If cleanup was needed after a script run that should have removed everything, the check fails.

Result note keys avoid the word "credential", which `Save-McpTestResult.ps1` redacts, as story 025 learned.

**Retained checks**

| Script | Steps and assertions |
| --- | --- |
| `test-setup-happy.ps1` | Run with `-ManagementServer`, `-Credential`, `-SdkPath <copy>`, `-ExePath <worktree Release exe>`, `-Client Code`, and `-Name` and `-CredentialTarget` both set to `cookdown-scom-mcp-story026`. Assert: exit 0. The entry `mcpServers.cookdown-scom-mcp-story026` in `.claude.json` has the exe as `command`; `env` holds the server, the SDK folder and the target, and no `SCOM_USERNAME` or `SCOM_PASSWORD`. `claude mcp get` exits 0. Copy the entry into a scratch MCP config and run `Invoke-McpTest.ps1` for `scom_test_connection`. Assert: one call, JSON-bool `isConnected` `true`, a non-empty group, and an `identity` equal to B ignoring case and not equal to A; verified when it differs ordinally from the stored form. Then search for the password, as UTF-8 and UTF-16LE, in `.claude.json`, every file under the exe folder and the PSReadLine `ConsoleHost_history.txt`, and assert none. Finally run `-Remove` with the same names, and assert that `cmdkey /list:<target>` finds nothing and `claude mcp get` fails. |
| `test-setup-broken-sdk.ps1` | The same parameters with `-SdkPath <broken copy>`. Assert: a non-zero exit, output naming `Microsoft.EnterpriseManagement.Runtime.dll`, no entry under the target, no registration, and no Claude Code client call. The summary is the script's own (exit code, error line, after-state), saved through `Save-McpTestResult.ps1` with the profile as the leak-check source. |

**Manual observation**, in Windows PowerShell 5.1 in a desktop session, recorded in the proof:

- a run with no parameters shows the account prompt, `Get-Credential` and the folder browser in front of the console at the detected folder;
- Desktop registration, with its backup;
- after a Desktop restart, `scom_test_connection` from Desktop returns B.

It uses the default names, so `-Remove` runs afterwards unless the project owner keeps the setup. This also stands as the 5.1 evidence: the retained checks run the script in PowerShell 7.

**Development checks**, recorded in the proof and not retained:

- an X86 copy is rejected, using a copy whose Core is replaced by an X86 build if one is at hand, and otherwise unverified;
- a copy marked with a `Zone.Identifier` stream is refused unattended and accepted after `Unblock-File`;
- a Desktop config with other servers keeps them and gains a backup, using a scratch `%APPDATA%` copy through a test-only config path or a backed-up real file;
- `-WhatIf` changes nothing;
- `-UseWindowsIdentity` saves no entry, and the stderr source is this Windows account;
- one run with a wrong password fails the script's check with SCOM's reason;
- an unattended run in Windows PowerShell 5.1 with `-SkipCheck`, which proves it parses and registers on 5.1.

**Pacing.** The retained checks make no failed sign-ins. The wrong-password development check makes one.
