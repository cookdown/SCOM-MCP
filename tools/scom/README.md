# SCOM PowerShell tools

With the SCOM Operations console installed, run this from the repo root to
open a dedicated 64-bit Windows PowerShell 5.1 session. Type `exit` when finished.

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1
```

Pass a script block to run a single command in that process and return to your
shell. This example checks that the installed alert cmdlet is available.

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1 { Get-Command Get-SCOMAlert }
```

The launcher imports `OperationsManager` from the console installation and sets
`SCOM_SDK_PATH` in the child process. It leaves PowerShell profiles and the
calling session untouched. Script blocks use the child session's variables and
environment. Run [`Invoke-ScomSdkProbe.ps1`](Invoke-ScomSdkProbe.ps1) within
that session to inspect or call the SDK directly.

To check MCP behavior against native PowerShell, use the same management group,
account scope, and query inputs. For recent alerts, use a fixed UTC cutoff and
compare alert IDs, raised-time order, and resolution states against the MCP
tool's structured result.
