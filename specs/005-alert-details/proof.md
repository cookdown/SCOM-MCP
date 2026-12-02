# Proof: explain one alert (story 005)

**Reader**: the developer, or the agent running the build, who needs to use `scom_get_alert` or re-run its tests. The [spec](spec.md) holds the domain handoff and the out-of-scope list.

## What you can now do

From an MCP client, call `scom_get_alert` with one alert's GUID. The result says:

- what the alert is: its formatted name and description, severity, priority, resolution state (named), times, repeat count and owner;
- which object raised it, with the host computer and the object's class;
- which monitor or rule raised it, with that workflow's management pack and whether the pack is sealed;
- the trigger context as SCOM's raw XML, capped at `AlertContext.MaximumLength` characters and flagged by `context.truncated`.

A GUID that is no alert returns `error: "No alert has ID <id>."`. See [the tool contract](contracts/scom_get_alert.md).

## Setup

1. Record the two fixture alerts in `tests/fixtures/local/expected-alert-details.json` ([criteria and format](../../tests/fixtures/README.md#alert-details)).
2. Use the MCP test profile `test-lab-mcp` from story 002.

## Run it

Follow the [quickstart](quickstart.md):

```powershell
dotnet build -c Release
pwsh specs/005-alert-details/tests/test-alert-details-happy.ps1 -Profile test-lab-mcp
pwsh specs/005-alert-details/tests/test-alert-details-not-found.ps1 -Profile test-lab-mcp
```

The scripts need PowerShell 7.5 or later.

## Coverage limits

These were not exercised by the two checks:

- a context longer than the cap (both fixture contexts were under it);
- a workflow that no longer exists;
- a source class that cannot be read;
- a source with no computer;
- a resolution state code not in the catalogue;
- a malformed `id`;

## Verification

- [test-alert-details-happy.ps1](tests/test-alert-details-happy.ps1)
- [test-alert-details-not-found.ps1](tests/test-alert-details-not-found.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.
