# Quickstart: the story 009 lab runs

**Reader**: whoever runs this story's proof, by hand or as the agent running the build. This is the run procedure only. Keep run results local. See [verification guidance](proof.md) for the retained checks.

## Before you start

- The test machine from stories 001 to 008, with the SCOM Operations console installed, PowerShell 7.5 or later, Claude Code signed in, and network access to the lab.
- Prepare `tests/fixtures/local/expected-alert-details.json` from current SCOM alerts using the [alert details fixture guide](../../tests/fixtures/README.md#alert-details). The not-found check uses `monitorAlert.id` as an object ID.
- The lab account B profile at `.claude/scom-test-lab-mcp.json`, and `SCOM_USERNAME` and `SCOM_PASSWORD` set for account B in the shell that runs the probe and the fixture script.
- AGENT01's Windows Computer GUID, from the console or `Get-SCOMClassInstance`.
- Note the UTC start time for the time record.

## Step 0: lab checks before any code (L2, L3)

Run this probe from the repository root in 64-bit Windows PowerShell 5.1, with `SCOM_SDK_PATH` set or inside `.\tools\scom\Invoke-ScomPowerShell.ps1`. It only reads. It runs the object-set read and the three recursive reads the tool will use ([research R4 and R5](research.md#r4-the-object-set)) over the last 24 hours, and times them. Replace the server name and the GUID.

```powershell
.\tools\scom\Invoke-ScomSdkProbe.ps1 -ManagementServer <management server> -Probe {
    param($group)
    $computerId = [guid]'<AGENT01 Windows Computer GUID>'
    $to = [DateTime]::UtcNow; $from = $to.AddHours(-24)
    $lit = { param($t) $t.ToString("yyyy-MM-dd'T'HH:mm:ss") }
    $eo = [Microsoft.EnterpriseManagement.IEntityObjectsManagement]
    $pmo = [Microsoft.EnterpriseManagement.Monitoring.PartialMonitoringObject]
    $qo = [Microsoft.EnterpriseManagement.Common.ObjectQueryOptions]   # passed through [Activator]: a script block's output would be enumerated to nothing
    $deep = [Microsoft.EnterpriseManagement.Common.TraversalDepth]::Recursive
    $time = [ordered]@{}; $sw = [Diagnostics.Stopwatch]::new()

    $where = @($eo.GetMethods() | Where-Object { $_.Name -eq 'GetRelationshipObjectsWhereSource' -and $_.GetParameters().Count -eq 5 -and $_.GetParameters()[1].ParameterType.Name -eq 'ManagementPackRelationship' })[0].MakeGenericMethod($pmo)
    $sets = @{}
    foreach ($family in 'Hosting', 'Containment') {
        $rel = $group.EntityTypes.GetRelationshipClass([Microsoft.EnterpriseManagement.Configuration.SystemRelationship]::$family)
        $sw.Restart()
        $edges = @($where.Invoke($group.EntityObjects, [object[]]@($computerId, $rel, [Microsoft.EnterpriseManagement.Configuration.DerivedClassTraversalDepth]::Recursive, $deep, [Activator]::CreateInstance($qo))) | Where-Object { -not $_.IsDeleted })
        $time["set $family"] = $sw.ElapsedMilliseconds
        $reached = @{ "$computerId" = $true }; $grew = $true
        while ($grew) { $grew = $false; foreach ($e in $edges) { if ($reached["$($e.SourceObject.Id)"] -and -not $reached["$($e.TargetObject.Id)"]) { $reached["$($e.TargetObject.Id)"] = $true; $grew = $true } } }
        $sets[$family] = $reached
        '{0}: {1} edges, {2} objects reached' -f $family, $edges.Count, $reached.Count
    }
    $inHosting = { param($id) $sets['Hosting'].ContainsKey("$id") }

    $p = [Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertProperty]
    $ac = [Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertCriteria]::new("(TimeRaised >= '$(& $lit $from)' AND TimeRaised <= '$(& $lit $to)') OR (TimeResolved >= '$(& $lit $from)' AND TimeResolved <= '$(& $lit $to)')")
    $sw.Restart()
    $r = $group.OperationalData.GetPartialMonitoringAlertReader($computerId, $ac, $deep, $null, [Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertProperty[]]@($p::Id, $p::MonitoringObjectId, $p::TimeRaised, $p::TimeResolved, $p::LastModified))
    $alerts = @(); while ($r.Read()) { $alerts += , $r.GetPartialMonitoringAlert() }; $r.Dispose()
    $time.alerts = $sw.ElapsedMilliseconds
    'alerts: {0} rows, {1} in the hosting set' -f $alerts.Count, @($alerts | Where-Object { & $inHosting $_[$p::MonitoringObjectId] }).Count

    $ec = [Microsoft.EnterpriseManagement.Monitoring.MonitoringEventCriteria]::new("TimeGenerated >= '$(& $lit $from)' AND TimeGenerated <= '$(& $lit $to)'")
    $sw.Restart()
    $er = $group.OperationalData.GetMonitoringEventReader($computerId, $ec, $deep); $er.BufferSize = 250
    $events = @(); while ($events.Count -lt 2000 -and $er.Read()) { $events += $er.GetMonitoringEvent() }; $er.Dispose()
    $time.events = $sw.ElapsedMilliseconds
    'events: {0} rows (scan stops at 2000), {1} in the hosting set, first TimeGenerated kind {2}' -f $events.Count, @($events | Where-Object { & $inHosting $_.MonitoringObjectId }).Count, $(if ($events.Count) { $events[0].TimeGenerated.Kind } else { '-' })

    $get = @($group.TaskRuntime.GetType().GetMethods() | Where-Object { $_.Name -eq 'GetTaskResults' -and $_.GetParameters().Count -eq 3 })[0]
    $tc = [Activator]::CreateInstance($get.GetParameters()[1].ParameterType, [object[]]@("TimeScheduled >= '$(& $lit $from)' AND TimeScheduled <= '$(& $lit $to)'"))
    $sw.Restart()
    $tasks = @($get.Invoke($group.TaskRuntime, [object[]]@($computerId, $tc, $deep)))
    $time.tasks = $sw.ElapsedMilliseconds
    'tasks: {0} rows, {1} in the hosting set, first TimeScheduled kind {2}' -f $tasks.Count, @($tasks | Where-Object { & $inHosting $_.TargetObjectId }).Count, $(if ($tasks.Count) { $tasks[0].TimeScheduled.Kind } else { '-' })

    'timingMs: ' + (($time.GetEnumerator() | ForEach-Object { '{0}={1}' -f $_.Key, $_.Value }) -join ', ')
}
```

1. **L2**: note both set sizes and their times. Containment is expected to reach at least as many objects as hosting. Record them in [research R16](research.md#r16-lab-check-outcomes).
2. **L3**: each read either runs or fails. A refused criteria string, such as `TimeResolved` or `TimeGenerated`, throws. A refused task overload gives an error from `Invoke`. Note each read's row counts and time. If the event read stops at 2,000 rows, the computer has too many events for the happy path to be sure its scan reaches the fixture event ([R6](research.md#r6-events)). Record that in R16; L1 then needs a quieter target. If only the task overload fails, the plan's fallback applies ([R5](research.md#r5-alerts-events-and-task-runs-one-recursive-read-each)). Any other failure is the first blocking condition. Record the outcome in R16.

Keep the scratch output local.

## Step 1: make and record the fixture (lab writes, L1, L4, L5)

The owner makes the five entries by hand, in the console or with the Operations Manager PowerShell module. Then a read-only script records them from SCOM. On the Computer01 route, [`Set-TimelineFixture.ps1`](tests/Set-TimelineFixture.ps1) does steps 2 to 6 with the SDK: `-Phase Start` notes `fixtureMadeAt` and starts the window, and `-Phase Finish`, run once the window has ended, runs the task, sends the events, waits for the alert and runs the recording script:

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\009-object-timeline\tests\Set-TimelineFixture.ps1 -ManagementServer <management server> -Phase Start -AllowLabWrite }
# about 6 minutes later:
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\009-object-timeline\tests\Set-TimelineFixture.ps1 -ManagementServer <management server> -Phase Finish -AllowLabWrite }
```

Make them within 12 hours before the happy-path run, so the default window still holds them.

1. **L1, pick the route**: choose the object that will carry the fixture alert. That object is the timeline's target, so the other four entries must be on it or an object it hosts ([research R15](research.md#r15-fixture)). Prefer AGENT01's Windows Computer if a rule or monitor raises an alert on it. Otherwise use a hosted object, such as its health service, that can carry all five. If step 0's event read stopped at 2,000 rows, run the step 0 probe again with the chosen target's GUID in place of the computer's. A target whose event read also stops at 2,000 is not a route, because the scan may miss the fixture event. Record the route in R16. If no route exists, that is the first blocking condition. **The route used (L1, 2026-11-19)** is `Cookdown.Lab.Fixtures.Computer01`, because no AGENT01 route carries an alert and a collected event on one target: steps 3 to 5 below give its version of each entry.
2. Note the UTC time as `fixtureMadeAt`.
3. **Maintenance, and L4**: put AGENT01's Windows Computer into maintenance with "Selected objects and all their contained objects", the reason **Planned other**, the comment `Cookdown story 009 fixture` and a duration of 5 minutes. Do not end it by hand: let it reach its scheduled end, which is what L4 observes. Wait until the console shows the computer out of maintenance and monitored again. The maintenance also produces the health changes the fixture uses. On the Computer01 route, put `Cookdown.Lab.Fixtures.Computer01` into maintenance the same way.
4. **Task run**: run a harmless task on the target, such as the Windows Computer's **Ipconfig** task, or the closest equivalent for a hosted target. On the Computer01 route, run **Get Monitor State**, which targets every object. Note its batch ID from the task status view.
5. **Alert and event**: on the target or an object it hosts, raise the fixture alert and make one collected event within a few minutes of each other, by the route L1 chose. Note the alert's ID, and the event's number and publisher. On the Computer01 route, after the maintenance has ended, `tests/fixtures/lab/scripts/Send-LabFixtureEvent.ps1 -Object Cookdown.Lab.Fixtures.Computer01` sends `-Kind Unhealthy` then `-Kind Healthy`, for health changes outside maintenance, then `-Kind Warning -Message 'Cookdown story 009 fixture alert'`. The Warning event raises the rule alert, and the pack's `CollectSdkEvents` rule collects the same event.
6. **Record**: run the read-only fixture script. Replace the values.

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\009-object-timeline\tests\Get-TimelineFixture.ps1 -ManagementServer <management server> -AlertId <alert GUID> -TaskBatchId <batch GUID> -EventNumber <number> -EventPublisher '<publisher>' -Since '<fixtureMadeAt>' }
```

The script reads each entry back from SCOM and writes `tests/fixtures/local/expected-object-timeline.json` in the [Object timeline format](../../tests/fixtures/README.md#object-timeline). It also prints two things:
- **L4**: whether the target's `MaintenanceModeLastModified` moved to the window's end when the window ran out.
- **L5**: each recorded time with its returned `Kind`, beside `fixtureMadeAt`.

Record both in R16. A missing entry is a blocking condition: the script names it and writes nothing.

## Step 2: build

```powershell
dotnet build -c Release
```

**Pass**: the build succeeds with no new warnings, because the one `[Obsolete]` read is suppressed with its reason. Every number in `scom_get_timeline`'s description equals its `TimelineLimits` constant.

## Step 3: happy path

Run within 12 hours of `fixtureMadeAt`. The script refuses to run otherwise.

```powershell
pwsh specs/009-object-timeline/tests/test-object-timeline-happy.ps1 -Profile test-lab-mcp
```

**Pass**: exit 0, every line `PASS`, and `specs/009-object-timeline/tests/results/test-object-timeline-happy.json` rewritten. **L6**: note the call's time from the harness summary.

## Step 4: not found

```powershell
pwsh specs/009-object-timeline/tests/test-object-timeline-not-found.ps1 -Profile test-lab-mcp
```

**Pass**: exit 0, every line `PASS`, and `specs/009-object-timeline/tests/results/test-object-timeline-not-found.json` rewritten.

## Step 5: effective identity

```powershell
pwsh specs/001-mcp-studio-base/tests/test-connection-happy.ps1 -Profile test-lab-mcp
```

Run it after the lab runs. Keep its result locally under this story's `tests/results/` as `test-connection-happy.json`, as stories 007 and 008 did, and leave story 001's local result as it was.

## Record

In `specs/009-object-timeline/proof.md`:

- the verdict, with the commands used;
- the SDK reads used, and the L1 to L6 outcomes;
- the fixture route and entries, and how their values were read (the fixture script, from SCOM);
- the timings from L2, L3 and L6, and the happy path's `notes`;
- the exact model, the Claude Code version, and the effective identity from step 5;
- the spec's SC-003 cases listed as unverified;
- the UTC time at each phase transition, the wall-clock elapsed time, active time where known, and lab waiting time.

Then search the committed tree for the lab password and confirm it is not found.
