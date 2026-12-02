# Research — 007 Explain one object

**Reader**: the implementer of `scom_get_object`. Each item gives the decision, the evidence and what was rejected. Items marked **lab check** (L1 to L4) are confirmed against the fixture object with `tools/scom/Invoke-ScomSdkProbe.ps1 -ManagementServer ...` before code is written. Scratch output stays local, and only the outcome is recorded here.

**Offline evidence (2026-11-18)**: reflection over the installed SCOM 2022 console SDK (`C:\Program Files\Microsoft System Center\Operations Manager\Console\SDK Binaries`) through `tools/scom/Invoke-ScomSdkProbe.ps1`, with no connection. None of the members named below is `[Obsolete]`.

**Prior validation**: the prototype's validated operations in `prototype/validated-operations` (C08, C09, C10, C12, C13, C23, C37), proven against SCOM 2022 (10.22.10118.0) on 2026-11-13/14 as an Operations Manager Administrator. Account B's role is not the same, so the lab checks re-run the reads under account B.

## R1 The object load

**Decision**: `Group.EntityObjects.GetObject<PartialMonitoringObject>(id, new ObjectQueryOptions())`, with a fresh options object on every call, never `ObjectQueryOptions.Default`. `ObjectNotFoundException` returns null, which becomes "No object has ID <id>." Any other exception from this load is the call's `error`.

**Evidence**: `PartialMonitoringObject` has `HealthState` (`Configuration.HealthState`), `StateLastModified` (`DateTime?`), `IsAvailable` and `InMaintenanceMode`, all declared on it. `DisplayName`, `Name`, `Path` and `FullName` come from `EnterpriseManagementObject`. Prototype C08 found that an unknown ID and the ID of a deleted object both throw `ObjectNotFoundException`, and that `Path` is null for an unhosted object. C08 ObjectStateLastModified found that `StateLastModified` is read from the same row as `HealthState` and equals the root monitor's last-modified time.

**Rejected**:
- `GetObject<MonitoringObject>` (the full object), which SquaredUp's connector and Connection Center use. The constitution prefers `Partial*`, and nothing this story returns needs the full object.
- `AvailabilityLastModified` and the record's added and last-modified times. They are on the same load at no cost, but C37 found the availability time is when SCOM last wrote the record, not when availability changed, and the record times are not discovery times. The spec leaves them out.

## R2 Classes

**Decision**: `GetMostDerivedClasses()` on the loaded object, mapping each `ManagementPackClass` to `Id`, `Name` and `DisplayName`. Sort by `Name`, ordinal, so the order is stable.

**Evidence**: declared on `EnterpriseManagementObject`, returning `IList<ManagementPackClass>`. Prototype C09 found the object's own least-derived non-abstract class can be too general: an agent running Server 2022 reports only `Microsoft.Windows.Computer`, while the most-derived class names the OS version.

