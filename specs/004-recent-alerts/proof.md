# Proof: list recent alerts (story 004)

**Reader**: the developer, or the agent running the build, who needs to use `scom_list_recent_alerts` or re-run its tests. The [spec](spec.md) holds the domain handoff and the out-of-scope list.

## What you can now do

From an MCP client, call `scom_list_recent_alerts` to get the alerts raised at or after a UTC time, newest raised first, at most `limit` of them. Each alert comes with its resolution state's code and name, and the result has a `truncated` flag. `since` defaults to 24 hours ago and `limit` to 25, with a maximum of 200. See [the tool contract](contracts/scom_list_recent_alerts.md).

"Recent" means time raised, never last modified. SCOM's alert readers return rows newest last-modified first, so the tool counts the window first. If the window holds more than `limit` alerts, it narrows to the latest whole second that still holds at least `limit`, reads only from there, and sorts in memory ([research R1, R2](research.md#r1-both-alert-readers-return-rows-by-last-modified-time-not-time-raised)).

## Setup

1. Record story 003's custom state in `tests/fixtures/local/expected-resolution-state.json`.
2. Choose the four alert roles and save them with the window start in `tests/fixtures/local/expected-recent-alerts.json`. The fixture guide covers selection criteria, input formats and migration. [SCOM test fixtures](../../tests/fixtures/README.md)
3. Use the MCP test profile `test-lab-mcp` from story 002.

## Run it

Follow the [quickstart](quickstart.md):

```powershell
dotnet build -c Release
pwsh specs/004-recent-alerts/tests/test-recent-alerts-happy.ps1 -Profile test-lab-mcp
pwsh specs/004-recent-alerts/tests/test-recent-alerts-over-limit.ps1 -Profile test-lab-mcp
```

The scripts need PowerShell 7.5 or later, because `ConvertFrom-Json -DateKind` first appears there. On 7.0 to 7.4 they stop with a `FAIL configuration` line.

## Verification

- [test-recent-alerts-happy.ps1](tests/test-recent-alerts-happy.ps1)
- [test-recent-alerts-over-limit.ps1](tests/test-recent-alerts-over-limit.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.

A changing alert population can invalidate the fixture bracket between the count and the read.
