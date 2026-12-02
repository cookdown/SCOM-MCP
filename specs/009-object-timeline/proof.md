# Proof: what happened to this object (story 009)

**Reader**: the developer, or the agent running the build, who needs to use `scom_get_timeline` or re-run its tests. The [spec](spec.md) holds the domain handoff and the out-of-scope list.

## What you can now do

From an MCP client, call `scom_get_timeline` with one alert's GUID (`alertId`) or one monitored object's GUID (`objectId`). The result is one list, newest first, of what happened to that object over a window:

- alerts raised and resolved, collected events, health changes of each object's top monitor, maintenance windows and task runs;
- by default for the object and everything it hosts (`children`: `hosting`, `containment` or `none`);
- over 24 hours by default (`hours`, 1 to 168), centred on the alert or ending now;
- with at most `limit` entries per source (50 by default, 1 to 200), and a summary per source saying whether it was `complete`, `cutShort`, `failed` or `timedOut`;
- with the target object, its host path and when SCOM first added it.

A GUID that is no object returns `error: "No object has ID <id>."`. See [the tool contract](contracts/scom_get_timeline.md).

## Setup

1. Have story 005's `tests/fixtures/local/expected-alert-details.json` in place (the not-found ID).
2. Make the fixture, a lab write ([quickstart step 1](quickstart.md)): `Set-TimelineFixture.ps1 -Phase Start -AllowLabWrite`, then `-Phase Finish -AllowLabWrite` once the 5-minute window has ended. Finish runs `Get-TimelineFixture.ps1`, which writes `tests/fixtures/local/expected-object-timeline.json` ([criteria and format](../../tests/fixtures/README.md#object-timeline)). The happy script refuses a fixture older than 12 hours.
3. Use the MCP test profile `test-lab-mcp` from story 002.

## Run it

```powershell
dotnet build -c Release
pwsh specs/009-object-timeline/tests/test-object-timeline-happy.ps1 -Profile test-lab-mcp
pwsh specs/009-object-timeline/tests/test-object-timeline-not-found.ps1 -Profile test-lab-mcp
```

The scripts need PowerShell 7.5 or later.

## Coverage limits

These were not exercised by the two checks:

- `containment`, `none`, a group target and a distributed-application target;
- an `objectId` window, and an alert older than half the window, where centring does not shift;
- `include` subsets, a cached repeat call, and a call that finds the connection down while state is cached;
- a source reaching its row limit, an event message being cut, and the object set reaching its cap. The events source was `cutShort` at its row limit in the happy run, but no assertion checks that behaviour;
- one maintenance window covering several objects, and a `maintenanceOngoing` entry;
- a source failing or timing out while the rest return;
- malformed inputs, and out-of-range `hours` and `limit`;
- a 7-day window reaching groomed data;
- restricted roles;
- a management server not at UTC+0;
- an alert whose object SCOM no longer has ([R2](research.md#r2-the-anchor-and-the-target));

## Verification

- [test-object-timeline-happy.ps1](tests/test-object-timeline-happy.ps1)
- [test-object-timeline-not-found.ps1](tests/test-object-timeline-not-found.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.
