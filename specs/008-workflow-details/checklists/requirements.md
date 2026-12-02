# Specification checklist — 008 Explain one workflow

**Date** 2026-11-19 · **Spec** [spec.md](../spec.md) · **Constitution** 1.4.0

- [x] The goal describes one operator outcome in plain language with an observable pass/fail check. (What a monitor or rule is and what its knowledge says; pass is the fixture monitor and rule matching recorded values plus a not-found error.)
- [x] The expert supplied a suggested SDK call or console reference, a target criterion and the expected result. (The console's monitor and rule properties with their two knowledge tabs, with prototype C06 and C40; the fixtures are story 005's monitor and rule.)
- [x] The happy path demonstrates one qualifying client result. The named failure exercises the behavior under test: a real tool failure for a tool story. (One call on each fixture workflow. The failure passes an alert's ID, which is the likely mistake, and expects an `error`.)
- [x] The stop condition and out-of-scope list bound the work.
- [x] Any likely mistake is documented for tuning. The proof requires only the two named checks.
- [x] Each in-scope requirement has an observable outcome or a stated project constraint.
- [x] The spec identifies decisions and assumptions that materially affect the proof.
- [x] No `[NEEDS CLARIFICATION]` marker remains. (Workflow kinds, knowledge text cap and company-knowledge fixture were answered by the owner on 2026-11-19.)
- [x] A new operator-facing default and maximum has the owner's values, what omission means, the per-call override and its range, and one named definition. (FR-003: knowledge text cap 8,000 characters per article, no per-call override, one named definition.)

## Notes

- Two clarify rounds were held on 2026-11-19: three questions during specify, then eight more when the owner asked for every open question. That is more than Principle III's one round; the plan records it. No question is open.

- This checklist follows stories 005 to 007, not the generic Spec Kit list. The generic "no implementation details" item conflicts with Principle II, which puts the expert's SDK reference in the spec.
- The plan adds the `Workflow details` section of `tests/fixtures/README.md`. The owner records the fixture values in `tests/fixtures/local/expected-workflow-details.json` before the tests run.
- Introduced behaviour that the two checks do not exercise (a malformed `workflowId`, an aggregate or parentless monitor, hidden, HTML, over-cap or unreadable articles, links, an `ENG` article, a non-English fallback) is listed as unverified in SC-003, as stories 005 and 007 did.
- Numbered 008 as the next free number. Another session ("Next Speck Object Timeline (fork)") may draft an object-timeline story; whichever is specified second takes the next number.
