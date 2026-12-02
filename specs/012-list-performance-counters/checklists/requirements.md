# Specification checklist — 012 List an object's performance counters

**Date** 2026-11-19 · **Spec** [spec.md](../spec.md) · **Constitution** 1.5.0

- [x] The goal describes one operator outcome in plain language with an observable pass/fail check. (What counters SCOM holds for one object or its computer. Pass is one `scope: computer` call on SQL01\SSRS that lists two recorded series under their owners, with freshness, plus a not-found error.)
- [x] The expert supplied a suggested SDK call or console reference, a target criterion and the expected result. (The console's Performance view, and the prototype's C08, C32, C10, C14, C11, C33 and C39. The fixture is read-only lab content: SQL01\SSRS and SQL01's operating system.)
- [x] The happy path demonstrates one qualifying client result. The named failure exercises the behavior under test: a real tool failure for a tool story. (One call proves the computer walk, the grouping by owner, the filter and freshness. The failure passes story 005's alert ID, the likely mistake.)
- [x] The stop condition and out-of-scope list bound the work.
- [x] Any likely mistake is documented for tuning. The proof requires only the two named checks, plus the development checks for behaviour the story introduces that the happy path doesn't reach: the empty explanation (owner), the cap and the engine step.
- [x] Each in-scope requirement has an observable outcome or a stated project constraint.
- [x] The spec identifies decisions and assumptions that materially affect the proof. (Five were open, 012-Q1 to 012-Q5. The clarify round answered all five on 2026-11-19 and 2026-11-20, as Clarifications and Decisions record.)
- [x] No `[NEEDS CLARIFICATION]` marker remains. (The clarify round settled all five: 012-Q1, the object-set cap; 012-Q2, a top host that isn't a computer; 012-Q3, the shipped values; 012-Q4, cost and caching; 012-Q5, naming story 013's tool before it exists.)
- [x] A new operator-facing default and maximum has the owner's values, what omission means, the per-call override and its range, and one named definition. (FR-002 gives `limit` 50 by default, 1 to 200, and FR-004 a fixed 24-hour window, 9,999-row caps and a 200-object cap. They are the owner's values from 012-Q1 and 012-Q3, each with one named definition in `PerformanceCounterLimits`, as the plan's Limits table says.)

## Notes

- The owner's four answers from before the outline pass are recorded as the first session under Clarifications. The clarify round, taken one question at a time after story 011's proof, is the second session, and answered the five open questions with what story 011's build taught.
- Principle IV: this spec was written one story ahead, while story 011 had no verdict, at the owner's request. The clarify round and the plan waited for story 011's proof, so the departure is closed, as the plan's Constitution Check records.
- This checklist follows stories 005 to 011, not the generic Spec Kit list, for the reason story 008's checklist gives.
- The plan added the `Performance counters` section of `tests/fixtures/README.md`, and the SQL Server lab requirements to `tests/fixtures/lab/README.md`.
- Introduced behaviour that the two checks and the development checks don't exercise is listed as unverified in SC-004.
