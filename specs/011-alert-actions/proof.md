# Proof: list the actions for an alert (story 011)

**Reader**: the developer, or the agent running the build, who needs to use `scom_get_alert_actions` or re-run its tests. The [spec](spec.md) holds the domain handoff and the out-of-scope list.

## What you can now do

From an MCP client, call `scom_get_alert_actions` with one alert's GUID (`alertId`), and optionally `limit` (1 to 200, default 50). The result says what an operator can do next about that alert, and how:

- `update`: update it with `scom_update_alert`, with the fields that tool can change;
- `tasks`: the agent tasks for the alert's own object, without the three hidden `System.Health` tasks;
- for an alert raised by a monitor, `reset` and `recalculate`, with the monitor's current state and whether each is available, and the monitor's `diagnostics` and `recoveries`.

Every kind but `update` says `runWith: console`, with a fixed hint for where to do it in the Operations console. The tool runs nothing. A GUID that is no alert returns `No alert has ID <id>.` See [the tool contract](contracts/scom_get_alert_actions.md).

## Setup

1. Import the fixture pack `Cookdown.Lab.AlertActions` with lab setup's `Install-LabFixturePacks.ps1` (a lab write, [quickstart step 0](quickstart.md#step-0-the-fixture-pack-lab-write-l1)).
2. Make the fixture with `Set-AlertActionsFixture.ps1`, a lab write ([quickstart step 1](quickstart.md#step-1-the-object-and-the-alert-lab-writes-l2-to-l5)):
   - `-Phase Object` inserts the kept object `Cookdown.Lab.011.AlertActions` once.
   - `-Phase Alert` raises the alert once the object is 15 minutes old, or finds it while it stays open. Run it before each happy run.

   It writes `tests/fixtures/local/expected-alert-actions.json` ([criteria and format](../../tests/fixtures/README.md#alert-actions)). The not-found script also needs story 007's `expected-object-details.json`.
3. Use the MCP test profile `test-lab-mcp` from story 002.

## Run it

```powershell
dotnet build -c Release
pwsh specs/011-alert-actions/tests/test-alert-actions-not-found.ps1 -Profile test-lab-mcp
pwsh specs/011-alert-actions/tests/test-alert-actions-happy.ps1 -Profile test-lab-mcp
```

The scripts need PowerShell 7.5 or later.

## Coverage limits

These were not exercised by the checks:
- restricted roles, including a Read-Only Operator's `tasks` in `unavailable`, and task and group scope;
- aggregate and dependency monitors;
- an `Enabled` or `AutoResolve` value changed by an override;
- a monitoring level as a diagnostic's or recovery's `Enabled`, which no lab pack uses;
- the monitor cache beyond one call: a hit on a later call, an entry's expiry, `ClearCache()`, an entry left out of date by a pack import, and the cache-dirty flag set by a stale monitor entry. Each test and check starts a new server process, so each call starts cold;
- a monitor with no alert settings, whose `autoResolve` reads false;
- a disabled task: the fixture object has none, and DC01's 22 are all enabled;
- the alert's object being gone, and any other part failing into `unavailable`;
- a cut description;
- a malformed `alertId`, and an out-of-range `limit`;

## Verification

- [test-alert-actions-happy.ps1](tests/test-alert-actions-happy.ps1)
- [test-alert-actions-not-found.ps1](tests/test-alert-actions-not-found.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.
