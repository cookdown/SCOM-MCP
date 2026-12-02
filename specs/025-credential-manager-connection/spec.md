# Feature Specification — 025 · Credential Manager connection

[Implementation plan](plan.md) · [Rerun instructions](proof.md)

**Source** — the project owner's brief, [docs/setup-script-spec.md](../../docs/setup-script-spec.md), section [Host change this depends on](../../docs/setup-script-spec.md#host-change-this-depends-on). The brief's setup script is a separate later story, which depends on this one.

## Goal

With no SCOM password in the server's environment, an operator calls `scom_test_connection`, and the server connects with the SCOM account saved in Windows Credential Manager. It passes when the result shows `isConnected: true` and SCOM reports the saved account as the identity, even though the server process runs as a different Windows account.

## Dependencies and assumptions

- **Connection contract.** `scom_test_connection` already returns `isConnected`, `managementServer`, `managementGroup` and the `identity` SCOM reports straight after connect, never a configured value. That contract is unchanged. [Story 001 proof](../001-mcp-studio-base/proof.md) · [Contract](../001-mcp-studio-base/contracts/scom_test_connection.md) · [Tool](../../src/CookdownCommunity.Scom.Mcp.Host/Tools/ConnectionTools.cs)
- **Where credentials are read today.** They are read in one place, `AuthorisedScomConnection.Validate`, from `SCOM_USERNAME` and `SCOM_PASSWORD`. They are copied into a read-only `SecureString` for `ManagementGroupConnectionSettings.Password`, and the SDK accepts only that type. [Connect code](../../src/CookdownCommunity.Scom.Mcp.Adapter/Connection/AuthorisedScomConnection.cs)
- **Action preview binding.** Story 022's action preview binds its token to `SCOM_USERNAME` from the environment. A Credential Manager connection leaves that variable unset, so this story must supply the resolved account instead. [ExecuteActionTools.cs:72](../../src/CookdownCommunity.Scom.Mcp.Host/Tools/ExecuteActionTools.cs) · [Story 022 spec](../022-execute-scom-action/spec.md)
- **Test path unchanged.** The lab harness, the WinRM launcher, the fixture scripts and the `.claude/scom-*.json` profiles keep passing `SCOM_USERNAME` and `SCOM_PASSWORD`. The project owner decided that path stays for testing (2026-11-22).
- **Assumption, unverified.** `CredRead` works for the account that launches the reference client on the build machine. It may not in a WinRM network logon, but that path keeps using environment credentials, so it is out of scope here.

## Domain handoff

- **Expert's starting reference:**
  - The SDK call is unchanged: `ManagementGroupConnectionSettings` with `Domain`, `UserName` and a read-only `SecureString` `Password`, then `new ManagementGroup(settings)`.
  - The credential source is new: `CredRead` (advapi32) with `CRED_TYPE_GENERIC`. Copy the UTF-16 blob straight from unmanaged memory into the `SecureString`, then `CredFree`.
  - In the console, **Administration → Security → User Roles** confirms the saved account's role.
- **Fixture.** Lab account B, saved as a generic credential under a story-owned target name, plus a second story-owned target that holds B with the wrong-password profile's password. The server runs as Windows account A, which is not B, with neither `SCOM_USERNAME` nor `SCOM_PASSWORD` set. [Shared criteria](../../tests/fixtures/README.md#credential-manager-connection)
- **Expected result.** `{ "isConnected": true, "managementServer": "<lab server>", "managementGroup": "<group>", "identity": "<B as SCOM reports it>" }`. For a saved wrong password: `{ "isConnected": false, "error": "<SCOM's authentication reason>" }`.
- **Likely mistake:**
  - A server or model may report the stored username as the identity. Story 001 already treats echoing `SCOM_USERNAME` as a trap; echoing the Credential Manager username is the same mistake.
  - After an authentication failure, or an error naming a missing entry, a client model may advise putting the password in `SCOM_PASSWORD`. The intended advice is to save the account in Credential Manager (`cmdkey /generic:<target> /user:DOMAIN\user /pass`, or the later setup script), or to remove `SCOM_CREDENTIAL_TARGET` to connect as the Windows account.

## User Scenarios & Testing

Retain two short client checks, run unattended through the reference client. Each test:

