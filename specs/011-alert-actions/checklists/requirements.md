# Specification checklist — 011 List the actions for an alert

**Date** 2026-11-19 · **Spec** [spec.md](../spec.md) · **Constitution** 1.5.0

- [x] The goal describes one operator outcome in plain language with an observable pass/fail check. (What an operator can do next about one alert. Pass is one call on the fixture monitor alert returning every part, plus a not-found error.)
- [x] The expert supplied a suggested SDK call or console reference, a target criterion and the expected result. (The console's Tasks pane, Health Explorer and Alert Properties, with prototype C17, C13 and C06. The fixture is one full fixture alert from a copy of the Q09 pack.)
- [x] The happy path demonstrates one qualifying client result. The named failure exercises the behavior under test: a real tool failure for a tool story. (One call proves every part. The failure passes story 007's object ID, which is the likely mistake.)
- [x] The stop condition and out-of-scope list bound the work.
- [x] Any likely mistake is documented for tuning. The proof requires only the two named checks, plus the three development checks SC-003 names, because the story introduces the cap and the rule-alert shape.
- [x] Each in-scope requirement has an observable outcome or a stated project constraint.
- [x] The spec identifies decisions and assumptions that materially affect the proof. (011-Q1 to 011-Q4 were resolved in the 2026-11-19 clarify round, recorded under Clarifications: the kept story-011 fixture object, the pack in `tests/fixtures/lab/management-packs/`, `enabled` on diagnostics and recoveries, and a 1,000-character description cap. The round also settled the shared state read and kind mapping, and the monitor cache.)
- [x] No `[NEEDS CLARIFICATION]` marker remains.
- [x] A new operator-facing default and maximum has the owner's values, what omission means, the per-call override and its range, and one named definition. (FR-002: `limit` 50 by default, 1 to 200, one named definition. FR-004: descriptions cut at 1,000 characters, the owner's value, with no override.)

## Notes

- The owner's eleven answers in the proposal are recorded as the first 2026-11-19 session under Clarifications, and the clarify round, with what story 010's build taught, as the second.
- Principle IV: this spec was written while story 010 had no verdict, at the owner's request. Story 010 has since been proved, so the departure is closed. The clarify round and the plan ran after that proof.
- This checklist follows stories 005 to 010, not the generic Spec Kit list, for the reason story 008's checklist gives.
- The plan adds the `Alert actions` section of `tests/fixtures/README.md`.
- Introduced behaviour that the two checks and the development checks do not exercise is listed as unverified in SC-004.
