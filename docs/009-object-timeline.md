# 009 · What happened to this object

**What it does**: `scom_get_timeline` takes one alert's GUID (`alertId`) or one monitored object's GUID (`objectId`, for example an alert's `source.id`). It returns one list, newest first, of what happened to that object: alerts raised and resolved, collected events, health changes, maintenance windows and task runs. It also says when SCOM first added the object. The window is 24 hours by default, centred on the alert or ending now. Each source's summary says whether it was complete, cut short, failed or timed out. A GUID that is no object returns an `error` naming it.

## Run it

1. Set `SCOM_SDK_PATH` to the SCOM SDK folder, then run `dotnet build -c Release`.
2. Register the server as in [001](001-scom-connection-test.md#run-it), then call `scom_get_timeline` with `alertId` or `objectId`. `hours`, `children`, `include` and `limit` are optional.

To run the tests in PowerShell 7.5 or later, make the fixture with `specs/009-object-timeline/tests/Set-TimelineFixture.ps1` (a lab write, in two phases). [Fixture criteria](../tests/fixtures/README.md#object-timeline)

```powershell
pwsh specs/009-object-timeline/tests/test-object-timeline-happy.ps1 -Profile test-lab-mcp
pwsh specs/009-object-timeline/tests/test-object-timeline-not-found.ps1 -Profile test-lab-mcp
```

## Caveats

- The window is 24 hours by default and at most 7 days. SCOM grooms operational data (7 days by default), so an empty early stretch may have been groomed.
- `hosting` leaves out what a server only contains, such as SQL Server engines and their databases. Use `containment` for those.
- An events read scans at most 2,000 events, each source has 30 seconds, and the timeline covers at most 500 objects.
- Answers may come from what was read in the last 10 minutes. `readAt` gives each source's age.
- A group is read as itself, not as its members.
- Performance data is not included.

## Details

- [Rerun the checks](../specs/009-object-timeline/proof.md)
- [Spec](../specs/009-object-timeline/spec.md): the domain handoff and what's out of scope
- [Tool contract](../specs/009-object-timeline/contracts/scom_get_timeline.md)
- [Test-script contract](../specs/009-object-timeline/contracts/test-scripts.md)
