# Specification quality checklist — 021 · Get SCOM overview

**Created** 2026-11-20 · [Spec](../spec.md)

- [x] The goal describes one operator outcome in plain language with an observable pass/fail check.
- [x] The expert supplied a suggested SDK call or console reference, a target criterion and the expected result. The candidate's C15/Q01/F15 references, its count call and criteria, its fixture roles and its lab values, repeated by a read-only probe on 2026-11-20 (31 open, 5 raised in 24 hours, 1 of severity 2, each matching an in-memory filter of a partial read of all 68 retained alerts).
- [x] The happy path demonstrates one qualifying client result. The named failure exercises the behavior under test: a real tool failure for a tool story, or detection of a failed assertion for a harness story. The owner's two acceptance checks are both success paths (scenarios 1 and 2), and the real failure, an `hours` of 169 refused before SCOM, is its own third script (scenario 3), as the owner decided on 2026-11-20 (X-Q2). That rests on the Principle VI amendment in the integrated base (Dependencies). The candidate's partial failure (one count failing), an open decision rather than one of its checks, has no read-only route in the lab and stays unverified.
- [x] The stop condition and out-of-scope list bound the work.
- [x] Any likely mistake is documented for tuning. The proof requires only the three named scripts.
- [x] Each in-scope requirement has an observable outcome or a stated project constraint.
- [x] The spec identifies decisions and assumptions that materially affect the proof. The owner's clarify answers of 2026-11-20 are recorded under Clarifications, and decisions 1 to 12 are owner decisions. Check 1 needs a lab write for a recent alert in custom state 160 (decision 8); the other roles were present in the probe, though the older alert modified inside the window, like check 2's crossing alert, may need an owner change (a lab write) by the time of the run. Under the 168-hour maximum the probe's crossing alert ages out about 30 hours after the probe, so the crossing alert is chosen at recording.