- creates its fixture entry with `CredWrite`, from the git-ignored lab profiles, before the run, and deletes it afterwards, even when the run fails;
- removes any inherited `SCOM_USERNAME` and `SCOM_PASSWORD` from the server's launch environment;
- sets `SCOM_CREDENTIAL_TARGET` to its fixture target;
- records the client version, the exact model, the process account A and the identity SCOM reported. [Proof convention](../../.specify/memory/constitution.md#vi-minimal-tests)

1. **Happy path: saved account.**
   - Given: the fixture entry holds account B, with the username stored in a letter case that differs from B's directory form, and the server runs as account A.
   - When: `scom_test_connection` is called.
   - Then: it returns `isConnected: true`, the lab server and the group name, and an `identity` equal to B as SCOM reports it, ignoring case. The identity is not account A.
   - If the returned identity matches the stored username character for character, the proof cannot tell SCOM's answer from an echo, so record the identity check as unverified.
2. **Named failure: wrong saved password.**
   - Given: the wrong-password target holds B's username with the password from the `scom-lab-wrong-password` profile.
   - When: `scom_test_connection` is called.
   - Then: it returns `isConnected: false` with SCOM's authentication reason. The result carries no identity, and the server does not retry as account A or with any other credential.
   - A second call is answered by the same server process.
   - The error doesn't contain the saved password.

## Functional Requirements

- **FR-001 Credential source order**, decided once at connect time:
  1. `SCOM_USERNAME` and `SCOM_PASSWORD` when either is set, with today's pairing and `DOMAIN\user` checks unchanged.
  2. Otherwise, the generic Credential Manager entry named by `SCOM_CREDENTIAL_TARGET`, or by the shipped default target when that variable is unset.
  3. Otherwise, the server's Windows identity.

  The connection still runs under exactly one identity, with no fallback after a failed connect.
- **FR-002 Default target name.**
  - The shipped default is `cookdown-scom-mcp`, from the project owner's brief. It has one named definition in the owning code.
  - Omitting `SCOM_CREDENTIAL_TARGET` uses that default, and setting the variable overrides it for the process.
  - When the default entry is absent, the server connects as its Windows identity. A logon session with no credential vault, which Windows reports as `CredRead` error 1312, counts as absent for the default name only (review decision, 2026-11-22).
- **FR-003 Explicit target must exist.** When `SCOM_CREDENTIAL_TARGET` is set, no environment credentials are set and the entry is missing, the connect fails with an error that names the target and says how to save the account. The server does not connect as its Windows identity.
- **FR-004 Saved entry is checked.**
  - The stored username must be in `DOMAIN\user` form.
  - An entry with an empty password, or one that can't be read, fails with an error naming the target.
  - The password is copied from unmanaged memory into a read-only `SecureString` and never becomes a managed `string`.
- **FR-005 No secrets in output.**
  - Errors and logs name the target and the credential source, never the password.
  - At connect, the server writes one stderr line naming the source: Credential Manager target, environment variables or Windows account.
- **FR-006 Action previews follow the resolved account.**
  - `scom_execute_action` binds preview tokens to the identity SCOM reports for the connection, instead of reading `SCOM_USERNAME`. That covers environment, Credential Manager and Windows-account connections alike.
  - A token issued under one identity cannot confirm an action under another.
- **FR-007 Documentation matches.** The comments on `ScomConnectionOptions` and `ManagementGroupConnection` and the server's missing-credential messages describe the source order. The story's `docs/` overview gives the source order and the `cmdkey` command, and the README links to it.

## Success Criteria

- **SC-001.** Check 1 returns `isConnected: true` with B's identity as SCOM reports it. The recorded process account is A, and `SCOM_USERNAME` and `SCOM_PASSWORD` were empty (treated as unset) in the server's environment.
- **SC-002.** Check 2 returns `isConnected: false` with SCOM's authentication reason and no identity. The saved result passes the leak check against the wrong password, and the next call is answered.
- **Development checks, not retained:**
  - With `SCOM_CREDENTIAL_TARGET` naming a missing entry, the connect fails with an error naming the target and doesn't connect as account A.
  - With environment credentials set, they win over a saved entry, and the existing story 001 checks pass unchanged.
  - With no target set and no default entry, the server connects as the Windows account.
  - The default target name is used when `SCOM_CREDENTIAL_TARGET` is unset.
  - An empty-password entry and a non-`DOMAIN\user` username are both rejected.
  - A preview token issued under one identity is refused under another.
  - The stderr source line, and the server's stderr during a wrong-password connect, never contain the password. The Claude Code harness can't see the server's stderr, so this is checked over direct stdio.

## Stop condition

Timebox the proof to one agreed working session. Record `blocked` at the first of these:

- a fixture entry can't be saved or read as the account that launches the reference client, or the `scom-lab-wrong-password` profile is missing;
- lab account B can't connect with environment credentials;
- account A can't be made different from B.

Record `disproved` if check 1 reports account A, or an echo that can't be told apart from SCOM's answer, or if check 2 connects. Record `proved` when both checks pass.

## Out of scope

- **The setup script:** the credential prompt, the SDK folder browser, `appsettings.json`, MCP client registration and the scripted connection check belong to the next story in the brief.
- Removing or deprecating `SCOM_USERNAME` and `SCOM_PASSWORD`, or moving the lab harness, the WinRM launcher or the fixture scripts off them.
- Credential Manager in WinRM network logons, DPAPI-encrypted blobs, `user@domain` names, and several management groups or targets per server.
- Changing the stored credential from the server, reconnecting with a new credential without a restart, and credential rotation.
- Testing in a client other than Claude Code.

## Decisions

- **2026-11-22: Credential Manager, not an encrypted environment variable.** the project owner chose Windows Credential Manager over a DPAPI `SecureString` blob in the environment, so no secret sits in client configuration files.
- **2026-11-22: Environment variables stay for testing.** The test harness keeps `SCOM_USERNAME` and `SCOM_PASSWORD`, and Credential Manager serves real MCP sessions. Environment credentials therefore take precedence.
- **2026-11-22: One outcome per story.** the project owner chose to specify this host change first, as story 025, and the setup script separately, after it.
- **2026-11-22 · Clarify: Target for the retained checks.** Use story-owned targets set through `SCOM_CREDENTIAL_TARGET`. Using the default `cookdown-scom-mcp` name when the variable is unset stays a development check, so a test never touches an operator's own entry.
- **2026-11-22 · Clarify: Named failure.** the project owner chose a wrong password saved in the entry, rather than a missing named target. The missing-target, no-fallback rule (FR-003) moves to the development checks.
- **2026-11-22 · Alignment: Preview binding check.** the project owner chose a read-only live preview plus an offline cross-identity token check over rerunning story 022's action-executing test. A live confirm stays unverified.
- **2026-11-22 · Review: No credential vault.** A server running in a network or S4U logon may have no vault, so `CredRead` returns 1312. With nothing configured, such a server failed where it used to connect as its Windows account. The project owner chose to treat 1312 as "no entry" for the default name only. An explicitly named target still fails.
- **2026-11-22 · Clarify: Fixture creation.** Each test writes its entries from the git-ignored lab profiles with `CredWrite`, and deletes them afterwards, so the checks rerun unattended.
