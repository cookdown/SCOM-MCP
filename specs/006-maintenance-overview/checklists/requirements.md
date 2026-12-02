# Specification checklist — 006 What's in maintenance now

**Date** 2026-11-18 · **Spec** [spec.md](../spec.md) · **Constitution** 1.4.0

- [x] The goal describes one operator outcome in plain language, with an observable pass/fail check.
- [x] The expert supplied a suggested SDK call, a target criterion and the expected result. (The C08 flag scan and the C23 window read come from prototype design notes (`maintenance-operations-table.md`) and the decompiled SDK. The fixture criteria are in the spec until this story adds them to `tests/fixtures/README.md`.)
- [x] The happy path shows one qualifying client result. The named failure exercises the behaviour under test: more objects than `limit`, which also fails an unbounded full sweep.
- [x] The stop condition and the out-of-scope list bound the work.
- [x] The likely mistakes (full sweep, one server as many rows, last-modified as start) are recorded for tuning. The proof needs only the two named checks.
- [x] Each in-scope requirement has an observable outcome or a stated project constraint.
- [x] The spec identifies the decisions and assumptions that materially affect the proof.

## Notes

- One clarify round was held during specify. The owner accepted the leanings: `limit` 25 by default, from 1 to 200 (FR-002); one row per object (FR-003); no schedule link (FR-007). No question is open.
- The happy path relies on the highest `limit` holding every object in maintenance in the lab. A Recursive start on one computer flags about 30 objects, so the maximum must be well above that.
- A second clarify round (the owner's request before planning) settled: the most recently changed objects first (FR-004), times as UTC with `Z` (FR-004), and a committed fixture script on the lab agent computers that the building agent runs on demand and that validates before writing the local file (FR-011).
- A third clarify round settled the fixture computers: SQL01 (Recursive) and AGENT02 (OneLevel).
- A fourth decision, after review, replaced the alert-fixture guard with sequencing. Story 004's fixture alerts are on SQL01 and AGENT02, so the guard would have refused both computers. Now the fixture's windows are open only during story 006 work, and story 006's scripts are not part of other stories' re-runs (FR-011).
- The local configuration must name the two agent computers before the fixture script can run. The tests refuse to start when the recorded windows end within 15 minutes.
