# Research — 006 What's in maintenance now

**Reader**: the implementer of `scom_list_maintenance` and its fixture script. Each item gives the decision, the evidence and what was rejected. Items marked **lab check** are confirmed against the lab with `tools/scom/Invoke-ScomPowerShell.ps1` before code is written. Scratch output stays local, and only the outcome is recorded here.

**Offline evidence (2026-11-18)**: decompiled SCOM 2022 console SDK and `OperationsManager` module, 10.22.10118.0 (`C:\Program Files\Microsoft System Center\Operations Manager\Console\SDK Binaries`, `…\Powershell\OperationsManager\OM10.Commands`). There was no connection. Prior lab evidence comes from the prototype's validated operations, summarised in prototype design notes (`maintenance-operations-table.md`).

## R1 The scan: every flagged object, default query options

**Decision**: `Group.EntityObjects.GetObjectReader<PartialMonitoringObject>(new MonitoringObjectGenericCriteria("InMaintenanceMode = 'True'"), new ObjectQueryOptions())`. Every row is enumerated and the reader is disposed inside the callback. `total` is the number of rows read.

**Evidence**:
- `MonitoringObjectGenericCriteria` derives from `EnterpriseManagementObjectGenericCriteria`, so it fits the reader overload. `InMaintenanceMode` and `MaintenanceModeLastModified` are on its list of special properties.
- The base generic criteria rejects `InMaintenanceMode`, and a bare `true` throws when the criteria is built. `'True'` and `1` work, and `= 'False'` matches nothing (prototype C08, runtime).
- `PartialMonitoringObject` exposes `Id`, `DisplayName`, `Path`, `InMaintenanceMode`, `MaintenanceModeLastModified` (`DateTime?`), `LeastDerivedNonAbstractMonitoringClassId` and `GetMaintenanceWindow()`.
- `new ObjectQueryOptions()` defaults to `DefaultPropertyRetrievalBehavior.None` (no class-specific properties) and `NonBuffered`. Prototype C23 read `MaintenanceModeLastModified` from a `PartialMonitoringObject` loaded with the same default options.

**Lab check**: run the same criteria in PowerShell, `$mg.GetPartialMonitoringObjects([Microsoft.EnterpriseManagement.Monitoring.MonitoringObjectGenericCriteria]"InMaintenanceMode = 'True'")`, against the fixture. Every row must have `InMaintenanceMode` true and a non-null `MaintenanceModeLastModified`, and its `Kind` is recorded. If the timestamp is null on scan rows, that is the spec's third blocking condition.

**Lab check outcome (2026-11-18 23:12Z, account B on SCOMLAB, fixture up)**: passed.
- Through `GetObjectReader<PartialMonitoringObject>` with the criteria above and `new ObjectQueryOptions()` (`None`, `NonBuffered`), the scan returned **34 rows**. That equals the fixture script's flagged total.
- Every row has `InMaintenanceMode` true and a non-null `MaintenanceModeLastModified` with `Kind = Unspecified`.
- SQL01's hosted operating system and AGENT02 are among the rows; AGENT02's operating system is not.
- The rows span 24 distinct classes. Three have no `Path`, among them the computer AGENT02.
- **Ties**: `MaintenanceModeLastModified` takes only two values. The 33 rows from the Recursive start on SQL01 share one timestamp, and AGENT02's is 53 ms later. The display-name and ID tie-breaks (R2) therefore decide the order within SQL01's rows.
- The returned reader is `ObjectReaderGenericCriteriaAndClass<T>` and is **not** `IDisposable`, so there is nothing to dispose.
- One `GetMaintenanceWindow()` call took 9 ms. The window's times are `Kind = Unspecified`, and `User` identifies the account that created the window.

