# Verification — Offline tool help

## Reproduce

From a clean checkout of this revision on Windows with the SCOM SDK, .NET build prerequisites, PowerShell 7.5+, Claude Code and the network-denying Codex Windows sandbox available, use the assigned local MCP profile. Confirm that profile’s effective management group and identity before isolating the test host. The check scripts create and remove one temporary ignored client configuration per run. The original profile supplies the endpoint and the shared credential leak check.

```powershell
$package = Join-Path ([IO.Path]::GetTempPath()) ('cookdown-help-014-' + [guid]::NewGuid().ToString('N'))
dotnet publish src/Cookdown.Scom.Mcp.Host/Cookdown.Scom.Mcp.Host.csproj -c Release -o $package
./tests/Invoke-McpStdio.ps1 -Profile test-lab-fast-mcp -Tool scom_test_connection
./specs/014-offline-tool-help/tests/test-help-catalogue.ps1 -Profile test-lab-fast-mcp -Deployment $package
./specs/014-offline-tool-help/tests/test-help-unknown.ps1 -Profile test-lab-fast-mcp -Deployment $package
```

The tests stop if either socket opens, returns an unrelated failure, or if the staged executable differs from the worktree build. After the checks, remove the uniquely created test package. The [fixture criteria](../../tests/fixtures/014-offline-tool-help.md) describe the independent controls.

## Verification

- [test-help-catalogue.ps1](tests/test-help-catalogue.ps1)
- [test-help-unknown.ps1](tests/test-help-unknown.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.
