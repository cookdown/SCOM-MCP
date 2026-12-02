# Tasks — 018 · Get group health

[Specification](spec.md) · [Implementation plan](plan.md) · [Rerun instructions](proof.md)

- [x] T001 [US1] Add the group-health results and limit definitions in `src/Cookdown.Scom.Mcp.Core/Objects/`, the scoped partial-object group and member reads in `src/Cookdown.Scom.Mcp.Adapter/Operations/Objects/`, and the tool in `src/Cookdown.Scom.Mcp.Host/Tools/GroupHealthTools.cs`. Update the bundled `ToolHelp.json` entry and any story-specific schema or wire validation in `ToolArguments.cs`. Document independent fixture recording in `tests/fixtures/README.md`. Build and check offline help, schema and argument behavior.
- [x] T002 [US1] Run `tests/test-group-health-members.ps1`, `tests/test-group-health-counts-only.ps1` and `tests/test-group-health-not-a-group.ps1` under this story using the unchanged MCP harness. Bracket the runs with independent fixture reads. Match actual inputs and structured results by call ID, assert JSON types and omitted fields, and save the passing summaries under `tests/results/`. Run the SC-005 earlier-script regression gate from the plan on the integrated base where practical. Preserve the earlier stories’ local results.

- [x] T003 [US1] Maintain the [rerun instructions](proof.md) and [operator overview](../../docs/018-get-group-health.md). Keep generated results local.
