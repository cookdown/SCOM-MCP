# Tasks — 015 · Reject unsupported tool arguments

[Specification](spec.md) · [Implementation plan](plan.md) · [Rerun instructions](proof.md)

- [x] T001 [US1] Close registered root input schemas and reject unsupported keys before binding in `src/Cookdown.Scom.Mcp.Host/Program.cs` and `src/Cookdown.Scom.Mcp.Host/Tools/ToolArguments.cs`. Build and run the bounded local catalogue and dispatch probes in the plan.
- [x] T002 [US1] Verify the Fast Lab identity and select an existing alert per the fixture criteria. Run `tests/test-recent-alerts-supported.ps1` and `tests/test-recent-alerts-unsupported.ps1` in this story with the assigned profile and save their passing summaries to `tests/results/`.

- [x] T003 [US1] Maintain the [rerun instructions](proof.md) and [operator overview](../../docs/015-reject-unknown-arguments.md). Keep generated results local.
