# Proof: list alert resolution states (story 003)

**Reader**: the developer, or the agent running the build, who needs to use `scom_list_resolution_states` or re-run its tests. The [spec](spec.md) holds the domain handoff and the out-of-scope list.

## What you can now do

From an MCP client, call `scom_list_resolution_states` to get every alert resolution state in the management group, built-in and custom, as `{ code, name, isSystem }` ordered by code. See [the tool contract](contracts/scom_list_resolution_states.md). The list is read once per connection and cached by the alert operations area.

The C# projects are now in folders with matching namespaces (spec FR-013). `scom_test_connection` is unchanged.

## Setup

1. Have a custom resolution state in the lab. In the SCOM console, go to Administration, Settings, Alerts, Alert Resolution States, and use a code from 1 to 254 that is not a built-in code.
2. Record the code and exact name in `tests/fixtures/local/expected-resolution-state.json`. [Fixture setup and migration](../../tests/fixtures/README.md#custom-resolution-state)
3. Use the MCP test profiles from story 002, `test-lab-mcp` and `lab-wrong-password`. `.claude/scom-lab.json` is a Claude Code `--settings` file, not an MCP profile, and the harness rejects it (see [story 002's proof](../002-mcp-test-harness/proof.md#create-a-profile)).

## Run it

Follow the [quickstart](quickstart.md):

```powershell
dotnet build -c Release
pwsh specs/001-mcp-studio-base/tests/test-connection-happy.ps1 -Profile test-lab-mcp            # regression
pwsh specs/001-mcp-studio-base/tests/test-connection-wrong-password.ps1 -Profile lab-wrong-password  # regression
pwsh specs/003-resolution-states/tests/test-resolution-states-happy.ps1 -Profile test-lab-mcp
pwsh specs/003-resolution-states/tests/test-resolution-states-wrong-password.ps1 -Profile lab-wrong-password
```

## Verification

- [test-resolution-states-happy.ps1](tests/test-resolution-states-happy.ps1)
- [test-resolution-states-wrong-password.ps1](tests/test-resolution-states-wrong-password.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.

These checks do not exercise a failed catalogue read after a successful connection or prove completeness under a restricted identity.
