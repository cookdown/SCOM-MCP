# Proof: SCOM connection test (story 001)

**Reader**: whoever builds, runs or extends story 001, and whoever plans the next story. This is the canonical record for story 001 ([spec](spec.md)): what you can now do, how to set it up, and how to verify it. The short overview is [docs/001-scom-connection-test.md](../../docs/001-scom-connection-test.md).

What you can now do: from an MCP client, call `scom_test_connection` and learn whether the server holds a live connection to the configured SCOM management group, and as which identity SCOM sees the session.

## Prerequisites

- Windows, x64, with .NET Framework 4.8. The exe targets `net48`, because the SCOM SDK's WCF client cannot run on .NET 8 or later.
- The SCOM SDK on the machine (`Microsoft.EnterpriseManagement.Core.dll` and `Microsoft.EnterpriseManagement.OperationsManager.dll`), for example from a SCOM operations console install. The SDK binaries are Microsoft's and are not redistributable, so this repository does not ship them and the build keeps them out of its output.
- To build: a .NET SDK that reads `.slnx` solutions (9.0.200 or later).
- To run: a machine where a newly built exe is allowed to run. Some managed workstations block newly built executables (see [research R2](research.md#r2-defender-blocks-newly-built-executables-on-the-development-workstation)).
- Network access to the management server, and an account with SCOM rights.

## Build

Point `SCOM_SDK_PATH` at a folder containing the SDK assemblies, then build at the repo root:

```powershell
$env:SCOM_SDK_PATH = 'C:\Program Files\Microsoft System Center\Operations Manager\Console\SDK Binaries'   # or this machine's SDK folder
dotnet build -c Release
```

`-p:ScomSdkPath=<folder>` on the command line overrides `SCOM_SDK_PATH`. The build does not search install folders for the SDK.

The exe is `src\Cookdown.Scom.Mcp.Host\bin\Release\net48\cookdown-scom-mcp.exe`.

The build fails, with a message, in two cases:

1. **The SDK path is missing.** `SCOM_SDK_PATH` (or `ScomSdkPath`) is not set, or the folder it names does not contain `Microsoft.EnterpriseManagement.Core.dll`. Set it to the right folder.
2. **An SDK binary would reach the output.** If any `Microsoft.EnterpriseManagement*.dll` lands in the host's output folder, the build fails with "SCOM SDK assemblies reached the build output and must not ship". This guards against a project-reference change that would ship Microsoft's binaries. Fix the reference rather than deleting the files.

## Register in Claude Desktop

Add the server to `claude_desktop_config.json`, with the real path to the exe in your clone:

```json
{
  "mcpServers": {
    "scom": {
      "command": "<repo>\\src\\Cookdown.Scom.Mcp.Host\\bin\\Release\\net48\\cookdown-scom-mcp.exe",
      "args": ["--Scom:ManagementServer=<server>"],
      "env": { "SCOM_USERNAME": "<DOMAIN\\user>", "SCOM_PASSWORD": "<password>" }
    }
  }
}
```

Restart Claude Desktop. The server appears as `cookdown-scom-mcp` and lists `scom_test_connection` among its tools. If the host inherits neither credential variable, it looks up a saved Credential Manager entry. To use the Desktop process account, leave both variables and `SCOM_CREDENTIAL_TARGET` unset and ensure the default entry is absent. See [Credentials](#credentials).

## Where logs go

The server writes all logging to stderr. Stdout carries MCP traffic only. Claude Desktop captures each server's stderr in its MCP log for that server (on Windows, under `%APPDATA%\Claude\logs`, named after the server key, for example `mcp-server-scom.log`).

Expect at most:

- one line naming the folder the SCOM SDK was loaded from, when it is first loaded;
- one warning at start-up if the SDK cannot be found on the machine. The server still starts, and the tool reports the problem.

The password is never logged.

## Setting the management server

The management server is required and has no default. The server never tries `localhost` or any other host in its place. It can be set without rebuilding in any of three places:

| Where | How |
|---|---|
| Environment variable | `SCOM_Scom__ManagementServer=<server>` |
| Launch argument | `--Scom:ManagementServer=<server>` (in the client's `args`) |
| `appsettings.json` beside the exe | see below |

When more than one is set, the environment variable beats the launch argument, which beats `appsettings.json` ([research R5](research.md#r5-configuration-sources-and-content-root)).

The repository ships no `appsettings.json`, and the file is git-ignored, so that a lab server name is not committed. To use one, create it in `src\Cookdown.Scom.Mcp.Host\bin\Release\net48\`, next to `cookdown-scom-mcp.exe`:

```json
{ "Scom": { "ManagementServer": "<server>" } }
```

The file is read from the exe's folder, not from the folder the client launches the exe from.

If the management server is not set anywhere, the server still starts and `scom_test_connection` returns `isConnected: false` with an error naming the setting and the three ways to set it.

## Where the server finds the SCOM SDK at run time

The SDK is not in the build output, so the server loads it from the machine when it is first needed. It searches these folders in order and uses the first that holds the requested assembly:

1. The folder named by `SCOM_SDK_PATH`.
2. The exe's own folder.
3. Under each System Center install in `Program Files` and then `Program Files (x86)`, newest first (`Microsoft System Center\Operations Manager`, then `Microsoft System Center 20xx\Operations Manager` from the newest year down): `Server\SDK Binaries`, then `Console\SDK Binaries`. The management server's SDK comes before the console's because it matches the management group.

A 32-bit or locked copy is skipped and the search continues. If nothing is found, `scom_test_connection` returns `isConnected: false` with a message listing every folder searched.

## Credentials

When using environment credentials, the account comes from two variables, set in the `env` block of the client's MCP configuration (not the registry, not `appsettings.json`). They are read when the server first connects.

| `SCOM_USERNAME` | `SCOM_PASSWORD` | Result |
|---|---|---|
| set, `DOMAIN\user` | set | Connects as that account. |
| set | not set | No connect is attempted. The tool returns `isConnected: false` naming `SCOM_PASSWORD` as missing. |
| not set | set | No connect is attempted. The tool returns `isConnected: false` naming `SCOM_USERNAME` as missing. |
| not set | not set | Uses the entry named by `SCOM_CREDENTIAL_TARGET` when explicitly configured. A missing explicit target returns an error, even when explicitly named `cookdown-scom-mcp`. With no explicit target, the host uses the default `cookdown-scom-mcp` entry if present and falls back to the Windows process account if it is absent. |

`SCOM_USERNAME` must be in `DOMAIN\user` form. Without a `\` the tool returns an error asking for that form and does not echo the value. The password is never logged or returned.

The identity the tool reports is the one SCOM gives for the session, not `SCOM_USERNAME` and not the process account.

The connection is opened on the first call and reused by later calls. A failed connect is not kept: the next call tries again, so each call with a wrong password is one failed logon for that account. For dropped connections, see [connection recovery](../028-connection-recovery/proof.md).

## What `scom_test_connection` returns

See [the contract](contracts/scom_test_connection.md) for the input, the output fields, and the configuration messages and their order.

## Domain handoff

The SDK calls used, the target, the expected output and the likely trap are in the spec's [Domain handoff](spec.md#domain-handoff). What is out of scope for this story is in the spec's [Out of scope](spec.md#out-of-scope).

## Verification

- [test-connection-happy.ps1](tests/test-connection-happy.ps1)
- [test-connection-wrong-password.ps1](tests/test-connection-wrong-password.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.

The wrong-password check does not establish recovery after credentials change in the same process.
