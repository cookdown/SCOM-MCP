# Tasks — 006 What's in maintenance now

**Spec** [spec.md](spec.md) · **Plan** [plan.md](plan.md) · **Research** [research.md](research.md) · **Contracts** [tool](contracts/scom_list_maintenance.md), [scripts](contracts/test-scripts.md) · **Run guide** [quickstart.md](quickstart.md)

**Where to build**: a Windows machine with the following:
- the SCOM 2022 Operations console installed, for the SDK and the `OperationsManager` module;
- network access to the lab management group;
- PowerShell 7.5 or later, the .NET SDK, and Claude Code signed in.

Before starting, confirm that `.claude/scom-test-lab-mcp.json` (the lab account B profile) exists. If it is missing, stop and ask the owner.

`tests/fixtures/local/maintenance-fixture-targets.json` must also exist, naming `SQL01.scomlab.test` as `recursiveComputer` and `AGENT02.scomlab.test` as `oneLevelComputer` ([contract](contracts/test-scripts.md#local-files-git-ignored-under-testsfixtureslocal)). If it is missing, create it with those values; the owner approved both computers.

**Lab writes**: T001 and T006 put SQL01 and AGENT02 into maintenance, or take them out, under the owner's standing approval for this story. Nothing else in this story writes to SCOM. Never run the fixture script from a build or a test script.

**Sequencing**: The fixture's windows are open only while story 006 itself is being built or updated: they are started at the beginning of that work and ended before it finishes. No other story's scripts run while they are open, and story 006's scripts are not part of any other story's re-runs unless that story changes the maintenance area (FR-011). Do not run any other story's scripts between T001 and T006.

**Time record**: write the UTC time when each task starts and ends; T006 copies them into the proof.

**Order**: T001 → T002 → T003 → T004 → T005 → T006. Each depends on the one before. T002 and T003 touch different files, but T003's assertions depend on T002's exact result shape, so keep them in order.

## User Story 1 — See what is in maintenance now

- [X] T001 [US1] *(2026-11-18 23:09Z–23:12Z)* Write the fixture script `specs/006-maintenance-overview/tests/Set-MaintenanceFixture.ps1`, then set up the fixture and settle research R1, all before any product code.
  - **The script** follows the [fixture-script contract](contracts/test-scripts.md#fixture-script-set-maintenancefixtureps1) and research [R8](research.md#r8-the-fixture-script-uses-the-sdk-method-not-start-scommaintenancemode) and [R9](research.md#r9-guards-in-the-fixture-script).
    - It is Windows PowerShell 5.1-compatible, because it runs inside `tools/scom/Invoke-ScomPowerShell.ps1`. Its parameters are `-ManagementServer` (required), `-AllowLabWrite` and `-End`.
    - **Connecting:** `New-SCOMManagementGroupConnection -ComputerName $ManagementServer`, then `$mg = Get-SCOMManagementGroup`.
    - **Computers:** read them with `Get-SCOMClass -Name Microsoft.Windows.Computer | Get-SCOMClassInstance` filtered on `DisplayName`.
    - **Operating systems:** read each computer's operating system with `Get-SCOMClass -Name Microsoft.Windows.OperatingSystem | Get-SCOMClassInstance`, filtered on `Path` equal to the computer's name.
    - **Guards**, each exiting 1 with a reason before any write:
      - `-AllowLabWrite` is missing;
      - the targets file is missing or a key is empty;
      - a target is in `Get-SCOMManagementServer` (gateways included);
      - a target is in maintenance with a comment other than `Cookdown story 006 fixture`.
    - **Reuse or start:** if a target already has the fixture comment and at least 60 minutes left, reuse it. If it is clear, call `$computer.ScheduleMaintenanceMode([DateTime]::UtcNow, $endUtc, [Microsoft.EnterpriseManagement.Monitoring.MaintenanceModeReason]::PlannedOther, 'Cookdown story 006 fixture', $depth)`, with `$endUtc = [DateTime]::UtcNow.AddHours(2)`, `Recursive` for `recursiveComputer` and `OneLevel` for `oneLevelComputer`.
    - **Validate:** poll every 2 seconds for up to 60 seconds until every check in the contract holds. The flagged total comes from `$mg.GetPartialMonitoringObjects([Microsoft.EnterpriseManagement.Monitoring.MonitoringObjectGenericCriteria]"InMaintenanceMode = 'True'").Count`. On timeout, exit 1 naming the failed check.
    - **Record:** write `tests/fixtures/local/expected-maintenance.json` in the contract's shape, with times as UTC ISO 8601 ending in `Z` (window times are `Kind = Unspecified` and are labelled UTC, not converted), then print it.
    - **`-End`:** call `StopMaintenanceMode([DateTime]::UtcNow, $depth)` with the same depth on each target whose current window has the fixture comment, and touch nothing else.
  - **Run it** as in [quickstart step 0](quickstart.md#step-0-set-up-the-fixture-and-run-the-lab-check), with the management server from the lab profile. It must exit 0. If it cannot start or read back maintenance, stop and record `blocked` (the spec's first blocking condition).
  - **R1 lab check:** in the same launcher, run the scan criteria and confirm that every row has `InMaintenanceMode` true and a non-null `MaintenanceModeLastModified`. Record under "R1" in `research.md`:
    - the row count;
    - whether every timestamp was present;
    - the timestamps' `Kind`;
    - that SQL01's hosted operating system was among the rows.

    A null timestamp is the spec's third blocking condition.

  Keep scratch output local. Commit the fixture script and `research.md` together.

- [X] T002 [US1] *(2026-11-18 23:12Z–23:13Z)* Implement `scom_list_maintenance` as in the [tool contract](contracts/scom_list_maintenance.md) and [plan](plan.md#approach), then run `dotnet build -c Release` with no new warnings.
  1. **Core**, in a new folder `src/Cookdown.Scom.Mcp.Core/Maintenance/`: add `MaintenanceObjectList.cs`, `MaintenanceObject.cs`, `MaintenanceClassRef.cs` and `MaintenanceWindowInfo.cs`.
     - They are immutable classes with constructor-set, get-only properties and XML doc comments in the style of `Alerts/RecentAlertList.cs`, with members exactly as in the contract's Types table, nullable where it marks `?`.
     - `MaintenanceObjectList` holds `public const int DefaultLimit = 25;` and `public const int MaximumLimit = 200;`, each documented as "the one definition (owner's value, product policy)".
     - Every `DateTime` is `DateTimeKind.Utc`.
     - `MaintenanceObject.MaintenanceLastModified`'s doc comment says it is when the object's maintenance last changed, not when it went into maintenance.
  2. **Adapter**:
     - Add `src/Cookdown.Scom.Mcp.Adapter/Operations/Maintenance/IMaintenanceOperations.cs` (`public interface IMaintenanceOperations : IOperations` with `MaintenanceObjectList GetObjectsInMaintenance(int limit);`, documented "state, never cached; limit from 1 to MaximumLimit").
     - Add `MaintenanceOperations.cs` (`internal sealed class MaintenanceOperations : BaseManagementGroupOperation, IMaintenanceOperations`).
     - In `src/Cookdown.Scom.Mcp.Adapter/Connection/ManagementGroupConnection.cs`, add `private readonly Lazy<IMaintenanceOperations> _maintenance` and `public IMaintenanceOperations Maintenance => _maintenance.Value;`, the same way `Alerts` is done.

     `GetObjectsInMaintenance` works as follows:
     - Throw `ArgumentOutOfRangeException` when `limit` is outside 1 to `MaintenanceObjectList.MaximumLimit`.
     - **Scan:** `Connection.Group.EntityObjects.GetObjectReader<PartialMonitoringObject>(new MonitoringObjectGenericCriteria("InMaintenanceMode = 'True'"), new ObjectQueryOptions())`. Hold the criteria text in one private constant. Enumerate every row into a list, then dispose the reader if it is `IDisposable`. `total` is the list's count ([R1](research.md#r1-the-scan-every-flagged-object-default-query-options)).
     - **Sort:** `MaintenanceModeLastModified` descending (null last), then `DisplayName` with `StringComparer.Ordinal`, then `Id`. Take `limit` ([R2](research.md#r2-order-and-cut)).
     - **Per returned row:**
       - `GetMaintenanceWindow()`. `ObjectNotFoundException` sets `WindowFound = false` and `Window = null`.
       - `Reason` is `window.Reason.ToString()`.
       - `Comments` is null when empty ([R3](research.md#r3-the-window-read)).
       - `Path` is null when empty.
     - **Class:** the class ID is `LeastDerivedNonAbstractMonitoringClassId`. Look up each distinct ID once per call through a local `Dictionary<Guid, string?>` filled by `Connection.Group.EntityTypes.GetClass(id).DisplayName`; `null` or `ObjectNotFoundException` stores null ([R4](research.md#r4-the-class-name)).
     - **Times:** pass every time through a private `AsScomUtc` with the same rule as `AlertOperations.AsScomUtc`: Unspecified → `SpecifyKind(Utc)`, Local → `ToUniversalTime()`, Utc kept ([R5](research.md#r5-times)).
     - Cache nothing.

     Do not change `AlertOperations`.
  3. **Host**: add `src/Cookdown.Scom.Mcp.Host/Tools/MaintenanceTools.cs` with `MaintenanceListResult` (`limit`, `total`, `truncated`, `objects`, `error`; `JsonPropertyName`; omitted when null, like `RecentAlertsResult`) and a `[McpServerToolType] public sealed class MaintenanceTools` that takes `IAuthorisedScomConnection` by constructor.
     - The tool method has the contract's listing: `Name = "scom_list_maintenance"`, `Title = "List objects in maintenance"`, `ReadOnly = true`, `Idempotent = true`, `OpenWorld = false`, `UseStructuredContent = true`. It has the contract's fixed description and one optional `int? limit = null` parameter whose `[Description]` is `Optional. Most objects to return, 1 to 200. Default: 25.`
     - `limit ?? MaintenanceObjectList.DefaultLimit`. Outside 1 to `MaximumLimit`, return `error: $"limit must be from 1 to {MaintenanceObjectList.MaximumLimit}."` without calling SCOM.
     - Otherwise call `_connection.UseManagementGroup(c => c.Maintenance.GetObjectsInMaintenance(limitValue))`.
     - Catch the missing-SDK case and other exceptions exactly as `AlertTools.ListRecentAlerts` does.

  Confirm that `WithToolsFromAssembly()` registers the new tool without a `Program.cs` change. Commit Core, Adapter and Host together as one code commit.

- [X] T003 [US1] *(2026-11-18 23:13Z–23:14Z)* Write the two test scripts as in the [test-script contract](contracts/test-scripts.md), modelled on `specs/005-alert-details/tests/test-alert-details-happy.ps1` for structure:
  - `-Profile` parameter, the PowerShell 7.5 check, configuration checks before the harness, the `tests/Invoke-McpTest.ps1` call with `-Tool scom_list_maintenance`, one `PASS` or `FAIL` line per assertion, and `tests/Save-McpTestResult.ps1` on success.

  Both scripts read `tests/fixtures/local/expected-maintenance.json`. Before starting Claude Code, each exits 1 when the file or a contract key is missing, or when `windowsEndUtc` is less than 15 minutes from now, saying to re-run the fixture script.
  - `specs/006-maintenance-overview/tests/test-maintenance-happy.ps1` prompts for one call with `limit` 200 and prints the [happy-path assertions](contracts/test-scripts.md#happy-path-test-maintenance-happyps1). IDs are compared case-insensitively, and the scheduled end within one second.
  - `specs/006-maintenance-overview/tests/test-maintenance-over-limit.ps1` prompts for one call with `limit` 2 and prints the [over-limit assertions](contracts/test-scripts.md#over-limit-test-maintenance-over-limitps1).

  Commit the two scripts in their own commit, separate from the code.

- [X] T004 [US1] *(2026-11-18 23:14Z–23:15Z)* Prove both paths against the lab, following [quickstart steps 1 to 3](quickstart.md#step-1-build):
  1. If `windowsEndUtc` is within 15 minutes, re-run the fixture script first (quickstart step 0).
  2. `pwsh specs/006-maintenance-overview/tests/test-maintenance-happy.ps1 -Profile test-lab-mcp` exits 0 and writes `specs/006-maintenance-overview/tests/results/test-maintenance-happy.json`.
  3. `pwsh specs/006-maintenance-overview/tests/test-maintenance-over-limit.ps1 -Profile test-lab-mcp` exits 0 and writes `specs/006-maintenance-overview/tests/results/test-maintenance-over-limit.json`.

  A `FAIL` is fixed in the code (back to T002) or recorded as `disproved`. Don't weaken an assertion. If a blocking condition from the spec's Stop condition appears, stop and record it as `blocked`. Keep the new result files local.

- [X] T005 [US1] *(2026-11-18 23:15Z–23:16Z)* Add the fixture definition and record the verdict:
  1. Add a "Maintenance overview" section to `tests/fixtures/README.md` in the style of "Alert details". It covers:
     - the objects (SQL01 Recursive with its operating system, AGENT02 OneLevel, AGENT02's operating system clear) and the sequencing rule: the windows are open only during story 006 work, never while other stories' scripts run;
     - both local files and their shapes;
     - the fixture-script commands from the quickstart, with the note that it is a lab write run on demand only;
     - the request and the expected result.

     Link the spec.
  2. Write `specs/006-maintenance-overview/proof.md` covering:
     - the verdict, with the commands used;
     - the SDK reads used (the scan and the window read) and the R1 outcome;
     - how the fixture was set up (script run, reuse or start, flagged total);
     - the exact model and Claude Code version from the result summaries, and the effective identity from the latest `scom_test_connection` result;
     - the number of window reads made in each run (equal to the rows returned);
     - every SC-003 case marked unverified;
     - the UTC times from every task.

     It links to the spec for the handoff and out-of-scope list rather than repeating them.
  3. Add a terse `docs/006-maintenance-overview.md` in the style of `docs/005-alert-details.md`: what the operator can do, the verdict, the fewest steps to run it (fixture script, build, two tests), the material caveat (the unverified cases), and links to the proof, spec and contracts.
  4. Search the committed tree for the lab password without printing it, as story 005's T005 step 3 does, and record the date, what was searched and the hit count, which must be 0, in the proof.

  Commit the README section, proof and overview.

- [X] T006 [US1] *(2026-11-18 23:16Z–23:17Z)* End the fixture windows with quickstart step 4 (`Set-MaintenanceFixture.ps1 ... -AllowLabWrite -End`). Confirm in the same launcher that SQL01 and AGENT02 report `InMaintenanceMode` false. Add the end time to the proof's time record and commit it.

## Dependencies

All six tasks are sequential, as listed under **Order**. T004 needs the fixture from T001 still valid (more than 15 minutes left). T006 runs only after T004's results are saved locally.

## Parallel opportunities

None worth taking. This is one story with one owner, and each task feeds the next (constitution development workflow: parallel agents only for distinct ownership).

## Implementation strategy

This is the whole story and its MVP: T001 to T004 prove it, T005 records it, and T006 leaves the lab clean. Stop at the first blocking condition and record `blocked` rather than working around it (constitution Principle I).
