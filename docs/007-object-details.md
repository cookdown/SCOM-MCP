# 007 · Explain one object

Pass a monitored object's GUID, such as `alert.source.id`, to `scom_get_object`. The result gives the object's classes, immediate host when present, current health, availability and maintenance status. `health.aggregates` lists the top monitor's direct children when available. `history` shows its newest changes (default 10, maximum 50). Check `unavailable` for failed reads.

The checks didn't cover an object in maintenance (so the window read is unverified), a part failing into `unavailable`, an unhosted object, more changes than the cap, an explicit or out-of-range `historyLimit`, a malformed `objectId`, or connection failures. [Rerun guidance](../specs/007-object-details/proof.md)

## Run it

1. Set `SCOM_SDK_PATH` to the SCOM SDK folder, then run `dotnet build -c Release`.
2. Register the server as in [001](001-scom-connection-test.md#run-it), then call `scom_get_object` with `objectId` set to an object GUID. `historyLimit` is optional.

To run the tests in PowerShell 7.5 or later, record the fixture object in `tests/fixtures/local/expected-object-details.json`. [Fixture criteria](../tests/fixtures/README.md#object-details)

```powershell
pwsh specs/007-object-details/tests/test-object-details-happy.ps1 -Profile test-lab-mcp
pwsh specs/007-object-details/tests/test-object-details-not-found.ps1 -Profile test-lab-mcp
```

## Details

- [Rerun the checks](../specs/007-object-details/proof.md)
- [Spec](../specs/007-object-details/spec.md): the domain handoff and what's out of scope
- [Tool contract](../specs/007-object-details/contracts/scom_get_object.md)
- [Test-script contract](../specs/007-object-details/contracts/test-scripts.md)
