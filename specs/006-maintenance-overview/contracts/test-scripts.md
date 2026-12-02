# Contract: story 006 scripts

**Reader**: the author of the two test scripts and the fixture script. Requirements are in the [spec](../spec.md) (FR-010, FR-011).

## Local files (git-ignored, under `tests/fixtures/local/`)

`maintenance-fixture-targets.json` is written by hand once per lab:

```json
{ "recursiveComputer": "SQL01.scomlab.test", "oneLevelComputer": "AGENT02.scomlab.test" }
```

`expected-maintenance.json` is written only by the fixture script, from SCOM's read-back:

```json
{
  "comment": "Cookdown story 006 fixture",
  "windowsEndUtc": "2026-11-18T16:02:10.000Z",
  "recursive": { "computer": "SQL01.scomlab.test", "id": "<guid>", "hostedObjectId": "<guid>" },
  "oneLevel": {
    "computer": "AGENT02.scomlab.test", "id": "<guid>", "clearObjectId": "<guid>",
    "comments": "Cookdown story 006 fixture", "scheduledEndTime": "2026-11-18T16:02:10.000Z"
  },
  "flaggedTotal": 36
}
```

`windowsEndUtc` is the earlier of the two windows' scheduled ends.

## Fixture script: `Set-MaintenanceFixture.ps1`

It runs inside `tools/scom/Invoke-ScomPowerShell.ps1` (see the [quickstart](../quickstart.md#step-0-set-up-the-fixture-and-run-the-lab-check)).

| Parameter | Meaning |
|---|---|
| `-ManagementServer` (required) | Server for `New-SCOMManagementGroupConnection` |
| `-AllowLabWrite` (switch) | Required to start or end any window; without it the script stops before connecting |
| `-End` (switch) | Ends this fixture's windows (Recursive on A, OneLevel on B), only where the window's comment is the fixture comment |

Steps, all stopping with exit code 1 and a reason on the first failure:

1. **Guards.** Check the guards from [research R9](../research.md#r9-guards-in-the-fixture-script). None of them writes anything.
2. **Reuse or start.** For each computer:
   - if it has a fixture window with at least 60 minutes left, keep it;
   - if it is clear, start a two-hour window, Recursive on A and OneLevel on B ([R8](../research.md#r8-the-fixture-script-uses-the-sdk-method-not-start-scommaintenancemode));
   - otherwise stop.
3. **Validate.** Poll for up to 60 seconds until:
   - A, A's operating system and B are flagged;
   - B's operating system is clear;
   - B's window has the fixture comment and an end within one second of the end that was sent;
   - the flagged total from the same criteria is at least 3 and below 200.
4. **Record.** Write `expected-maintenance.json`, then print it.

## Shared rules for both tests

Both tests follow story 005's pattern:
- Each takes `-Profile` (required) and calls `tests/Invoke-McpTest.ps1` unchanged, with the one tool `scom_list_maintenance`.
- Each decides only from the harness summary's structured result, prints one pass or fail line per assertion, and exits 0 only when every assertion holds.

Before starting Claude Code, each exits non-zero when:
- `expected-maintenance.json` is missing or lacks a key;
- `windowsEndUtc` is less than 15 minutes from now.

A passing run writes its redacted summary to `specs/006-maintenance-overview/tests/results/<test>.json`.

## Happy path: `test-maintenance-happy.ps1`

One call with `limit` 200. Assert:
- exactly one tool call, no MCP error, no `error`;
- `truncated` is false and `total` equals the number of `objects`;
- every row has an `id` and either a `window` or `windowFound: false`;
- the row with `oneLevel.id` has `windowFound: true`, `window.comments` equal to `oneLevel.comments`, and `window.scheduledEndTime` within one second of `oneLevel.scheduledEndTime`;
- rows with `recursive.id` and `recursive.hostedObjectId` are both present;
- no row has `oneLevel.clearObjectId`.

## Over limit: `test-maintenance-over-limit.ps1`

One call with `limit` 2. Assert:
- exactly one tool call, no MCP error, no `error`;
- `limit` is 2, there are exactly 2 `objects`, `truncated` is true and `total` is at least 3;
- the 2 rows' `maintenanceLastModified` values are present and do not increase.
