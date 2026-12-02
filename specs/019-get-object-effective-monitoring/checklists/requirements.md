# Specification quality checklist — 019 · Get object effective monitoring

**Created** 2026-11-20 · [Spec](../spec.md)

- [x] The goal describes one operator outcome in plain language with an observable pass/fail check.
- [x] The expert supplied a suggested SDK call or console reference, a target criterion and the expected result. The candidate's C39, C07 and C47 references and its two fixture objects, with counts, overrides and the prefilter repeated by a read-only probe on 2026-11-20 (unit monitors only); the aggregate and dependency monitor counts are the candidate's.
- [x] The happy path demonstrates one qualifying client result. The named failure exercises the behavior under test: a real tool failure for a tool story, or detection of a failed assertion for a harness story. The owner's two acceptance checks are the list (scenario 1) and the candidate's own incomplete override read (scenario 2), and the real failure, a call on story 005's alert ID, is its own third script (scenario 3), as the owner decided on 2026-11-20 (X-Q2). Constitution 2.3.0 includes the Principle VI amendment (Dependencies). The coordinator accepted check 2’s process-local timing control under the project owner's fixture authorization. The plan records qualification and the retained check passed.
- [x] The stop condition and out-of-scope list bound the work.
- [x] Any likely mistake is documented for tuning. The proof requires only the three named scripts.
- [x] Each in-scope requirement has an observable outcome or a stated project constraint.
- [x] The spec identifies decisions and assumptions that materially affect the proof. The owner's clarify answers of 2026-11-20 are recorded under Clarifications, and decisions 1 to 17 are owner decisions. The prefilter's two-object basis, monitoring-level semantics, and the pack-resolution failure stay unverified. The coordinator-accepted timing control qualified in the SDK verifier and passed the retained MCP check.
