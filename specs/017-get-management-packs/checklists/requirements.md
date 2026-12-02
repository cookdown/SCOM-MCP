# Specification quality checklist — 017 · Get management packs

**Created** 2026-11-20 · [Spec](../spec.md)

- [x] The goal describes one operator outcome in plain language with an observable pass/fail check.
- [x] The expert supplied a suggested SDK call or console reference, a target criterion and the expected result. The candidate's C43/Q34 references and fixture names, repeated by a read-only probe on 2026-11-20.
- [x] The happy path demonstrates one qualifying client result. The named failure exercises the behavior under test: a real tool failure for a tool story, or detection of a failed assertion for a harness story. The owner's two acceptance checks are both success paths (scenarios 1 and 2), and the real failure, a cursor reused under another query, is its own third script (scenario 3), as the owner decided on 2026-11-20 (X-Q2). Constitution 2.3.0 permits these three checks.
- [x] The stop condition and out-of-scope list bound the work.
- [x] Any likely mistake is documented for tuning. The proof requires only the three named scripts.
- [x] Each in-scope requirement has an observable outcome or a stated project constraint.
- [x] The spec identifies decisions and assumptions that materially affect the proof. The owner's clarify answers of 2026-11-20 are recorded under Clarifications, and decisions 1 to 9 are owner decisions.
