# Proof: what's in maintenance now (story 006)

**Reader**: the developer, or the agent running the build, who needs to use `scom_list_maintenance` or re-run its tests. The [spec](spec.md) holds the domain handoff and the out-of-scope list.

## What you can now do

From an MCP client, call `scom_list_maintenance` to see every object in the management group that is in maintenance now, one row per object. The rows include objects that are in maintenance only because a containing computer was put into Recursive maintenance. Each row gives:
- the object's ID, name, path and class;
- when its maintenance last changed;
- its current window: start, scheduled end, reason, comments, user and last change.

Rows come newest maintenance change first, at most `limit` of them (default 25, from 1 to 200). `total` counts every flagged object and `truncated` says whether more exist than were returned. See [the tool contract](contracts/scom_list_maintenance.md).

## Setup

1. Name the two fixture computers in `tests/fixtures/local/maintenance-fixture-targets.json`, then run the fixture script. This is a lab write, run on demand only. [Fixture guide](../../tests/fixtures/README.md#maintenance-overview)
2. Use the MCP test profile `test-lab-mcp` from story 002.

## Run it

Follow the [quickstart](quickstart.md):

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\006-maintenance-overview\tests\Set-MaintenanceFixture.ps1 -ManagementServer <server> -AllowLabWrite }
dotnet build -c Release
pwsh specs/006-maintenance-overview/tests/test-maintenance-happy.ps1 -Profile test-lab-mcp
pwsh specs/006-maintenance-overview/tests/test-maintenance-over-limit.ps1 -Profile test-lab-mcp
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\006-maintenance-overview\tests\Set-MaintenanceFixture.ps1 -ManagementServer <server> -AllowLabWrite -End }
```

The tests need PowerShell 7.5 or later. They refuse to start when the fixture windows end within 15 minutes.

## Coverage limits

These were not exercised by the two checks:
- a flagged object with no window (no row had `windowFound: false`);
- overlapping windows (only the first is returned);
- the server's time zone for window times (MT-TZ-01);
- an unreadable class;
- comments at SCOM's 1000-character limit;
- restricted-role identities;
- estates larger than the lab (34 flagged objects here);

## Verification

- [test-maintenance-happy.ps1](tests/test-maintenance-happy.ps1)
- [test-maintenance-over-limit.ps1](tests/test-maintenance-over-limit.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.
