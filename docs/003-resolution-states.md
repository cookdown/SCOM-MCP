# 003 · Alert resolution states

**What it does**: `scom_list_resolution_states` lists every alert resolution state in the management group, built-in and custom, with its code, its name and whether it is built-in, ordered by code.

## Run it

1. Set `SCOM_SDK_PATH` to the SCOM SDK folder, then run `dotnet build -c Release`.
2. Register the server as in [001](001-scom-connection-test.md#run-it), then call `scom_list_resolution_states`. It takes no arguments.

To run the tests, record the expected custom state in `tests/fixtures/local/expected-resolution-state.json`. [Fixture setup and migration](../tests/fixtures/README.md#custom-resolution-state)

```powershell
pwsh specs/003-resolution-states/tests/test-resolution-states-happy.ps1 -Profile test-lab-mcp
pwsh specs/003-resolution-states/tests/test-resolution-states-wrong-password.ps1 -Profile lab-wrong-password
```

## Details

- [Rerun the checks](../specs/003-resolution-states/proof.md)
- [Spec](../specs/003-resolution-states/spec.md): the domain handoff and what's out of scope
- [Tool contract](../specs/003-resolution-states/contracts/scom_list_resolution_states.md)
- [Test-script contract](../specs/003-resolution-states/contracts/test-scripts.md)
