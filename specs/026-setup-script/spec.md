# Feature Specification — 026 · Setup script

[Implementation plan](plan.md) · [Rerun instructions](proof.md)

**Source** — the project owner's brief, [docs/setup-script-spec.md](../../docs/setup-script-spec.md). The brief's host change is story 025. This story is the setup script and depends on it.

## Goal

An operator runs one PowerShell script that saves their SCOM account to Windows Credential Manager, locates the SCOM SDK and registers the server with their MCP client. It passes when `scom_test_connection`, called from that client, returns `isConnected: true` with the saved account's identity, and when no file the script wrote holds the password.

## Dependencies and assumptions

- **Credential selection.** Setup relies on the [story 025 credential contract](../025-credential-manager-connection/spec.md):
  - The server uses the generic entry named by `SCOM_CREDENTIAL_TARGET`, trimmed, or `cookdown-scom-mcp` when that is unset or blank (`DefaultCredentialTarget`).
  - Environment credentials win when `SCOM_USERNAME` or `SCOM_PASSWORD` is non-empty. An empty value counts as unset.
  - The entry's username must be in `DOMAIN\user` form. Its blob is read as UTF-16LE characters, so it must be non-empty, of even length and without a terminating null: exactly what `cmdkey` writes and story 025's check writes (`Length * 2` bytes).
  - The server writes `cookdown-scom-mcp: SCOM credential from <source>` to stderr before each connect. The source is `Credential Manager entry '<target>'`, `SCOM_USERNAME and SCOM_PASSWORD` or `this Windows account`.
  - With no target configured, a logon that has no credential vault (`CredRead` error 1312) connects as the Windows account. A named target fails instead.
  - Story 025's `Story025.CredentialVault` helper in [CredentialManagerCheck.ps1](../025-credential-manager-connection/tests/CredentialManagerCheck.ps1) shows the tested `CredWrite`, `CredRead` and `CredDelete` declarations, and the scratch-config pattern its retained checks use.
- **Connection contract.** `scom_test_connection` returns `isConnected`, `managementServer`, `managementGroup` and the `identity` SCOM reports, and that is unchanged. [Story 001 contract](../001-mcp-studio-base/contracts/scom_test_connection.md)
- **SDK discovery.** The host searches `SCOM_SDK_PATH`, then the exe folder, then the `SDK Binaries` folders of the server and console installs. It skips 32-bit and blocked copies. The script's detection follows the same order. [ScomSdkResolver.cs](../../src/CookdownCommunity.Scom.Mcp.Host/Sdk/ScomSdkResolver.cs)
- **Configuration through the environment.** The host reads `SCOM_Scom__ManagementServer` and `SCOM_SDK_PATH` from its environment. [Program.cs](../../src/CookdownCommunity.Scom.Mcp.Host/Program.cs)
- **Assumption, unverified.** `claude mcp add --scope user` and Claude Desktop's `claude_desktop_config.json` are both stable enough to script on the build machine's client versions. Record those versions in the proof.
- **Lab account lockout.** Story 025 recorded seven failed sign-ins for B on Fast Lab on 22 November 2026, with the lockout threshold unread. The wrong-password development check below adds one more; read the threshold first or keep that check to a single attempt.

## Domain handoff

- **Expert's starting reference.** This story makes no new SCOM SDK call. The references are:
  - Windows `CredWrite` (advapi32) for a generic credential, with the password unpacked from `Get-Credential`'s `SecureString` by `Marshal.SecureStringToGlobalAllocUnicode` and zeroed afterwards.
  - `System.Windows.Forms.FolderBrowserDialog` for the SDK folder.
  - The management server's `…\Operations Manager\Server\SDK Binaries` folder, as the copy an operator brings to a workstation.
- **Fixture.** Lab account B from the profile, a copy of the lab's `SDK Binaries` folder, a broken copy of it, and story-owned entry and target names. [Shared criteria](../../tests/fixtures/README.md#setup-script)
- **Expected result.**
  - The script exits 0 and prints a summary without the password.
  - The client then calls `scom_test_connection` on the registered server and gets `{ "isConnected": true, "managementServer": "<lab server>", "managementGroup": "<group>", "identity": "<B as SCOM reports it>" }`.
  - For a broken SDK folder, the script exits non-zero, names the missing file and changes nothing.
- **Likely mistake:**
  - An operator may start the script elevated as a different administrator ("Run as different user"). That saves the credential in that account's vault, where the client can't find it. The intended behavior is that the script shows the account it saves for, and the operator runs it as the account that runs the MCP client.
  - For LLM tuning, a client model helping with setup may suggest `cmdkey /pass:<password>`, or adding `SCOM_PASSWORD` to the client config. Both put the password on a command line or on disk. The intended advice is the script, or `cmdkey` with a bare `/pass` so it prompts.

