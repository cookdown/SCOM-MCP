# Research — 005 Explain one alert

**Reader**: the implementer of `scom_get_alert`. Each item gives the decision, the evidence and what was rejected. Items marked **lab check** are confirmed against the fixture alerts with `tools/scom/Invoke-ScomPowerShell.ps1` before code is written; scratch output stays local, and only the outcome is recorded here.

**Offline evidence (2026-11-18)**: reflection over the installed SCOM 2022 console SDK (`C:\Program Files\Microsoft System Center\Operations Manager\Console\SDK Binaries`) through `tools/scom/Invoke-ScomSdkProbe.ps1`, no connection.

## R1 The read: the partial alert reader, filtered on `Id`

**Decision**: read the alert with `OperationalData.GetPartialMonitoringAlertReader(new MonitoringAlertCriteria("Id = '<guid>'"), null, properties)`, selecting only the columns in [the tool contract](contracts/scom_get_alert.md#sdk-columns). No row means not found. This is the same reader story 004 proved, reusing its row and time helpers in `AlertOperations`.

**Evidence**: `MonitoringAlertProperty` offers every column the result needs: `Id`, `Name`, `Parameters`, `Description`, `Context`, `Severity`, `Priority`, `ResolutionState`, `TimeRaised`, `LastModified`, `RepeatCount`, `Owner`, `IsMonitorAlert`, `RuleId`, `ProblemId`, `ClassId`, `MonitoringObjectId`, `MonitoringObjectDisplayName`, `MonitoringObjectPath` and `PrincipalName`. Story 004 found the server refuses a partial query without `LastModified`, and that `Name` comes back formatted only when `Parameters` is requested ([story 004 research R3](../004-recent-alerts/research.md)).

**Lab check**: for the rule alert, the partial read's `Description` equals `Get-SCOMAlert`'s `Description` (parameters filled in), and `Context` comes back whole. If either fails, use the fallback below and record why.

**Fallback (the handoff's call)**: `OperationalData.GetMonitoringAlert(Guid)` (one overload in this SDK), with `ObjectNotFoundException` meaning not found. It loads the full alert object, so it is the second choice under the constitution's "prefer `Partial*`" rule.

**Lab check outcome (2026-11-18, account B on SCOMLAB)**: passed, so `GetAlert` uses the partial reader. For both fixture alerts the server accepted `Id = '<guid>'` with the 20 columns and returned one row with every column. `Name` and `Description` equal the full alert's (`GetMonitoringAlert`) exactly. The rule alert's description reads `Endpoint A on AGENT01.scomlab.test emitted test event key party-…`. `Context` is whole and equal: 1,259 characters on the rule alert and 605 on the monitor alert. The fixed not-found GUID returns no row. One correction to the fixture criterion: in this SDK the alert's `UnformattedDescription` property already comes back formatted, the same as `Description`. The raw text with placeholders is the rule's alert message string resource in its management pack: `Endpoint {1} on {2} emitted test event key {0}.`, with three parameters. That is what qualified the rule alert.

**Rejected**: `GetMonitoringAlerts(criteria, null)`, which loads full objects with no column choice.

## R2 Which field holds the raising workflow's ID

**Decision**: read `RuleId` and `ProblemId`, and resolve the workflow by `IsMonitorAlert`: a monitor when true, a rule when false. Use `RuleId` unless the lab check shows it does not hold the monitor's ID for a monitor alert, in which case use `ProblemId`, and record which.

**Evidence**: the full alert has three candidate fields, `MonitoringRuleId`, `RuleId` and `ProblemId`; the partial reader offers only `RuleId` and `ProblemId`. The handoff says the rule field holds the monitor's ID on a monitor alert, which is the likely mistake: a correct ID read through the wrong lookup.

**Lab check**: `Get-SCOMAlert -Id <id> | Select-Object IsMonitorAlert, MonitoringRuleId, RuleId, ProblemId` for both fixture alerts. Expected: on the monitor alert, the chosen field equals the monitor's `Id` from `Get-SCOMMonitor`; on the rule alert, it equals the rule's `Id`.

**Lab check outcome (2026-11-18)**: `GetAlert` uses `RuleId`.

| Alert | `MonitoringRuleId` | `RuleId` | `ProblemId` | Workflow `Id` |
|---|---|---|---|---|
| Monitor alert (`IsMonitorAlert` true) | equal | equal | equal | `faae6790-…` |
| Rule alert (`IsMonitorAlert` false) | equal | equal | **different** | `36fb08b6-…` |

The same held for four more candidates (two monitor alerts, three rule alerts). Looking up the wrong kind fails: `GetMonitor` on the rule's ID and `GetRule` on the monitor's ID each throw `ObjectNotFoundException`. The same exception, wrapped by PowerShell, comes from `GetMonitor`, `GetRule` and `EntityTypes.GetClass` for an unknown GUID.

## R3 Workflow, management pack and class

**Decision**:
- Monitor: `Group.Monitoring.GetMonitor(Guid)`; rule: `Group.Monitoring.GetRule(Guid)`. Both return `null` or throw `ObjectNotFoundException` when the workflow is gone; either case leaves out `name`, `displayName` and `managementPack` (FR-003).
- Pack: the workflow's `GetManagementPack()`, then `Name`, `DisplayName` and `Sealed`.
- Class: `Group.EntityTypes.GetClass(Guid)` on the alert's `ClassId`, then `DisplayName`; when it cannot be read, `source.class` keeps only `id`.

**Evidence**: `ManagementGroup` exposes two `Monitoring` properties (`IMonitoringManagement` on the base class, `IMonitoringConfigurationManagement` on `ManagementGroup`); C# binds to the derived one, and both offer `GetMonitor(Guid)` and `GetRule(Guid)`. `ManagementPackMonitor`, `ManagementPackRule` and `ManagementPackClass` all derive from `ManagementPackElement`, which has `GetManagementPack()`. `ManagementPack` has `Name`, `DisplayName`, `Sealed` and `Version` (version is out of scope).

**Rejected**: reading the source monitoring object itself (`GetMonitoringObject`) for its class. The alert already carries `ClassId`, and the object read would fetch live state the spec excludes.

## R4 No new cache

**Decision**: nothing new is cached. Each call makes one alert read and up to three configuration reads (workflow, pack, class).

**Evidence**: Principle V allows a cache only for a need this story has. One alert per call has no repeated lookup to save, and the constitution's single-item `MemoryCache` rule would add a second cache mechanism to the alert area for no measured gain. The alert itself is state and is never cached (FR-008).

## R5 The context cap

**Decision**: one named definition, `AlertContext.MaximumLength = 8000`, in Core. The Adapter cuts `Context` to that many UTF-16 characters, stepping back one if the cut would split a surrogate pair, and sets `truncated`. The tool description says context is capped and flagged without repeating the number, so the number lives in one place (constitution Principle V, defaults).

**Rejected**: a per-call argument (owner decision: none); stating `8,000` in the description text, which would be a second definition.

## R6 Input and errors

**Decision**: `id` is a string, parsed in the Host with `Guid.TryParse`, so a malformed value gets the tool's own `error` rather than an MCP argument error, and never reaches SCOM. Not found returns `error: "No alert has ID <id>."` with the GUID in lower-case `D` format. Other failures follow `scom_list_recent_alerts` (missing SDK gives the shared message; anything else gives the exception's message).

## R7 Fixture values

**Decision**: the owner records the fixture with the PowerShell launcher, using the cmdlets listed in [tests/fixtures/README.md](../../tests/fixtures/README.md#alert-details). The R1 and R2 lab checks run in the same session. [quickstart.md](quickstart.md) gives the commands.
