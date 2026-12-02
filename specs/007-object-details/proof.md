# Proof: explain one object (story 007)

**Reader**: the developer, or the agent running the build, who needs to use `scom_get_object` or re-run its tests. The [spec](spec.md) holds the domain handoff and the out-of-scope list.

## What you can now do

From an MCP client, call `scom_get_object` with one monitored object's GUID, for example an alert's `source.id`. The result says what the console's object view shows:

- who the object is: its display name, name, path and full name, its most-derived classes, and the object that hosts it;
- its health now in the console's words (`Healthy`, `Warning`, `Critical`, `Not monitored`), when that last changed, and the state of each of the top monitor's aggregates;
- whether it is available;
- whether it is in maintenance, with its current window in story 006's shape;
- the top monitor's latest health changes, newest first: by default 10, or `historyLimit` from 1 to 50, with `truncated` when more exist.

A part SCOM could not read is left out and listed in `unavailable` with the reason. A GUID that is no object returns `error: "No object has ID <id>."`. See [the tool contract](contracts/scom_get_object.md).

## Setup

1. Record the fixture object in `tests/fixtures/local/expected-object-details.json` with the [quickstart's step 0 probe](quickstart.md#step-0-record-the-fixture-and-run-the-lab-checks-before-any-code) ([criteria and format](../../tests/fixtures/README.md#object-details)).
2. Use the MCP test profile `test-lab-mcp` from story 002.

## Run it

Follow the [quickstart](quickstart.md):

```powershell
dotnet build -c Release
pwsh specs/007-object-details/tests/test-object-details-happy.ps1 -Profile test-lab-mcp
pwsh specs/007-object-details/tests/test-object-details-not-found.ps1 -Profile test-lab-mcp
```

The scripts need PowerShell 7.5 or later.

## Coverage limits

These were not exercised by the two checks:

- an object in maintenance, with a window, with the flag set but no window, and with overlapping windows (the fixture is not in maintenance, by owner decision);
- an object hosted by nothing;
- an object with more retained changes than the cap (the fixture has 8, under the default of 10);
- an object with no retained changes, or whose root state has no state row;
- an explicit `historyLimit`, and a `historyLimit` outside 1 to 50;
- a malformed `objectId`;
- a later read failing and being listed in `unavailable`;
- a management server not at UTC+0;

## Verification

- [test-object-details-happy.ps1](tests/test-object-details-happy.ps1)
- [test-object-details-not-found.ps1](tests/test-object-details-not-found.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.
