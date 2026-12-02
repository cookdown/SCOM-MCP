# Tasks — 017 · Find management packs

[Specification](spec.md) · [Implementation plan](plan.md) · [Rerun instructions](proof.md)

- [x] T001 [US1] Implement the Core pack page and limits in `src/Cookdown.Scom.Mcp.Core/ManagementPacks/` and the one-read projection, matching, sorted saved pages and expiry in `src/Cookdown.Scom.Mcp.Adapter/Operations/ManagementPacks/`. Wire scoped fresh and existing-only access and connection invalidation under `src/Cookdown.Scom.Mcp.Adapter/Connection/`. Add `src/Cookdown.Scom.Mcp.Host/Tools/ManagementPackTools.cs`, the pack-only schema and argument handling in `ToolArguments.cs`, and the bundled entry in `ToolHelp.json`. Document catalogue recording in `tests/fixtures/README.md`. Build and check advertised schema, offline help, wire validation and the shared dispatch contract.
- [x] T002 [US1] Prove the independent-catalogue lookup with `tests/test-management-packs-lookup.ps1`, default-size traversal with `tests/test-management-packs-pages.ps1`, and structured changed-query cursor failure with `tests/test-management-packs-wrong-cursor.ps1`, all relative to this story. Bracket each unattended run with independent catalogue records. Match actual inputs and structured results by call ID, assert the required JSON types and keep each passing summary under this story's `tests/results/`. Run the affected earlier checks and apply the SC-005 shared-code gate in the plan.

- [x] T003 [US1] Maintain the [rerun instructions](proof.md) and [operator overview](../../docs/017-get-management-packs.md). Keep generated results local.
