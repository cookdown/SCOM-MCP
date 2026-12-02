# Specification checklist — 010 Update one alert

**Date** 2026-11-19 · **Spec** [spec.md](../spec.md) · **Constitution** 1.5.0

- [x] The goal describes one operator outcome in plain language with an observable pass/fail check. (Change what SCOM holds on one alert. Pass is the fixture rule alert closed with four values and a comment, plus the unknown-code error.)
- [x] The expert supplied a suggested SDK call or console reference, a target criterion and the expected result. (The console's Alert Properties dialog and `Set-SCOMAlert`, with prototype C21, C30, C02 and D07. The fixture is the story's own rule and monitor alerts.)
- [x] The happy path demonstrates one qualifying client result. The named failure exercises the behavior under test: a real tool failure for a tool story. (One call closes the fixture rule alert with four values. The failure passes a resolution state code that is absent from the catalogue, which SCOM itself would store without complaint.)
- [x] The stop condition and out-of-scope list bound the work.
- [x] Any likely mistake is documented for tuning. The proof requires only the two named checks, plus the two development checks that Principle VI asks for because the story introduces the confirmation question and SCOM's refusal, and the re-runs of earlier stories' scripts in SC-005, because the story changes their code.
- [x] Each in-scope requirement has an observable outcome or a stated project constraint.
- [x] The spec identifies decisions and assumptions that materially affect the proof. (The owner answered the three questions the draft raised, then four questions and two follow-ups in the clarify round, all on 2026-11-19.)
- [x] No `[NEEDS CLARIFICATION]` marker remains. (The two follow-ups on the cache-dirty flag were the last: all three existing catalogue lookups set it, and nothing reads it yet.)
- [x] A new operator-facing default and maximum has the owner's values, what omission means, the per-call override and its range, and one named definition. (FR-002: the text limits are SCOM's, not product policy, and each has one named definition. Omitted inputs are unchanged. `confirmMonitorClose` defaults to `false`.)

## Notes

- Clarifications holds three 2026-11-19 sessions:
  - the owner's ten answers in the proposal;
  - the owner's answers to the three questions the draft raised;
  - the clarify round, run after story 009 was proved: four questions and two follow-ups.

  That is more than Principle III's one round, at the owner's request, as stories 008 and 009 recorded theirs. No question is open.
- Principle IV: this spec was written while story 009 had no verdict, at the owner's request. Story 009 has since been proved, so the departure is closed. The plan's Constitution Check records it as closed, as story 009's did. Stories 011 to 013 have outlines only.
- Principle V: FR-010's cache-dirty flag is set in this story but read by none, at the owner's request. The plan's Complexity Tracking records it.
- This checklist follows stories 005 to 008, not the generic Spec Kit list, for the reason story 008's checklist gives.
- The plan adds the `Alert update` section of `tests/fixtures/README.md`. The build adds the story-010 object to `tests/fixtures/lab/README.md`. The fixture script records the values in `tests/fixtures/local/expected-update-alert.json` before the tests run.
- Introduced behaviour that the two checks and the two development checks do not exercise is listed as unverified in SC-004. SC-005 re-runs every earlier story's scripts.
