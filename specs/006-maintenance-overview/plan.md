# Implementation Plan — 006 What's in maintenance now

**Spec** [spec.md](spec.md) · **Date** 2026-11-18 · **Branch** `claude/mcp-validation-maintenance-review-f41cb5` · **Constitution** 1.4.0

## Approach

A new tool, `scom_list_maintenance`, on a new `MaintenanceTools`, calling one method on a new maintenance area: `UseManagementGroup(c => c.Maintenance.GetObjectsInMaintenance(limit))`. The alert area and its tools are not changed.

- **Host** (`src/CookdownCommunity.Scom.Mcp.Host/Tools/MaintenanceTools.cs`): the tool and `MaintenanceListResult`.
  - It validates `limit` against `MaintenanceObjectList.DefaultLimit` and `MaximumLimit` before reaching SCOM.
  - Failures follow `scom_list_recent_alerts`, including the missing-SDK message.
- **Adapter**:
  - `src/CookdownCommunity.Scom.Mcp.Adapter/Operations/Maintenance/`: `IMaintenanceOperations` and `MaintenanceOperations : BaseManagementGroupOperation`.
  - `ManagementGroupConnection` gains a lazy `Maintenance` property, the same way it exposes `Alerts` ([research R6](research.md#r6-a-new-maintenance-area-not-a-change-to-the-alert-area)).
  - `GetObjectsInMaintenance(limit)` does the following, all inside the callback:
    1. Scans every flagged object with `GetObjectReader<PartialMonitoringObject>(new MonitoringObjectGenericCriteria("InMaintenanceMode = 'True'"), new ObjectQueryOptions())` ([R1](research.md#r1-the-scan-every-flagged-object-default-query-options)).
    2. Sorts newest `MaintenanceModeLastModified` first, then display name, then ID, and takes `limit` ([R2](research.md#r2-order-and-cut)).
    3. Calls `GetMaintenanceWindow()` on each returned row, where not found means `windowFound: false` ([R3](research.md#r3-the-window-read)).
    4. Looks up each distinct class once per call ([R4](research.md#r4-the-class-name)).
    5. Labels `Unspecified` times as UTC ([R5](research.md#r5-times)).
- **Core** (`src/CookdownCommunity.Scom.Mcp.Core/Maintenance/`): `MaintenanceObjectList`, `MaintenanceObject`, `MaintenanceClassRef` and `MaintenanceWindowInfo`, as in the [tool contract](contracts/scom_list_maintenance.md#types).
- **Fixture script**: `specs/006-maintenance-overview/tests/Set-MaintenanceFixture.ps1`, run on demand inside the SCOM PowerShell launcher.
  - It starts SQL01 Recursive and AGENT02 OneLevel through the SDK method, because `Start-SCOMMaintenanceMode` is always Recursive ([R8](research.md#r8-the-fixture-script-uses-the-sdk-method-not-start-scommaintenancemode)).
  - It applies the guards in [R9](research.md#r9-guards-in-the-fixture-script), validates, and writes `tests/fixtures/local/expected-maintenance.json` ([contract](contracts/test-scripts.md#fixture-script-set-maintenancefixtureps1)).
- **Fixture definition**: a "Maintenance overview" section in `tests/fixtures/README.md` giving the objects, the selection criteria, the request and the expected result, with a link to the fixture script.

**Default and maximum**: `MaintenanceObjectList.DefaultLimit = 25` and `MaximumLimit = 200`, owner's values and product policy. The tool's validation and its error text use them. The two description attributes repeat the numbers (complexity tracking). An omitted `limit` means 25, a call can override it from 1 to 200, and any other value returns an `error`.

**SDK evidence**: the members above were confirmed by decompiling the installed SCOM 2022 console SDK and `OperationsManager` module on 2026-11-18. Prior lab evidence is prototype C08 (the scan) and C23 (the window read). One behaviour is checked in the lab before code: that scan rows carry `MaintenanceModeLastModified` (R1, quickstart step 0).

**Order of work**

1. Fixture script, then quickstart step 0: set up the fixture and run the R1 lab check, recording the outcome in research R1.
2. Core types, then the maintenance area and connection property, then the tool. Build.
3. The two test scripts, then the runs (steps 2 and 3).
4. `proof.md`, `docs/006-maintenance-overview.md`, the fixture README section, and the secret search.
5. End the fixture windows (step 4).

## Live proof

- **Fixture**: "Maintenance overview" in [`tests/fixtures/README.md`](../../tests/fixtures/README.md), added by this story. It is set up by the fixture script, with values in `tests/fixtures/local/expected-maintenance.json`.
- **Happy path**: `test-maintenance-happy.ps1`, one call with `limit` 200 ([assertions](contracts/test-scripts.md#happy-path-test-maintenance-happyps1)).
- **Named failure**: `test-maintenance-over-limit.ps1`, one call with `limit` 2, which must return exactly 2 rows, newest change first, with `truncated: true` ([assertions](contracts/test-scripts.md#over-limit-test-maintenance-over-limitps1)).
- **Reused evidence**: the connection and missing-SDK failure path is story 003's verified result. Stories 003 to 005 are not re-run: the alert area, `AlertTools` and the harness are unchanged, and `ManagementGroupConnection` only gains a property.
- **Sequencing**: The fixture's windows are open only while story 006 itself is being built or updated: they are started at the beginning of that work and ended before it finishes. No other story's scripts run while they are open, and story 006's scripts are not part of any other story's re-runs unless that story changes the maintenance area (FR-011). T001 opens the windows and T006 ends them, so other stories' scripts never run against them.
- **Timebox and blockers**: half a day. Blocking conditions:
  - the fixture script cannot start or read back maintenance on SQL01 or AGENT02 under the lab identity;
  - the scan's criteria are refused under account B;
  - scan rows carry no `MaintenanceModeLastModified`.

## Constitution Check

Checked against 1.4.0, before and after design. **Result: pass, with one recorded exception.**

| Rule | Result |
|---|---|
| I. Lean proof first | Pass. One outcome, three verdicts, a half-day timebox, and the blocking conditions named. |
| II. Domain example | Pass. The expert's reference (the C08 scan and the C23 window read), the target criterion and the expected result are in the spec. The plan records two refinements with their evidence: reading the whole flagged set for the owner's order (R1), and starting the fixture through the SDK method because the cmdlet cannot do OneLevel (R8). The likely mistakes are recorded for tuning. |
| III. Narrow spec | Pass. One operator outcome. The extra clarify rounds were held at the owner's request and are recorded in the checklist. |
| IV. One story at a time | Pass. Story 005 is proved on `main`. |
| V. Build only what the story uses | Pass, with one exception: the limit numbers are repeated in the description attributes (complexity tracking). Every new type and member has a caller in this story: the area, the property, the four Core types and the fixture script. There is no new cache and no options. The UTC rule and the class read are kept private to the new area rather than extracted (R6). |
| VI. Two checks | Pass. The happy path and a named failure on the tool path (more objects than `limit`), run through Claude Code and the unchanged harness and decided from structured results. The fixture script is test setup, run on demand, not a third check. Scratch SDK probing stays local; only the R1 outcome is kept. |
| VII. One record | Pass. `proof.md` and `docs/006-maintenance-overview.md` follow the verdict. `research.md`, both contracts and `quickstart.md` name their readers. `data-model.md` is not generated, because the tool contract's Types table is the one definition of the shapes, as in story 005. |
| Dependency injection, connection hides the SDK group | Pass. `MaintenanceTools` receives `IAuthorisedScomConnection` by injection and is picked up by `WithToolsFromAssembly()`. `ManagementGroupConnection` exposes an operation area, never the SDK group. |
| SDK stays in the Adapter | Pass. Partial objects, windows and classes are read and dropped inside `GetObjectsInMaintenance`; only Core types leave. |
| Scoped access | Pass. The scan, sort, window reads and mapping all happen inside the callback, and the reader is disposed before it returns. |
| Lean with the SDK | Pass. `PartialMonitoringObject` with no class properties, a server-side filter on the flag, and window reads only for returned rows. |
| Caching | Pass. Maintenance is state and is never cached. Classes are looked up once per call, with no connection cache. |
| One identity, no fallback | Pass. No connection change beyond the new property. |
| Text from SCOM is data | Pass. Names, comments and users are result values only; the descriptions are fixed text. |

## Complexity Tracking

| Exception | Reason | Simpler alternative rejected |
|---|---|---|
| The limit default (25) and maximum (200) appear as literals in the tool's and the input's `Description` attributes, as well as in `MaintenanceObjectList`. | Attribute arguments must be compile-time strings, and C# cannot place a `const int` in a constant string. The validation and error text use the constants, so a drift shows up as a description that disagrees with the error. | Registering the description at run time through the MCP SDK's create options, which would change `Program.cs` registration for every tool. |

Story 003's two Principle V exceptions remain as recorded in [story 003's plan](../003-resolution-states/plan.md#complexity-tracking): `BaseManagementGroupOperation`, and `IOperations.ClearCache()` with no caller. `BaseManagementGroupOperation` now has a second subclass, so its own exception no longer applies.
