# Tasks — 028 · Connection recovery

[Specification](spec.md) · [Implementation plan](plan.md) · [Rerun instructions](proof.md)

- [X] T001 [US1] **Implement recovery (FR-001 to FR-013, FR-015), following the plan's [approach](plan.md#approach).** All paths are under `src/`. The [alert-update fault check](tests/dev/dev-update-alert-fault.ps1) exercises connection loss before and after sending `Update`. After a sent update it asserts that the restored connection reads back the comment exactly once. Recovery succeeding while the alert readback fails remains unverified. The refusal case was checked offline only.
- [X] T002 [US1] **Create and run the retained checks** under `specs/028-connection-recovery/tests/`. They run unattended in Claude Code with Sonnet at medium effort, following the plan's [live proof](plan.md#live-proof) and the [quickstart](quickstart.md).
- [ ] T003 [US1] Rerun the full regression on a configured lab. For story 018, qualify the [group-health fixture](../../tests/fixtures/README.md#group-health) with at least two Warning/Error direct members, a direct member in another state, and the failed Checkout API endpoint in its parent group. Both agents can remain running. The separate story 020 selective Agent lookup remains blocked where the optimized Release debugger refuses its class-name substitution. Full earlier-story regression coverage remains unverified.

- [X] T004 [US1] Maintain the [rerun instructions](proof.md) and [operator overview](../../docs/028-connection-recovery.md). Keep generated results local.
