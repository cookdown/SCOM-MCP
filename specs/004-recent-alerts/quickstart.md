# Quickstart: the story 004 lab runs

**Reader**: whoever runs this story's proof, by hand or as the agent running the build. This is the run procedure only. Keep run results local. See [verification guidance](proof.md) for the retained checks.

## Before you start

- The test machine from stories 001 to 003 with permission to run the built exe, the SCOM SDK, PowerShell 7.5 or later, Claude Code signed in, and network access to the lab.
- The lab account B profile at `.claude/scom-test-lab-mcp.json`.
- Select qualifying alerts and record their roles and the window start in `tests/fixtures/local/expected-recent-alerts.json`. The happy-path script also reads `expected-resolution-state.json` from that directory. [Fixture setup and migration](../../tests/fixtures/README.md)
- From the SCOM console, write down each fixture alert's time raised and last modified (SC-003), and check that fewer than 200 alerts were raised since the window start. If there are more, move the window start later and rebuild the fixture inside it.
- Note the start time for the time record.

## Step 1: build

```powershell
dotnet build -c Release
```

**Pass**: the build succeeds with no new warnings.

## Step 2: happy path

```powershell
pwsh specs/004-recent-alerts/tests/test-recent-alerts-happy.ps1 -Profile test-lab-mcp
```

**Pass**: exit 0, every assertion line `PASS`, and `specs/004-recent-alerts/tests/results/test-recent-alerts-happy.json` is written.

**Blocked**: if the result's `error` says the reader refused or could not return `TimeRaised` or `MonitoringObjectDisplayName`, that is the spec's blocking condition ([research R3](research.md#r3-the-read-the-partial-reader-with-two-columns-the-prototype-did-not-prove)). Record the message and stop for a scope decision.

**Fixture wrong**: if only the "fixture armed" line fails, the trap pair's last-modified order is the wrong way round. Modify trap older again and re-run.

## Step 3: over limit

Run soon after step 2, so the window has not changed much:

```powershell
pwsh specs/004-recent-alerts/tests/test-recent-alerts-over-limit.ps1 -Profile test-lab-mcp
```

**Pass**: exit 0, every assertion line `PASS`, and `specs/004-recent-alerts/tests/results/test-recent-alerts-over-limit.json` is written.

## Record

In `specs/004-recent-alerts/proof.md`:

- the verdict;
- the scripts used;
- each fixture alert's raised and last-modified times from the console, as offsets from the window start, showing the trap pair and the before-window alert met their conditions (SC-003);
- the SDK read used (the partial reader, or what replaced it after a scope decision) and how many alerts the happy path returned;
- the over-limit run's `rolesReturned` against the first two rows of the happy-path run, as an observation of FR-009, not a test result;
- the exact model and the Claude Code version, and the effective identity from the latest `scom_test_connection` run, since this tool does not report it;
- the spec's edge cases and unverified traps, listed as unverified;
- wall-clock, active and lab waiting time.

Then search the committed tree for the lab password and confirm it is not found (SC-004). Lab names, alert names, sources and IDs may appear.