## User Scenarios & Testing

Retain two short checks, run unattended. Each test removes `SCOM_USERNAME` and `SCOM_PASSWORD` from its own environment and from every process it starts, so the server can only use the saved entry. Each uses story-owned names for the client entry and the credential target, so a run never touches the operator's own `cookdown-scom-mcp` entries. Record the client version, the exact model, the Windows account and the identity SCOM reported. [Proof convention](../../.specify/memory/constitution.md#vi-minimal-tests)

1. **Happy path: unattended setup, then a client call.**
   - Given: account B as a `PSCredential`, with the username in a letter case that differs from B's directory form; the lab server; and the copied SDK folder.
   - When: the script runs with `-ManagementServer`, `-Credential`, `-SdkPath`, `-Client Code`, `-Name` and `-CredentialTarget`.
   - Then: it exits 0 after its own connection check, and Claude Code calls `scom_test_connection` on the entry it registered and receives `isConnected: true` with B's identity as SCOM reports it.
   - Also: the registered entry carries no `SCOM_USERNAME` or `SCOM_PASSWORD`, and no `env` block in Claude Code's settings supplies either (story 025's review found that path). The password appears in none of these: the Claude Code user configuration, the exe folder, and the PowerShell history file.
   - Afterwards: `-Remove` with the same names deletes the entry and the registration.
2. **Named failure: broken SDK folder.**
   - Given: the same inputs, but `-SdkPath` points to a copy without `Microsoft.EnterpriseManagement.Runtime.dll`.
   - When: the script runs.
   - Then: it exits non-zero with an error naming that file. `cmdkey /list:<target>` shows no entry, and `claude mcp get <name>` finds no registration.

**Manual observation, not retained.** Once, in a desktop session, run the script with no parameters and record what happened in the proof:

- the `Get-Credential` prompt;
- the folder browser opening in front of the console, starting at the detected folder;
- Claude Desktop registration and a `scom_test_connection` call from Desktop after a restart.

These can't run unattended. The project owner chose to name Claude Desktop in the proof this way (2026-11-22).

## Functional Requirements

- **FR-001 Collect and validate before changing anything.**
  - The script gathers the management server, identity, SDK folder and clients, and checks all of them before it writes anything.
  - A cancelled prompt or failed check leaves the credential vault and every client configuration unchanged.
  - Every change goes through `ShouldProcess`, so `-WhatIf` lists the changes without making them.
- **FR-002 Run as the right account.**
  - The script prints the Windows account it runs as. Interactively, when neither `-Credential` nor `-UseWindowsIdentity` is given, it asks how the server signs in: **Integrated**, the default, connects as this Windows account; **Saved account** saves a SCOM account in Credential Manager; **Cancel** changes nothing. When one of the two is given, it asks for confirmation unless parameters supply every input. (the project owner, 2026-11-23.)
  - It runs on Windows PowerShell 5.1 and PowerShell 7. It relaunches itself with `-STA` when the folder browser needs it.
  - It needs no elevation.
- **FR-003 Saving the credential.**
  - The password comes from `Get-Credential` or from `-Credential`, and the username must be in `DOMAIN\user` form.
  - The entry is saved with `CredWrite` as a generic credential with `CRED_PERSIST_LOCAL_MACHINE`, under `-CredentialTarget`. That defaults to `cookdown-scom-mcp`, which must equal story 025's shipped default. The blob is the password's UTF-16LE characters with no terminating null, which is the form story 025 reads.
  - The password is never a managed `string`, a command-line argument, a file, a transcript entry or an environment variable.
  - An existing entry is replaced only after confirmation, or when parameters supply every input.
  - `-UseWindowsIdentity` saves nothing and deletes an existing entry under the target.
- **FR-004 Finding the SDK.**
  - The script detects candidates in the host's order and notes a GAC install, which makes the folder optional.
  - It offers the detected folder, or **Browse…** through `FolderBrowserDialog`. `-SdkPath`, or a session with no desktop, skips the dialog.
  - The chosen folder must:
    - contain `Microsoft.EnterpriseManagement.Core.dll`, `.OperationsManager.dll` and `.Runtime.dll`;
    - not be an `X86` build, which the script reads from each assembly's PE and CLI headers (`AssemblyName.ProcessorArchitecture` is always `None` on .NET 5 and later);
    - carry no `Zone.Identifier` stream. Interactively, the script offers `Unblock-File`; unattended, it stops and names the file.
  - The script shows the Core file version.