**Rejected**:
- `MaxResultCount = limit + 1` (C08's bound): the owner chose most-recently-changed-first, which needs the whole flagged set.
- A server-side sort through `AddSortProperty`: no sortable property for `MaintenanceModeLastModified` was found, and sorting in memory over the flagged set is cheap.
- The full sweep used by `Get-SCOMMaintenanceMode` with no `-Instance` (`Id like '%'` over every object, then one window read each): this is the spec's likely mistake.

## R2 Order and cut

**Decision**: sort the scanned rows in the Adapter by:
1. `MaintenanceModeLastModified`, newest first, with null last;
2. then `DisplayName`, ordinal;
3. then `Id`.

Then take the first `limit`. `truncated` is `total > rows`.

**Evidence**: the spec (FR-004, owner decision). Ordinal comparison gives the same order on every machine.

## R3 The window read

**Decision**: `GetMaintenanceWindow()` once on each of the first `limit` rows. `ObjectNotFoundException` gives `windowFound: false` with no `window` (FR-006). How each field is mapped:
- `StartTime`, `ScheduledEndTime` and `LastModified` are written as UTC (R5).
- `Reason` is written as the enum name (`Reason.ToString()`).
- `Comments` and `User` are passed through as SCOM's data.

**Evidence**:
- `MaintenanceWindow` has `MonitoringObjectId`, `StartTime`, `ScheduledEndTime`, `EndTime?`, `Reason` (`MaintenanceModeReason`), `Comments`, `User` and `LastModified`.
- `GetMaintenanceWindow()` calls `IAdministrationService.GetMaintenanceModeInfoCurrent(Id)`. It throws `ObjectNotFoundException` when the list is empty and returns `list[0]` otherwise, so with overlapping windows only the first is seen. That limit is accepted and listed as unverified.
- The SDK has no bulk window read.
- SCOM stores at most 1000 characters of comments (prototype C25), so no extra cap is applied.

**Rejected**: `GetMaintenanceWindowHistory()`, which is `[Obsolete]`, reads the whole history and is out of scope.

## R4 The class name

**PR 21 amendment, 2026-12-02.** Fetch the distinct class IDs on the returned page through a single `EntityTypes.GetClasses(ICollection<Guid>)` call. An empty page skips the lookup. On SCOMLab, a batch of 24 class IDs returned the same display names as 24 individual `GetClass` calls. A batch containing a valid and an unknown ID returned only the valid class, so dictionary misses preserve the ID-only output. This saves SDK calls and keeps labels scoped to the current request. The native probe used already loaded class metadata. The populated SCOMLab comparison below measures the whole tool call.

The ending-soon filter still needs the current window for each flagged object matching the name criterion to determine the total and earliest end time. R3 records why that read is per object. The ordinary list continues to read windows only for the returned page.

**Decision**: the class ID is `LeastDerivedNonAbstractMonitoringClassId`. Each distinct class ID is looked up once per call with `Group.EntityTypes.GetClass(Guid)`, kept in a dictionary local to the call. `ObjectNotFoundException` leaves `displayName` out. Nothing is cached on the connection.

**Evidence**: story 005 reads classes the same way and caches nothing ([005 research R3, R4](../005-alert-details/research.md)). A Recursive start flags many objects of a few classes, so looking each class up once per call saves repeated calls without adding a cache (Principle V).

**Build note (2026-11-18)**: `LeastDerivedNonAbstractMonitoringClassId` is marked `[Obsolete]` in this SDK, with the message "Use this.LeastDerivedNonAbstractManagementPackClassId". Warnings are errors here, so the code reads `LeastDerivedNonAbstractManagementPackClassId`. It is the same class ID.

**Rejected**: a connection-level class cache. The spec allows one (FR-009), but this story has no measured need.

### Populated SCOMLab timing

On 2 December 2026 seven synthetic fixture objects across four classes had active OneLevel windows. Six ended 38–43 minutes after setup and one ended after 90 minutes. The one-hour filter therefore had a known set of six matches among seven candidates. All four query shapes returned identical ordered object and window details on merged main (`997b563`) and the PR host (`206226f`), including class labels, scheduled ends and setters. Each build reported the expected total and truncation flag on every sample.

| Request | Returned / matching | Main median | PR 21 median |
| --- | ---: | ---: | ---: |
| Plain list, limit 5 | 5 / 7 | 67.88 ms | 68.78 ms |
| Ending within one hour, limit 5 | 5 / 6 | 78.40 ms | 82.98 ms |
| Plain list, limit 200 | 7 / 7 | 79.36 ms | 77.96 ms |
| Ending within one hour, limit 200 | 6 / 6 | 82.61 ms | 78.71 ms |

Each median uses 16 warm stdio calls from the same workstation, account, SDK and management group. Two fresh processes per build each supplied one first-use observation and eight warm samples. For limit 5 the process order was main–PR–PR–main. Limit 200 reversed the order. First-use observations were excluded from the table. The observed ranges overlapped in all four comparisons. Batching reduces class lookups per populated page, while elapsed time showed no consistent improvement at this fixture size.

To repeat the comparison, run [Measure-ScomLabLatency.ps1](../../tests/Measure-ScomLabLatency.ps1) on both executables with the same `-Since`, `-WarmSamples 8`, `-EndingWithinHours 1` and each `-MaintenanceLimit`. Compare totals, row counts, truncation flags and the full ordered `objectsSha256` digest before comparing timings.

## R5 Times

**Decision**: a value with `Kind = Unspecified` is labelled UTC (`DateTime.SpecifyKind(value, Utc)`), never converted with `ToUniversalTime()`. `Local` is converted, and `Utc` is kept as is. The result writes ISO 8601 with `Z`, as stories 004 and 005 do.

**Evidence**:
- Window times come straight from the result set with no conversion.
- The SDK requires UTC when maintenance is started.
- Prototype C23 saw `Kind = Unspecified`, with identical values from clients set to UTC+9 and UTC−8.
- The server-side zone is not proven (MT-TZ-01, listed as unverified).

The rule is the same as `AlertOperations.AsScomUtc`.

## R6 A new maintenance area, not a change to the alert area

**Decision**:
- **Adapter:** a new operation area, `IMaintenanceOperations : IOperations` with one method, `GetObjectsInMaintenance(int limit)`. It is implemented by `MaintenanceOperations : BaseManagementGroupOperation` and exposed as `ManagementGroupConnection.Maintenance` (lazy, like `Alerts`).
- **Host:** a new tool class, `MaintenanceTools`.
- **Shared code:** the two small helpers the area needs, the UTC rule (R5) and the class read (R4), are private to `MaintenanceOperations`. `AlertOperations` is not changed.

**Evidence**: the constitution's "connection hides the SDK group" rule names operation areas as the pattern.

**Rejected**:
- Adding the method to `IAlertOperations`: maintenance is not an alert operation.
- Extracting `AsScomUtc` and `ReadClass` into a shared Adapter helper. Principle V permits it now that a second caller exists, but it would change the proven story 004 and 005 code and call for re-running their scripts. The helpers are a few lines each; extracting them is a candidate for the next story that needs either.

## R7 `limit`: one definition of the default and maximum

**Decision**: `MaintenanceObjectList.DefaultLimit = 25` and `MaintenanceObjectList.MaximumLimit = 200`, both `const int` in Core.
- The tool's validation uses them.
- So does the error text, which is built at run time: `limit must be from 1 to {MaximumLimit}.`
- The tool and input descriptions must be compile-time strings, so they repeat the two numbers; see the plan's complexity tracking.

**Rejected**: registering the tool's description at run time through the MCP SDK's create options, which would change `Program.cs` registration (`WithToolsFromAssembly()`) for every tool.

## R8 The fixture script uses the SDK method, not `Start-SCOMMaintenanceMode`

**Decision**:
- **Starting:** `Set-MaintenanceFixture.ps1` runs inside `tools/scom/Invoke-ScomPowerShell.ps1` and starts each window with `$computer.ScheduleMaintenanceMode([DateTime]::UtcNow, $endUtc, [MaintenanceModeReason]::PlannedOther, $comment, $depth)`: `Recursive` for computer A, `OneLevel` for computer B.
- **Ending:** `StopMaintenanceMode([DateTime]::UtcNow, $depth)`, with the same depth.
- **Recorded objects:** for both computers, it is the hosted Windows operating system object. On A it is the hosted object that must be flagged; on B it is the clear object.
- **The fixture window:** its comment is the fixed text `Cookdown story 006 fixture`.

**Evidence**:
- `Start-SCOMMaintenanceMode` has no depth parameter. Its depth field is fixed at `Recursive` (decompiled `StartSCMaintenanceModeCommand`), so it cannot set up the OneLevel computer.
- The prototype showed that `OneLevel` on a computer leaves its hosted operating system clear and `Recursive` flags it (C24, runtime).
- A Recursive start on SQL01 flagged 33 objects (C27 batch-3), below the 200 maximum.

**Lab check**: the script's own validation (FR-011) is the check. It must pass before the tests run.

## R9 Guards in the fixture script

**Decision**: the script stops with no write when any of these holds:
- the lab-write switch is missing;
- the local target file is missing;
- a target is a management server or gateway (`Get-SCOMManagementServer`, which includes gateways);
- a target is in maintenance with a different comment.

**Evidence**: spec FR-011, plus the owner's decision requiring reuse before writing.

**Rejected**: refusing any computer that raises a story 004 or 005 fixture alert. Read-only lab check, 2026-11-18: story 004's `trapOlder` and `beforeWindow` are raised on SQL01 and `trapNewer` on AGENT02, so the guard would refuse both fixture computers. Story 005's alerts are on DC01 and AGENT01. Sequencing protects the other stories' fixtures instead (spec FR-011): The fixture's windows are open only while story 006 itself is being built or updated: they are started at the beginning of that work and ended before it finishes. No other story's scripts run while they are open, and story 006's scripts are not part of any other story's re-runs unless that story changes the maintenance area (FR-011).
