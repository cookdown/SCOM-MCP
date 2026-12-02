# Specification checklist — 005 Explain one alert

**Date** 2026-11-18 · **Spec** [spec.md](../spec.md) · **Constitution** 1.4.0

- [x] The goal describes one operator outcome in plain language with an observable pass/fail check.
- [x] The expert supplied a suggested SDK call or console reference, a target criterion and the expected result. (C04 and C05 from the owner's handoff notes; criteria in [tests/fixtures/README.md](../../../tests/fixtures/README.md#alert-details).)
- [x] The happy path demonstrates one qualifying client result. The named failure exercises the behavior under test: a real tool failure for a tool story. (The happy path makes two calls, one per workflow kind, by owner decision. The failure is a GUID that is no alert, returning an `error`.)
- [x] The stop condition and out-of-scope list bound the work.
- [x] Any likely mistake is documented for tuning. The proof requires only the two named checks.
- [x] Each in-scope requirement has an observable outcome or a stated project constraint.
- [x] The spec identifies decisions and assumptions that materially affect the proof.

## Notes

- One clarify round was held during specify (happy-path alerts, not-found behaviour, context cap). No question is open.
- The fixture values must be recorded in `tests/fixtures/local/expected-alert-details.json` before the tests can run. The plan should schedule that as the first owner task.