- **FR-005 Registering the server.**
  - `-Name`, default `cookdown-scom-mcp`, names one entry in each selected client: `-Client Desktop,Code,None`. By default every client the script detects is selected.
  - The entry runs the absolute exe path, from `-ExePath`. It defaults to `cookdown-scom-mcp.exe` beside the script, then to the repository's Release build output. The entry's `env` holds `SCOM_Scom__ManagementServer`, `SCOM_SDK_PATH` (when a folder was chosen) and `SCOM_CREDENTIAL_TARGET` (when it isn't the default).
  - The entry never carries `SCOM_USERNAME` or `SCOM_PASSWORD`, and the script removes them from an entry it replaces.
  - The script writes no `appsettings.json`.
  - Claude Code: `claude mcp remove`, then `claude mcp add --transport stdio <name> -e KEY=value … -- <exe>`, both at user scope.
  - Claude Desktop: merge into each `claude_desktop_config.json` the app reads. Current packaged releases read `%LOCALAPPDATA%\Claude-Data\claude_*\`. Only when that folder is absent does the script use `%APPDATA%\Claude\` and the packaged app's `LocalCache\Roaming\Claude\`, skipping one that holds a `.user-data-left` marker.
    - Back the file up first.
    - Keep other servers and keys.
    - Serialize with enough depth that nested settings survive.
- **FR-006 Checking the connection.** Unless `-SkipCheck` is given:
  - The script starts the exe with the registered environment and sends `initialize`, `notifications/initialized` and a `tools/call` for `scom_test_connection` over stdio. It waits up to 60 seconds, the value proposed in the brief, and then stops the process.
  - On success, it shows the group and identity, and the credential source from the server's stderr line.
  - On failure:
    - unattended, it exits non-zero with the tool's error;
    - interactively, it offers to re-enter the credential for an authentication failure, or to choose another SDK folder for a missing SDK.
- **FR-007 Summary and removal.**
  - The summary names the account, the credential source and target, the server, the SDK folder and version, the clients configured, the backups made and the check result. It never shows the password.
  - `-Remove` deletes the target's entry and the `-Name` registrations after confirmation, and leaves other servers untouched.
- **FR-008 Location.** The script ships at `tools/setup/Install-CookdownScomMcp.ps1`. A short README beside it gives the `Unblock-File` and `-ExecutionPolicy Bypass` instructions.

## Success Criteria

- **SC-001.** Check 1:
  - The script exits 0, and the client returns `isConnected: true` with B's identity as SCOM reports it, while the server environment held no `SCOM_USERNAME` or `SCOM_PASSWORD`.
  - The password search finds nothing.
  - `-Remove` leaves no entry or registration under the story names.
- **SC-002.** Check 2: the script exits non-zero with an error naming `Microsoft.EnterpriseManagement.Runtime.dll`, and neither an entry nor a registration exists afterwards.
- **SC-003.** The proof records the manual observation: the credential prompt, the folder browser, the Desktop registration and a successful Desktop call. Anything not observed is listed as unverified.
- **Development checks, not retained:**
  - a 32-bit SDK copy is rejected;
  - a blocked copy is offered `Unblock-File` and loads afterwards;
  - a Claude Desktop config holding other servers keeps them and gains a backup;
  - `-WhatIf` changes nothing;
  - `-UseWindowsIdentity` saves no entry;
  - a wrong password fails the script's own check with SCOM's authentication error.

## Stop condition

Timebox the proof to one agreed working session. Record `blocked` at the first of these:

- `claude mcp add --scope user` can't be scripted on the build machine;
- the lab `SDK Binaries` folder can't be copied;
- account B can't connect with environment credentials.

Record `disproved` if check 1 connects as any account other than B, or if check 2 leaves a change behind. Record `proved` when both checks pass, and note the manual observation as recorded or unverified.

## Out of scope

- Changing the host. The credential source belongs to story 025, and a `--check` flag was rejected in favour of MCP over stdio.
- Writing `appsettings.json`, installing or copying the exe, building a release package, and updating the server.
- Several management groups at once. `-Name` and `-CredentialTarget` allow it but add no workflow.
- DPAPI blobs, `user@domain` names, roaming credentials, WinRM or remote setup, and moving the test harness off environment credentials.
- Clients other than Claude Code and Claude Desktop.

## Decisions

- **2026-11-22: Clients.** the project owner chose to register with Claude Desktop and Claude Code.
- **2026-11-22: Management server in the client entry.** It goes in the client entry's `env`, not in `appsettings.json`. That avoids writing to the exe folder or needing elevation.
- **2026-11-22: Proof.** The retained checks run the script unattended and then call the tool from Claude Code. The interactive prompts and Claude Desktop are observed by hand once and recorded in the proof.
- **2026-11-22: Self-check.** The script checks the connection by driving MCP over stdio, with no host change.