**Rejected**: `EntityTypes.GetClass(Guid)` on the least-derived class ID, which is what `AlertOperations.ReadClass` does for an alert's `ClassId`. That gives the general class, so the alert area's class lookup is not shared ([R7](#r7-shared-helpers)).

## R3 Host

**Decision**: resolve the hosting relationship class with `Group.EntityTypes.GetRelationshipClass(SystemRelationship.Hosting)`. Then call `Group.EntityObjects.GetRelationshipObjectsWhereTarget<EnterpriseManagementObject>(id, hosting, DerivedClassTraversalDepth.Recursive, TraversalDepth.OneLevel, new ObjectQueryOptions())` and drop rows with `IsDeleted`. No rows means no host (expected). One row gives `host` from its `SourceObject.Id` and `SourceObject.DisplayName`. More than one row throws `InvalidOperationException`, which puts `host` in `unavailable`.

**Evidence**: `SystemRelationship` is a class (not an enum) with a static `Hosting` member, and `GetRelationshipClass(SystemRelationship)` is one of three overloads. The five-argument `GetRelationshipObjectsWhereTarget<T>` overload exists as named. `EnterpriseManagementRelationshipObject<T>` has `SourceObject`, `TargetObject` and `IsDeleted`. Prototype C10 HostingParents uses the same call and found that derived relationship classes must be included. The relationship that hosts a role on a computer is a class derived from `System.Hosting`.

**Lab check L2**: for the fixture object, the read returns exactly one non-deleted row, and its source is DC01's Windows Computer. Record its ID and display name in the fixture.

**Rejected**:
- Parsing `Path`, which is text, not an object reference.
- Caching the hosting relationship class. It is configuration and may be cached, but one lookup per call gives no measured need.

## R4 Maintenance window

**Decision**: only when `InMaintenanceMode` is true, call `GetMaintenanceWindow()` on the loaded object and map it with `ScomValues.ToWindowInfo` to story 006's `MaintenanceWindowInfo` ([R7](#r7-shared-helpers)). The mapping is story 006's ([006 research R3](../006-maintenance-overview/research.md#r3-the-window-read)): `StartTime`, `ScheduledEndTime` and `LastModified` as UTC, `Reason` as `Reason.ToString()` (the enum name, or the number for an undefined value), `Comments` null when empty, and `User` as SCOM gives it, or an empty string when SCOM gives none. A null return from `GetMaintenanceWindow()` is treated like `ObjectNotFoundException`. So the window has the same shape in `scom_get_object` as in `scom_list_maintenance`. `ObjectNotFoundException` from this call, or a null return, means the flag is set with no current window: `inMaintenance` stays true and `window` is left out. Any other exception puts `maintenanceWindow` in `unavailable`.

**Evidence**: `MaintenanceWindow` has `StartTime`, `ScheduledEndTime` (`DateTime`), `EndTime` (`DateTime?`), `Reason`, `Comments`, `User` and `LastModified`. `MaintenanceModeReason` has 15 values, 0 (`PlannedOther`) to 14 (`LossOfNetworkConnectivity`). Prototype C23 found the call throws `ObjectNotFoundException` when the object is not in maintenance; the "flag set, no window" case was unit-tested there, never seen live. Story 006 found, by decompiling, that the call returns only the first of the current windows when several overlap (006 research R3); the same limit applies here. Not calling it when the flag is clear saves a round trip on the common path.

**Rejected**: a separate `MaintenanceWindowDetail` type for this story (the first draft of this plan). It described the same SDK object with different member names, so the client would see two shapes for one thing.

**Not exercised**: the fixture is not in maintenance (owner decision), so this read, and the overlapping-windows limit, are unverified in the proof.

## R5 Aggregates and history

**Decision**: one `GetStateHierarchy()` on the loaded object.
- **Aggregates**: each of the root node's `ChildNodes`, mapped from `Item` (`MonitoringState`) as `MonitorName` → `name`, `MonitorDisplayName` → `displayName` (through `NullIfEmpty`) and `HealthState` → `state` in console words. Sort by `name`, ordinal.
- **History**: the root's `Item` is the top monitor's state. `history.monitor` is its `MonitorName` and `MonitorDisplayName`. When the root state's `Id` is null (no state row), `changes` is empty and `truncated` is false, with no events call. Otherwise call `GetStateChangeEvents()` on it, sort newest first by `TimeGenerated`, then `TimeAdded`, both descending, take `historyLimit`, and set `truncated` when more were returned by SCOM. Map `TimeGenerated` through `AsScomUtc`, and `OldHealthState` and `NewHealthState` to console words.
- If `GetStateHierarchy()` throws, or returns no root, both `aggregates` and `history` go in `unavailable` with the same reason. If only `GetStateChangeEvents()` throws, only `history` does.

**Evidence**: `GetStateHierarchy()` is declared on `PartialMonitoringObject`, returning `HierarchyNode<MonitoringState>`, which has `Item` and `ChildNodes`. `MonitoringState` has `Id` (`Guid?`), `MonitorId`, `MonitorName`, `MonitorDisplayName`, `HealthState`, `LastTimeModified` and `GetStateChangeEvents()`. `MonitoringStateChangeEvent` has `TimeGenerated`, `TimeAdded`, `OldHealthState` and `NewHealthState`. Prototype C12 found the root is `System.Health.EntityState` on every object it read, the whole tree comes back in one call (126 nodes on the management server), and a node can have no state row. C13 found `GetStateChangeEvents()` takes no filter, so every retained change is fetched, and that a state with no row returns an empty list.

**Lab check L1**: the fixture object's root is `System.Health.EntityState` and its children are the four standard aggregates. Record each aggregate's name and state. If they are not, that is a blocking condition.

**Lab check L3**: the root state's events are non-empty. Record the newest `TimeGenerated` (as returned) and `NewHealthState`, and the total count.

**Lab check L4**: time the object load, `GetStateHierarchy()` and `GetStateChangeEvents()` separately, and record them. This is evidence for the proof, not a pass bar.

SCOM does not guarantee alphabetical order for aggregate states. The tool sorts them by name for stable output. Use the current fixture’s retained changes when checking its history.

The object has one most-derived class, `Microsoft.Windows.Server.2016.AD.GlobalCatalogServerRole` (*Active Directory DC and Global Catalog Server Role (Microsoft Windows Server 2016 and above)*), so the fixture's `className` is that one. Its name does not contain `DomainController`; the preference in T001 applies only when there are several.

The quickstart probe as first written passed `(& $opts)` for the query options. PowerShell enumerates the `ObjectQueryOptions` a script block returns, so nothing was passed and the SDK threw. The probe now builds the options with `[Activator]::CreateInstance` inside a typed `[object[]]` argument array.

**Rejected**:
- Reading the root state through `GetStateForObjects` (C13's route), which needs the monitor object and a second call when the tree already holds the root state.
- Walking the full tree. The spec stops at the aggregates.

## R6 Partial failure

**Decision**: the object load is unguarded: its failure is the call's `error`. Each later part (`classes`, `host`, `maintenanceWindow`, `aggregates` with `history`) runs in its own `try`/`catch (Exception)`. A catch leaves the part's member null and adds `new UnavailablePart(part, ex.Message)`. The part names are constants on `UnavailablePart`. `unavailable` is null when nothing failed. Expected outcomes (no host rows, `ObjectNotFoundException` from the window, no state row) are handled before the catch, so they never reach `unavailable`.

**Evidence**: owner's clarification (spec, 2026-11-18). The catch is broad on purpose: account B's role, a groomed state row or a disconnect can each fail one read, and the operator still gets the rest.

**Not exercised**: a part cannot be made to fail in the lab without breaking a read, so a part listed in `unavailable` is unverified in SC-003.

## R7 Shared helpers

**Decision**: a new `internal static class ScomValues` in `src/Cookdown.Scom.Mcp.Adapter/Operations/` holds three members, each used by at least two areas:
- `AsScomUtc(DateTime)`: the same rule is private in both `AlertOperations` and `MaintenanceOperations` on `main`. One shared copy replaces both. Its doc comment is generalised from the alert-only wording ("SCOM stores alert times in UTC", "every time read from SCOM in this class") to SCOM times read by any area.
- `NullIfEmpty(string?)`: the same one-line rule is private in both `AlertOperations` and `MaintenanceOperations`. `MaintenanceOperations` uses it in three places: `Path`, the window's `Comments`, and the class `DisplayName` in `ReadClassName`. All call sites switch to the shared copy.
- `ToWindowInfo(MaintenanceWindow?)`: the mapping part of story 006's `ReadWindow` ([R4](#r4-maintenance-window)), moved out of `MaintenanceOperations` with its behaviour kept exactly. It returns null for a null window. It maps `User` as `window.User ?? string.Empty`, because `MaintenanceWindowInfo.User` is required in the output schema. Each caller keeps its own `ObjectNotFoundException` catch. `MaintenanceOperations.ReadWindow` and `ObjectOperations` both call it.

`AlertOperations` and `MaintenanceOperations` keep their behaviour exactly; only where the rule lives changes. Nothing else moves.

**Evidence**:
- Principle V allows shared code for a concrete repeated need or a shared safety invariant. `AsScomUtc` is both: it carries the rule never to call `ToUniversalTime()` on an `Unspecified` value, and three areas would otherwise hold three copies.
- Story 006 kept its helpers private and named extraction "a candidate for the next story that needs either" ([006 research R6](../006-maintenance-overview/research.md#r6-a-new-maintenance-area-not-a-change-to-the-alert-area)). The owner chose to do it in this story (2026-11-18).
- `ReadClass` and story 006's class lookup are not used here (R2), and `NameOf` maps severity and priority, while objects map health to console words, so none of them moves.

**Cost**: the change touches proven code in stories 004, 005 and 006, so story 005's and story 006's scripts are re-run (quickstart step 4). Story 006's re-run sets up its maintenance fixture again and ends it afterwards.

**Rejected**: a private copy in `ObjectOperations`, as story 006 did. That would make three copies of the time rule. The owner chose extraction.

## R8 Input and errors

**Decision**: `objectId` is a string, parsed in the Host with `Guid.TryParse`. A malformed value returns `"objectId must be an object GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e. An alert's source.id is an object ID; the alert's own id is not."` without reaching SCOM. `historyLimit` is `int?`; omitted means `ObjectHistory.DefaultLimit`, and a value outside 1 to `ObjectHistory.MaximumLimit` returns `"historyLimit must be from 1 to <MaximumLimit>."`, built from the constant. Not found returns `"No object has ID <id>."`, with the GUID in lower-case `D` format. Missing SDK gives the shared message; any other failure gives the exception's message, as `scom_get_alert` does.

## R9 Health words

**Decision**: one private mapping in `ObjectOperations`: `Uninitialized` → `Not monitored`, `Success` → `Healthy`, `Warning` → `Warning`, `Error` → `Critical`, anything else → the number as invariant text. Used for `health.state`, each aggregate's `state` and each change's `oldState` and `newState`.

**Evidence**: `Configuration.HealthState` is `Uninitialized=0, Success=1, Warning=2, Error=3`. The console words are the owner's clarification (spec, 2026-11-18).

## R10 Fixture values

**Decision**: the owner records the fixture through `Invoke-ScomSdkProbe.ps1` with a live connection, using the same SDK members this research names, so the recorded values come from SCOM and not from the tool. Lab checks L1 to L4 run in the same probe. [quickstart.md](quickstart.md) gives the probe.
