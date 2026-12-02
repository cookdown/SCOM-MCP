# 005 · Explain one alert

**What it does**: `scom_get_alert` takes one alert's GUID and says what the alert is, which object raised it (host computer and class), which monitor or rule raised it (with its management pack), and the trigger context, capped and flagged when cut. A GUID that is no alert returns an `error` naming it.

The checks didn't cover a context over the cap, a removed workflow, an unreadable class, a source with no computer, an unknown state code, a malformed `id`, or connection failures. [Rerun guidance](../specs/005-alert-details/proof.md)

## Explain a hosted alert

Start with the captured trigger and its time. Follow `alert.raisedBy.id` into `scom_get_workflow` for the rule or monitor definition and its knowledge. Label a threshold from pack knowledge as a documented default. An effective Enabled lookup only establishes whether a workflow is enabled for the selected object.

For a hosted alert, look up `alert.source.id` with `scom_get_object`. If the source returns `object.host.id`, look up that ID and report the hosting object's observed health. Identify its class. A database's immediate host can be a database engine. Follow the engine's host ID if one is returned and the operator needs the computer. If the chain ends at the engine, say so and identify any separate evidence used to find or check the Windows computer. A watcher may also name a separate workload on a different server in its trigger context.

When the computer matters and the hosting chain ends, `scom_list_performance_counters` can sometimes resolve an associated computer from the original object's ID. Use `scope="computer"` and `limit=1` to keep the returned series list short. If `counters.computer.id` is present, inspect that ID with `scom_get_object` and report how the association was found. For example, `foundBy="containment"` establishes a containment association. It does not add a hosting edge above the engine. If the tool could not resolve one computer, report the reason. [Computer resolution and counter coverage](012-list-performance-counters.md)

If the parent is unhealthy, its health tree can show whether a child's state rolled up or a separate host monitor contributed. For example, a full system disk on a web server is a lead worth reporting. A failed site write to that disk would connect it to the website symptom. A red parent that repeats the site's state adds no independent evidence of a disk fault. If the host read fails, tell the operator which part is missing.

Use `lastModified` for the last alert record edit. For a monitor alert, the read-only `scom_get_alert_actions` can return the raising monitor's `actions.reset.currentState` and `actions.reset.stateLastModified`. Reading those fields performs no reset. To describe a monitor as flapping, look for repeated transitions in that monitor's State Change Events in Health Explorer. The source object's top-level history describes overall object health. A resolution-state change requires its own evidence, such as the alert's History tab in the console. A request for just an alert's raised time and current resolution state can be answered from the alert detail alone.

## Run it

1. Set `SCOM_SDK_PATH` to the SCOM SDK folder, then run `dotnet build -c Release`.
2. Register the server as in [001](001-scom-connection-test.md#run-it), then call `scom_get_alert` with `id` set to an alert GUID.

To run the tests in PowerShell 7.5 or later, record the two fixture alerts in `tests/fixtures/local/expected-alert-details.json`. [Fixture criteria](../tests/fixtures/README.md#alert-details)

```powershell
pwsh specs/005-alert-details/tests/test-alert-details-happy.ps1 -Profile test-lab-mcp
pwsh specs/005-alert-details/tests/test-alert-details-not-found.ps1 -Profile test-lab-mcp
```

## Details

- [Rerun the checks](../specs/005-alert-details/proof.md)
- [Spec](../specs/005-alert-details/spec.md): the domain handoff and what's out of scope
- [Tool contract](../specs/005-alert-details/contracts/scom_get_alert.md)
- [Test-script contract](../specs/005-alert-details/contracts/test-scripts.md)
