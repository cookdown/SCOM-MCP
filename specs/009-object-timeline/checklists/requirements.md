# Specification checklist — 009 What happened to this object

**Date** 2026-11-19 · **Spec** [spec.md](../spec.md) · **Constitution** 1.5.0

- [x] The goal describes one operator outcome in plain language with an observable pass/fail check. (What happened to one object over a window, in one list. Pass is every recorded fixture entry at its recorded time, in order, with the first-added date, plus a not-found error.)
- [x] The expert supplied a suggested SDK call or console reference, a target criterion and the expected result. (The SDK calls are prototype C03, C04, C08, C11, C13, C20, C23 and C34. The fixture is a lab agent computer, AGENT01 in this lab, prepared before each run with an entry from each of the five sources. The expected result is stated.)
- [x] The happy path demonstrates one qualifying client result. The named failure exercises the behavior under test: a real tool failure for a tool story. (One call with the fixture alert's ID and defaults, which must show all five fixture entries. The failure passes story 005's alert ID as `objectId`, the alert-for-object mistake, and expects an `error`.)
- [x] The stop condition and out-of-scope list bound the work.
- [x] Any likely mistake is documented for tuning. The proof requires only the two named checks.
- [x] Each in-scope requirement has an observable outcome or a stated project constraint.
- [x] The spec identifies decisions and assumptions that materially affect the proof.
- [x] A new operator-facing default and maximum has the owner's values, what omission means, the per-call override and its range, and one named definition. (FR-003: `hours` 24 by default, 1 to 168. FR-006: `limit` 50 by default, 1 to 200; event messages cut at 1,000 characters; an events read stops after scanning 2,000 events; object set capped at 500. FR-007: 30-second source time limit, not overridable. FR-008: cache expiry 600 seconds, not overridable.)

## Notes

- One clarify round was held during specify (cache clear, fixture, shipped limits), and the owner took the recommended answers. At the owner's request, a second round followed before planning: the source time limit, cache reuse with a larger `limit`, newest-first order, merged maintenance windows and `maintenanceOngoing`. After planning, a third round settled the 2,000-event scan, walking through groups inside a subtree, an empty `include` reading all five sources, and the 1-hour minimum window. The second and third rounds go beyond Principle III's one round, and the plan records both. No `[NEEDS CLARIFICATION]` marker remains.
- This checklist follows the project's constitution-aligned format, as story 007's did, rather than Spec Kit's generic one. The generic item "no implementation details" conflicts with Principle II's domain handoff, which names SDK calls.
- The spec relies on constitution 1.5.0, which allows the state cache.
- Numbered 009 at the owner's request, because 008 is in use in another chat.
- The plan added the `Object timeline` section to `tests/fixtures/README.md`. The fixture alert's object is the timeline's target, and every other fixture entry is on it or an object it hosts (owner, plan review). The owner makes the five entries within 12 hours before each run, and `Get-TimelineFixture.ps1` records them from SCOM in `tests/fixtures/local/expected-object-timeline.json`.
- No builder assumption is open. The owner confirmed the 1-hour minimum and walking through groups inside a subtree in the third round.
- The plan decided that the event window filters on when an event happened (time generated), the same time each entry is placed at ([research R5](../research.md#r5-alerts-events-and-task-runs-one-recursive-read-each)).
