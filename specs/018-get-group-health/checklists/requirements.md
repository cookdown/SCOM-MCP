# Specification quality checklist — 018 · Get group health

**Created** 2026-11-20 · [Spec](../spec.md)

- [x] The goal describes one operator outcome in plain language with an observable pass/fail check.
- [x] The expert supplied a suggested SDK call or console reference, a target criterion and the expected result. The candidate's C42/C14/Q33 references, its three-read call shape and its fixture group's recorded counts, repeated by a read-only probe on 2026-11-20.
- [x] The happy path demonstrates one qualifying client result. The named failure exercises the behavior under test: a real tool failure for a tool story, or detection of a failed assertion for a harness story. The owner's two acceptance checks are both success paths (scenarios 1 and 2), and the real failure, a call on the `Party Checkout` service, an object that is not a group, is its own third script (scenario 3), as the owner decided on 2026-11-20 (X-Q2). It rests on the Principle VI amendment in Constitution 2.3.0 (Dependencies).
- [x] The stop condition and out-of-scope list bound the work.
- [x] Any likely mistake is documented for tuning. The proof requires only the three named scripts.
- [x] Each in-scope requirement has an observable outcome or a stated project constraint.
- [x] The spec identifies decisions and assumptions that materially affect the proof. The owner's clarify answers of 2026-11-20 are recorded under Clarifications, and decisions 1 to 12 are owner decisions. No standing lab group has an Error direct member, so the fixture makes one with a lab write (decision 11); no fixture group holds both Error and Warning members, so Error before Warning in one list stays unverified.
