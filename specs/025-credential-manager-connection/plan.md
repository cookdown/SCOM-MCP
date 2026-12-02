# Implementation Plan — 025 · Credential Manager connection

[Specification](spec.md) · [Rerun instructions](proof.md)

## Approach

All product changes are in the connect path and in one call site. No tool contract changes.

1. **Read the vault in the Adapter.** Add `src/CookdownCommunity.Scom.Mcp.Adapter/Connection/WindowsCredentialStore.cs`, an internal static class.
   - It P/Invokes `CredReadW(target, CRED_TYPE_GENERIC = 1, 0, out IntPtr)` and `CredFree` from advapi32, and marshals `CREDENTIAL`.
   - `ERROR_NOT_FOUND` (1168) returns null. Any other error throws `InvalidOperationException`, naming the target and the Win32 code.
   - The blob must be non-empty with an even length. It is copied with `Marshal.ReadInt16` one UTF-16 unit at a time into a `SecureString`, which is then made read-only. `CredFree` runs in `finally`.
   - Its one caller is `AuthorisedScomConnection`.
2. **Resolve the source in `AuthorisedScomConnection`.** [AuthorisedScomConnection.cs](../../src/CookdownCommunity.Scom.Mcp.Adapter/Connection/AuthorisedScomConnection.cs)
   - Add `CredentialTargetVariable = "SCOM_CREDENTIAL_TARGET"`, and `DefaultCredentialTarget = "cookdown-scom-mcp"`, which is FR-002's one named definition.
   - `Validate` returns the server and a private credential value: source, target, `DOMAIN\user` and a read-only `SecureString`, or none for the Windows identity. It follows FR-001's order. The environment branch keeps today's checks and messages. Its string-to-`SecureString` loop moves here from `Connect`, so `Connect` takes a `SecureString`.
   - An explicitly set target with no entry throws FR-003's error, which names the target and gives the `cmdkey /generic:<target> /user:DOMAIN\user /pass` command.
   - A default entry that is absent selects the Windows identity.
   - A stored username that isn't `DOMAIN\user` throws, naming the target.
   - `GetOrConnect` is unchanged: only a successful connect is published, so each later call re-resolves the source the same way and never falls back after a failure.
3. **Report the source.**
   - Before each connect attempt, write one stderr line in the SDK line's style: `cookdown-scom-mcp: SCOM credential from Credential Manager entry '<target>'`, `… from SCOM_USERNAME and SCOM_PASSWORD` or `… from this Windows account`. stdout is the protocol channel. [ScomSdkResolver precedent](../../src/CookdownCommunity.Scom.Mcp.Host/Sdk/ScomSdkResolver.cs)
   - The environment-pairing messages change "or neither to connect as the server's Windows account" to "or neither to use Credential Manager or this Windows account".
4. **Bind previews to SCOM's identity.**
   - In [ExecuteActionTools.cs:72](../../src/CookdownCommunity.Scom.Mcp.Host/Tools/ExecuteActionTools.cs), replace `Environment.GetEnvironmentVariable("SCOM_USERNAME")` with `connection.UseManagementGroup(c => c.Identity)`, called inside the existing `try`.
   - `Identity` is read once at connect ([ManagementGroupConnection.cs](../../src/CookdownCommunity.Scom.Mcp.Adapter/Connection/ManagementGroupConnection.cs)), so this adds no SCOM call. A connect failure still reaches the same failure message.
   - `ActionPreviewProtection` is unchanged.
5. **Comments.** Update the remarks on `ScomConnectionOptions` and the identity comment in `ManagementGroupConnection`. Neither reads the variables.

The SDK call is unchanged: `ManagementGroupConnectionSettings` with `Domain`, `UserName` and `Password` as a `SecureString`, then `new ManagementGroup(settings)`. No SDK probe is needed. `CredRead` is a Win32 call, kept in the Adapter beside the connect code it feeds.

## Live proof

[Fixture definition](../../tests/fixtures/README.md#credential-manager-connection). The timebox is one session, with the spec's [stop condition](spec.md#stop-condition).

**Shared check script** `specs/025-credential-manager-connection/tests/CredentialManagerCheck.ps1` follows the [022 scratch-profile precedent](../022-execute-scom-action/tests/ExecuteActionCheck.ps1). It:

1. Reads the assigned MCP profile and the wrong-password profile, and refuses to run when the Windows account A ([`WindowsIdentity.GetCurrent`](https://learn.microsoft.com/dotnet/api/system.security.principal.windowsidentity.getcurrent)) equals B, ignoring case. That is `blocked`.
2. Confirms that both story targets are absent, then writes the target for this check with a test-only `CredWrite` helper (`Add-Type`). The username is B with the domain upper-cased and the user part lower-cased, so the stored form differs from the profile's.
3. Writes a scratch `.claude/scom-<profile>.json` and copies `tests/Invoke-McpTest.ps1` beside it. The scratch profile has:
   - `command` set to this worktree's Release exe;
   - the profile's `env` without `SCOM_USERNAME` and `SCOM_PASSWORD`;
   - `SCOM_CREDENTIAL_TARGET` set to the story target.
4. Removes `SCOM_USERNAME` and `SCOM_PASSWORD` from its own process environment, so Claude Code and the server can't inherit them, and restores them afterwards.
5. Runs the harness, then deletes the entry and the scratch folder in `finally`.
6. Saves a passing result with `Save-McpTestResult.ps1`. `-ProfilePath` points at the profile holding the secret under test, so the leak check covers it. The notes record account A, the stored username and the identity SCOM returned.

**Retained checks**

| Script | Prompt and assertions |
| --- | --- |
| `test-credman-connection.ps1` | One `scom_test_connection` call. `isConnected` is `true`, `managementGroup` is not empty, and `identity` equals B ignoring case but not A. If `identity` matches the stored username ordinally, record the identity check as unverified, as story 001 does. |
| `test-credman-wrong-password.ps1` | Two sequential calls, as in [story 001's failure script](../001-mcp-studio-base/tests/test-connection-wrong-password.ps1). Each returns `isConnected: false`, a non-empty `error` and no `identity`. There are no MCP errors. The leak check runs against the wrong-password profile. |

**Regression for changed paths**

- Rerun [story 001's happy path](../001-mcp-studio-base/tests/test-connection-happy.ps1). It covers the environment branch, whose code moved.
- **Preview binding.** Make one read-only `scom_execute_action` preview, with no `confirm`, against the 022 kept fixture on the Credential Manager connection. It must return a preview token. Separately, in an offline check, `ActionPreviewProtection` refuses a token issued for another identity and accepts one issued for the same identity. This is the owner's decision of 22 November 2026; a live confirm is unverified.
- Save story 001's result to its own story only if it passes. Otherwise, stop.

**Development checks**, recorded in the proof and not retained, using [`tests/Invoke-McpStdio.ps1`](../../tests/Invoke-McpStdio.ps1) or a direct launch:

- a missing explicit target gives an error that names it, and the stderr line shows no Windows-account attempt;
- the default target is used with no variable set;
- environment credentials beat an entry;
- with no entry and no variable, the stderr line says Windows account;
- an empty-blob entry and a non-`DOMAIN\user` entry are both rejected;
- the wrong password appears in no stderr line or error.

**Pacing.** Each failure run makes two failed sign-ins for B. Check the lab's AD lockout threshold before repeating check 2, and space reruns.
