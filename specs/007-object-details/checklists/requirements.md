# Specification checklist — 007 Explain one object

**Date** 2026-11-18 · **Spec** [spec.md](../spec.md) · **Constitution** 1.4.0

- [x] The goal describes one operator outcome in plain language with an observable pass/fail check. (The console's object view in one call; pass is the fixture object matching recorded values plus a not-found error.)
- [x] The expert supplied a suggested SDK call or console reference, a target criterion and the expected result. (The console's detail pane and Health Explorer, with prototype C08, C09, C10, C12, C13, C23 and C37; the fixture is story 005's monitor-alert object.)
- [x] The happy path demonstrates one qualifying client result. The named failure exercises the behavior under test: a real tool failure for a tool story. (One call on the fixture object. The failure passes an alert's ID, which is the likely mistake, and expects an `error`.)
- [x] The stop condition and out-of-scope list bound the work.
- [x] Any likely mistake is documented for tuning. The proof requires only the two named checks.
- [x] Each in-scope requirement has an observable outcome or a stated project constraint.
- [x] The spec identifies decisions and assumptions that materially affect the proof.
- [x] A new operator-facing default and maximum has the owner's values, what omission means, the per-call override and its range, and one named definition (FR-003: history cap 10, `historyLimit` 1 to 50).

## Notes

- One clarify round was held during specify (history cap, happy-path maintenance coverage). The owner asked for a second round of three questions, which is more than Principle III's one round; the plan records it. No question is open.
- The plan added the `Object details` section of `tests/fixtures/README.md`. The owner records the fixture values in `tests/fixtures/local/expected-object-details.json` (quickstart step 0) before the tests run.
- Introduced behaviour that the two checks do not exercise (an explicit or out-of-range `historyLimit`, a malformed `objectId`, a real maintenance window) is listed as unverified in SC-003, as story 005 did for its malformed `id`.
- The spec leaves the objects area's shape to the plan, under constitution Principle V: `IObjectOperations` on `ManagementGroupConnection`, and the shared helpers moving to `ScomValues`.
- Aligned with story 006 (2026-11-18, owner). The maintenance window reuses story 006's type and shape. The time helper is extracted for the alert, maintenance and object areas, so story 005's and story 006's scripts are re-run. Story 007 was first planned while story 006 had no verdict. 006 has since been proved and merged, so that Principle IV deviation is closed and removed from the plan.
- Numbered 007 at the owner's request, because 006 is in use on another branch.
