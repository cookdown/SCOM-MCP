# Quickstart: the story 007 lab runs

**Reader**: whoever runs this story's proof, by hand or as the agent running the build. This is the run procedure only. Keep run results local. See [verification guidance](proof.md) for the retained checks.

## Before you start

- The test machine from stories 001 to 006, with the SCOM Operations console installed, PowerShell 7.5 or later, Claude Code signed in, and network access to the lab.
- Story 006's local inputs for step 4: `tests/fixtures/local/maintenance-fixture-targets.json` ([006 run guide](../006-maintenance-overview/quickstart.md#before-you-start)) and story 005's `tests/fixtures/local/expected-alert-details.json`.
- The lab account B profile at `.claude/scom-test-lab-mcp.json`, and `SCOM_USERNAME` and `SCOM_PASSWORD` set for account B in the shell that runs the probe.
- Read `monitorAlert.id` from the current [alert details fixture guide](../../tests/fixtures/README.md#alert-details) fixture. Its source object is the target of the object check.
- Note the UTC start time for the time record.

## Step 0: record the fixture and run the lab checks (before any code)

Run this probe from the repository root in 64-bit Windows PowerShell 5.1. It reads the fixture through the same SDK members the tool will use ([research](research.md)) and times them. Replace the server name.

```powershell
.\tools\scom\Invoke-ScomSdkProbe.ps1 -ManagementServer <management server> -Probe {
    param($group)
    $fixture = Get-Content 'tests/fixtures/local/expected-alert-details.json' -Raw | ConvertFrom-Json
    $id = $group.OperationalData.GetMonitoringAlert([guid]$fixture.monitorAlert.id).MonitoringObjectId
    $words = @{ 0 = 'Not monitored'; 1 = 'Healthy'; 2 = 'Warning'; 3 = 'Critical' }
    $utc = { param($t) [DateTime]::SpecifyKind($t, 'Utc').ToString("yyyy-MM-dd'T'HH:mm:ss'Z'") }
    $eo = [Microsoft.EnterpriseManagement.IEntityObjectsManagement]
    $pmo = [Microsoft.EnterpriseManagement.Monitoring.PartialMonitoringObject]
    $emo = [Microsoft.EnterpriseManagement.Common.EnterpriseManagementObject]
    $qo = [Microsoft.EnterpriseManagement.Common.ObjectQueryOptions]   # passed through [Activator]: a script block's output would be enumerated to nothing
    $time = [ordered]@{}

    $sw = [Diagnostics.Stopwatch]::StartNew()
    $get = @($eo.GetMethods() | Where-Object { $_.Name -eq 'GetObject' -and $_.IsGenericMethodDefinition -and $_.GetParameters().Count -eq 2 -and $_.GetParameters()[0].ParameterType -eq [guid] })[0].MakeGenericMethod($pmo)
    $o = $get.Invoke($group.EntityObjects, [object[]]@($id, [Activator]::CreateInstance($qo)))
    $time.load = $sw.ElapsedMilliseconds

    $hosting = $group.EntityTypes.GetRelationshipClass([Microsoft.EnterpriseManagement.Configuration.SystemRelationship]::Hosting)
    $where = $eo.GetMethods() | Where-Object { $_.Name -eq 'GetRelationshipObjectsWhereTarget' -and $_.GetParameters().Count -eq 5 -and $_.GetParameters()[1].ParameterType.Name -eq 'ManagementPackRelationship' }
    $edges = @($where.MakeGenericMethod($emo).Invoke($group.EntityObjects, [object[]]@($id, $hosting, [Microsoft.EnterpriseManagement.Configuration.DerivedClassTraversalDepth]::Recursive, [Microsoft.EnterpriseManagement.Common.TraversalDepth]::OneLevel, [Activator]::CreateInstance($qo))) | Where-Object { -not $_.IsDeleted })

    $sw.Restart(); $root = $o.GetStateHierarchy(); $time.tree = $sw.ElapsedMilliseconds
    $sw.Restart(); $events = @($root.Item.GetStateChangeEvents() | Sort-Object TimeGenerated, TimeAdded -Descending); $time.events = $sw.ElapsedMilliseconds
    $newest = $null
    if ($events.Count) { $newest = '{0} {1} -> {2}' -f (& $utc $events[0].TimeGenerated), $words[[int]$events[0].OldHealthState], $words[[int]$events[0].NewHealthState] }

    [pscustomobject]@{
        objectId = $o.Id; displayName = $o.DisplayName; path = $o.Path
        classes = @($o.GetMostDerivedClasses() | ForEach-Object Name)
        hostEdges = $edges.Count; hostDisplayName = @($edges | ForEach-Object { $_.SourceObject.DisplayName })
        healthState = $words[[int]$o.HealthState]; stateLastModified = $o.StateLastModified
        isAvailable = $o.IsAvailable; inMaintenance = $o.InMaintenanceMode
        rootMonitor = $root.Item.MonitorName; rootStateId = $root.Item.Id
        aggregates = @($root.ChildNodes | ForEach-Object { '{0} = {1}' -f $_.Item.MonitorName, $words[[int]$_.Item.HealthState] })
        eventCount = $events.Count
        newestChange = $newest
        timingMs = ($time.GetEnumerator() | ForEach-Object { '{0}={1}' -f $_.Key, $_.Value }) -join ', '
    } | Format-List
}
```

1. **Criteria check**: `healthState` is not `Healthy` or `Not monitored`, `inMaintenance` is false, `hostEdges` is 1, and `eventCount` is at least 1. If any fails, that is the first blocking condition. Pick another object only by owner decision.
2. **L1**: `rootMonitor` is `System.Health.EntityState` and `aggregates` lists the four standard aggregates. Record the outcome in [research R5](research.md#r5-aggregates-and-history).
3. **L2**: one host edge, whose display name is DC01's Windows Computer. Record it in [research R3](research.md#r3-host).
4. **L3**: note `eventCount` and `newestChange`. Record them in [research R5](research.md#r5-aggregates-and-history).
5. **L4**: note `timingMs`. Record it in research R5; the proof repeats it.
6. Write `tests/fixtures/local/expected-object-details.json` in the [Object details format](../../tests/fixtures/README.md#object-details). Take `className` from `classes`, the aggregate names and states from `aggregates`, and `newestChange` from its time and new state. Set `alertId` to the current fixture’s `monitorAlert.id`.

Keep the scratch output local.

## Step 1: build

```powershell
dotnet build -c Release
```

**Pass**: the build succeeds with no new warnings, and the numbers in `scom_get_object`'s two descriptions equal `ObjectHistory.DefaultLimit` (10) and `ObjectHistory.MaximumLimit` (50).

## Step 2: happy path

Just before the run, repeat step 0's probe if more than a day has passed, and confirm `newestChange` has not changed or been groomed.

```powershell
pwsh specs/007-object-details/tests/test-object-details-happy.ps1 -Profile test-lab-mcp
```

**Pass**: exit 0, every assertion line `PASS`, and `specs/007-object-details/tests/results/test-object-details-happy.json` is written.

**What a failure usually means**:
- `unavailable` present: account B could not read that part. Its `reason` says why. Record it; it may be a blocking condition.
- A `FAIL` on a health state that reads `Success`, `Error` or `Uninitialized`: the SDK name leaked through instead of the console word.
- A `FAIL` on `newestChange`: the monitor changed state or the change was groomed since step 0. Refresh the fixture.

## Step 3: not found

```powershell
pwsh specs/007-object-details/tests/test-object-details-not-found.ps1 -Profile test-lab-mcp
```

**Pass**: exit 0, every assertion line `PASS`, and `specs/007-object-details/tests/results/test-object-details-not-found.json` is written.

## Step 4: story 005's and story 006's scripts

This story moves the shared helpers out of `AlertOperations.cs` and `MaintenanceOperations.cs` into `ScomValues`. Re-run both stories' scripts. Run this step after steps 2 and 3, so story 006's maintenance windows cannot affect the story 007 runs.

Story 005:

```powershell
pwsh specs/005-alert-details/tests/test-alert-details-happy.ps1 -Profile test-lab-mcp
```

```powershell
pwsh specs/005-alert-details/tests/test-alert-details-not-found.ps1 -Profile test-lab-mcp
```

Story 006 writes to the lab: its fixture script puts SQL01 and AGENT02 into maintenance for two hours. Follow [story 006's run guide](../006-maintenance-overview/quickstart.md) steps 0, 2, 3 and 4. That means set up the fixture, run its happy-path and over-limit scripts, and then end the windows:

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\006-maintenance-overview\tests\Set-MaintenanceFixture.ps1 -ManagementServer <management server> -AllowLabWrite }
```

```powershell
pwsh specs/006-maintenance-overview/tests/test-maintenance-happy.ps1 -Profile test-lab-mcp
```

```powershell
pwsh specs/006-maintenance-overview/tests/test-maintenance-over-limit.ps1 -Profile test-lab-mcp
```

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\006-maintenance-overview\tests\Set-MaintenanceFixture.ps1 -ManagementServer <management server> -AllowLabWrite -End }
```

Record each outcome. Always run the last command, even if a script failed, so the windows do not stay open. Stories 003 and 004 use the same helpers through `AlertOperations.cs`, so re-run their scripts too:

```powershell
pwsh specs/003-resolution-states/tests/test-resolution-states-happy.ps1 -Profile test-lab-mcp
pwsh specs/004-recent-alerts/tests/test-recent-alerts-happy.ps1 -Profile test-lab-mcp
pwsh specs/004-recent-alerts/tests/test-recent-alerts-over-limit.ps1 -Profile test-lab-mcp
```

Run these straight after story 005's scripts, before story 006's fixture is set up and never while its windows are open, because story 004's fixture alerts are raised on SQL01 and AGENT02.

## Record

In `specs/007-object-details/proof.md`:

- the verdict, with the commands used;
- the SDK reads used, and the L1 to L4 outcomes;
- the fixture object and how its values were read;
- the call's timings from L4, and the history count and truncation from the happy path's `notes`;
- the exact model, the Claude Code version, and the effective identity from the latest `scom_test_connection` run;
- the spec's SC-003 cases listed as unverified;
- the step 4 outcomes;
- the UTC time at each phase transition, the wall-clock elapsed time, active time where known, and lab waiting time.

Then search the committed tree for the lab password and confirm it is not found.
