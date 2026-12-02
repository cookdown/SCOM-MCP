# Quickstart — 028 · Connection recovery

**Reader**: the builder or reviewer running this story's checks. The [plan](plan.md#live-proof) says what each check asserts.

## Before you run

- Reserve exclusive access to the configured lab: checks 1 and 2 stop the lab's Data Access service.
- A Release build of this branch. Each check takes the runtime's file inventory when it starts, so the relay host refuses a build changed during the run, and records the host, Adapter and Core hashes in its result. Unlike story 020, no pre-frozen manifest is passed.
- The ignored lab profile (for example `.claude/scom-test-lab-fast-mcp.json`) with WinRM access to the management server as the profile's account.
- Visual Studio on the build machine (check 3).
- Claude Code's MCP tool timeout above 90 seconds.
- `Get-Service OMSDK, cshost` on the management server shows both running.

## Run

```powershell
pwsh -File specs/028-connection-recovery/tests/test-recovery-service-restart.ps1 -Profile test-lab-fast-mcp
```

```powershell
pwsh -File specs/028-connection-recovery/tests/test-recovery-service-stopped.ps1 -Profile test-lab-fast-mcp
```

```powershell
pwsh -File specs/028-connection-recovery/tests/test-recovery-disposed-group.ps1 -Profile test-lab-fast-mcp
```

Each exits 0 on pass and writes its summary to `specs/028-connection-recovery/tests/results/`. A failing run writes nothing there.

## Development check output

When running `tests/dev/dev-adapter-checks.ps1` or `tests/dev/dev-stdio-checks.ps1`, create the output directory before passing `-ResultPath`. From the repository root:

```powershell
$results = New-Item -ItemType Directory -Force specs/028-connection-recovery/tests/results
$adapterResult = Join-Path $results.FullName dev-adapter-checks.json
$stdioResult = Join-Path $results.FullName dev-stdio-checks.json
```

Use the corresponding path with its script on the configured lab. These development checks can stop the Data Access service.

## After

- `Get-Service OMSDK, cshost` on the management server shows both running, and an independent SDK connect succeeds. Verify service restoration before releasing the lab.
- No `devenv` started by check 3 is still running.
- Then rerun the earlier stories' scripts with fixtures brought up (plan, Regression).
