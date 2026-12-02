# Specification checklist — 013 Read one counter's history

**Date** 2026-11-20 · **Spec** [spec.md](../spec.md) · **Constitution** 2.0.0

- [x] The goal describes one operator outcome in plain language with an observable pass/fail check. (One counter's history over a window as a summary and at most 200 buckets. Pass is one no-window call on the SSRS fixture series, plus a wrong-owner error.)
- [x] The expert supplied a suggested SDK call or console reference, a target criterion and the expected result. (The console's Performance chart, and the prototype's C08, C33, C06 and C07. The fixture is read-only lab content shared with story 012.)
- [x] The happy path demonstrates one qualifying client result. The named failure exercises the behavior under test: a real tool failure for a tool story. (One call proves the window, state, bucket arithmetic and structure. The failure passes SQL01's operating-system series with the SSRS object ID, the likely mistake.)
- [x] The stop condition and out-of-scope list bound the work. (The stop condition names the missing sample, the missing fixture, an unreadable rule configuration and the client timeout, which the proposal lacked.)
- [x] Any likely mistake is documented for tuning. The proof requires only the two named checks, plus development checks for behaviour the happy path doesn't reach (SC-003).
- [x] Each in-scope requirement has an observable outcome or a stated project constraint.
- [x] The spec identifies decisions and assumptions that materially affect the proof. (013-Q1 to 013-Q4 are answered, 2026-11-20.)
- [x] No `[NEEDS CLARIFICATION]` marker remains. (013-Q1 to 013-Q7 answered; 013-Q7, raised by planning's probe, chose the rule's interval for `auto`.)
- [x] A new operator-facing default and maximum has the owner's values, what omission means, the per-call override and its range, and one named definition. (The owner confirmed the proposed values on 2026-11-20 (013-Q3): 24-hour window, 200 points, buckets, factor 3, 24-hour chunks, 5 gaps, 15-minute margin. Named definitions are the plan's.)

## Notes

- Principle IV: story 012's verdict is `proved`, so the full spec is allowed. Plan and tasks wait for the clarify round and alignment.
- This checklist follows stories 005 to 012, not the generic Spec Kit list.
- Introduced behaviour that the two checks and the development checks don't exercise is listed as unverified in SC-004.
- Two builder choices, `onlyNullSamples` as its own state and `summary.samples` counting nulls, are recorded under Decisions for the owner to see.
