# Tasks — 014 · Offline tool help

[Specification](spec.md) · [Implementation plan](plan.md) · [Rerun instructions](proof.md)

- [X] T001 [US1] Add `scom_get_help` and bundled per-tool guidance to `src/Cookdown.Scom.Mcp.Host/`. Reconcile selection descriptions, input schemas, examples, output limits and ID handoffs with the installed contracts.
- [X] T002 [US1] Publish a unique Release fixture outside the checkout and verify process isolation. Run `tests/test-help-catalogue.ps1` and `tests/test-help-unknown.ps1` in this story with the shared Claude Code harness. Save the two passing summaries under `tests/results/`.

- [X] T003 [US1] Maintain the [rerun instructions](proof.md) and [operator overview](../../docs/014-offline-tool-help.md). Keep generated results local.
