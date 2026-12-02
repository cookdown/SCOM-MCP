# Quickstart: running the two lab tests

**Reader**: whoever runs the acceptance example. This is the test procedure only. See [verification guidance](proof.md) for setup, prerequisites and coverage limits.

## Before you start

- A Windows machine where a newly built exe is allowed to run ([research R2](research.md#r2-defender-blocks-newly-built-executables-on-the-development-workstation)), with .NET Framework 4.8 and the SCOM SDK, and with network access to the lab management server. If none is available, record the story as `blocked` and stop.
- Windows account **A** to run Claude Desktop and the server under.
- Lab account **B**, a different account with SCOM rights. Write it in `SCOM_USERNAME` in a different letter case from its directory form (for example `LAB\Svc-McpTest` when the directory has `lab\svc-mcptest`).
- Note the start time for the time record.

## Build

```powershell
$env:SCOM_SDK_PATH = 'C:\Program Files\Microsoft System Center\Operations Manager\Console\SDK Binaries'   # or this machine's SDK folder
dotnet build -c Release
```

The build fails, with a message, if the SDK path is missing or if an SDK binary would reach the output.

## Register in Claude Desktop

In `claude_desktop_config.json`:

```json
{
  "mcpServers": {
    "scom": {
      "command": "<repo>\\src\\<host project>\\bin\\Release\\net48\\<exe>.exe",
      "args": ["--Scom:ManagementServer=<lab server>"],
      "env": { "SCOM_USERNAME": "<DOMAIN\\B in altered case>", "SCOM_PASSWORD": "<B's password>" }
    }
  }
}
```

Restart Claude Desktop, signed in as account A.

## Test 1: happy path (identity trap)

Ask Claude to call `scom_test_connection`.

**Pass** when all of these hold (fields per [the contract](contracts/scom_test_connection.md)):

- `isConnected` is `true`.
- `managementGroup` is the lab group's name.
- `identity` is account B, not account A.
- `identity` differs in letter case from what was typed in `SCOM_USERNAME`. If it matches exactly, record the identity check as **unverified**: the run cannot tell SCOM's answer from an echo.

## Test 2: failure path (wrong password)

Change `SCOM_PASSWORD` to a wrong value and restart Claude Desktop. Call `scom_test_connection` twice.

**Pass** when both calls return `isConnected: false` with an `error` carrying SCOM's reason, and the second call is answered by the same server process (no restart, no client error). This makes two failed logons for account B.

## Record

Keep the effective identity, both results, assertion outcomes and any run timings in ignored local output under `tests/.out/`. Exclude credentials. The [verification guide](proof.md) identifies the checks to repeat and their coverage limits.
