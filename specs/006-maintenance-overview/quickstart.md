# Quickstart: the story 006 lab runs

**Reader**: whoever runs this story's proof, by hand or as the agent running the build. This is the run procedure only. Keep run results local. See [verification guidance](proof.md) for the retained checks.

## Before you start

- The test machine from stories 001 to 005, with the SCOM Operations console installed, PowerShell 7.5 or later, Claude Code signed in, and network access to the lab.
- The lab account B profile at `.claude/scom-test-lab-mcp.json`.
- `tests/fixtures/local/maintenance-fixture-targets.json` naming SQL01 and AGENT02 ([contract](contracts/test-scripts.md#local-files-git-ignored-under-testsfixtureslocal)).
- Note the UTC start time for the time record.

## Step 0: set up the fixture and run the lab check

This step writes to the lab. It puts SQL01 and AGENT02 into maintenance for two hours. Run it on demand only, never from a build.

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\006-maintenance-overview\tests\Set-MaintenanceFixture.ps1 -ManagementServer <management server> -AllowLabWrite }
```

1. The script exits 0 and prints `expected-maintenance.json`. Any non-zero exit names the failed guard or check. A failure to start or read back maintenance is the spec's first blocking condition.
2. **R1 lab check**: in the same launcher, run the scan criteria from [research R1](research.md#r1-the-scan-every-flagged-object-default-query-options) and confirm that every row has `InMaintenanceMode` true and a non-null `MaintenanceModeLastModified`. Record the outcome and the `Kind` in research R1.

Keep scratch output local.

## Step 1: build

```powershell
dotnet build -c Release
```

## Step 2: happy path

```powershell
pwsh specs/006-maintenance-overview/tests/test-maintenance-happy.ps1 -Profile test-lab-mcp
```

It should exit 0 and write `tests/results/test-maintenance-happy.json`. See the [assertions](contracts/test-scripts.md#happy-path-test-maintenance-happyps1).

## Step 3: over limit

```powershell
pwsh specs/006-maintenance-overview/tests/test-maintenance-over-limit.ps1 -Profile test-lab-mcp
```

It should exit 0 and write `tests/results/test-maintenance-over-limit.json`. See the [assertions](contracts/test-scripts.md#over-limit-test-maintenance-over-limitps1).

If either script refuses to start because the windows end within 15 minutes, run step 4 (`-End`), then step 0 again. Step 0 reuses a fixture window only when it has at least 60 minutes left. Otherwise it stops without writing.

## Step 4: clean up

End the fixture windows once both results are saved locally:

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\006-maintenance-overview\tests\Set-MaintenanceFixture.ps1 -ManagementServer <management server> -AllowLabWrite -End }
```

Note the UTC end time for the time record.
