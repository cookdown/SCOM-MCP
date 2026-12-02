# 006 · What's in maintenance now

`scom_list_maintenance` lists visible objects currently in maintenance, including those covered by a recursive window, newest maintenance change first. `total` counts all affected objects. `truncated` means more qualified than fit `limit` (default 25, maximum 200). A row's `window` gives the start, scheduled end, reason, user and any comments. If the window ends during the scan, the row can have `windowFound: false`.

Not checked: objects whose window ended between the scan and the read, overlapping windows, the server's time zone, unreadable classes, long comments, restricted identities, larger estates, and connection or missing-SDK failures. [Rerun guidance](../specs/006-maintenance-overview/proof.md)

## Run it

1. Set `SCOM_SDK_PATH` to the SCOM SDK folder, then run `dotnet build -c Release`.
2. Register the server as in [001](001-scom-connection-test.md#run-it), then call `scom_list_maintenance`. `limit` is optional.

The tests need objects in maintenance. Their fixture script is a **lab write**, run on demand only while story 006 is being worked on, and ended afterwards. [Fixture guide](../tests/fixtures/README.md#maintenance-overview)

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\006-maintenance-overview\tests\Set-MaintenanceFixture.ps1 -ManagementServer <server> -AllowLabWrite }
pwsh specs/006-maintenance-overview/tests/test-maintenance-happy.ps1 -Profile test-lab-mcp
pwsh specs/006-maintenance-overview/tests/test-maintenance-over-limit.ps1 -Profile test-lab-mcp
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\006-maintenance-overview\tests\Set-MaintenanceFixture.ps1 -ManagementServer <server> -AllowLabWrite -End }
```

## Details

- [Rerun the checks](../specs/006-maintenance-overview/proof.md)
- [Spec](../specs/006-maintenance-overview/spec.md): the domain handoff and what's out of scope
- [Tool contract](../specs/006-maintenance-overview/contracts/scom_list_maintenance.md)
- [Script contract](../specs/006-maintenance-overview/contracts/test-scripts.md)
