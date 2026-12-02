# Verification — Reject unsupported tool arguments

## Reproduce

Build the Windows host in Release with the normal SCOM SDK prerequisites. Use a local ignored MCP profile whose command resolves to this checkout's Release executable. Verify the connection, then select a qualifying alert with an independent read and save the record described in the [fixture criteria](../../tests/fixtures/015-reject-unknown-arguments.md) under `tests/fixtures/local/`. Use PowerShell 7.5+ and an authenticated Claude Code installation.

```powershell
dotnet build Cookdown.Scom.Mcp.slnx -c Release
./tests/Invoke-McpStdio.ps1 -Profile test-lab-fast-mcp -Tool scom_test_connection
./specs/015-reject-unknown-arguments/tests/test-recent-alerts-supported.ps1 -Profile test-lab-fast-mcp -FixturePath tests/fixtures/local/story-015-fast.json
./specs/015-reject-unknown-arguments/tests/test-recent-alerts-unsupported.ps1 -Profile test-lab-fast-mcp -FixturePath tests/fixtures/local/story-015-fast.json
```

The error's JSON is available in MCP structured content and as JSON text for older client paths. Use the input schema returned by discovery or the named detail returned by `scom_get_help` to select valid keys.

## Verification

- [test-recent-alerts-supported.ps1](tests/test-recent-alerts-supported.ps1)
- [test-recent-alerts-unsupported.ps1](tests/test-recent-alerts-unsupported.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.
