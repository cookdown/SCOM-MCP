# Specification quality checklist — 015

**Date:** 2026-11-20 · **Spec:** [Reject unsupported tool arguments](../spec.md)

- [x] The goal describes one operator outcome with an observable pass/fail condition.
- [x] Existing tool behavior and the recorded R04/R07 reproductions supply the reference action, target criterion and expected result.
- [x] The happy path returns a qualifying alert; the named failure exercises unsupported keys on that same tool path.
- [x] The stop condition and out-of-scope list bound the work.
- [x] The silent-filter mistake is documented for tuning; exactly two client checks are retained.
- [x] Each requirement has an observable outcome or a stated compatibility constraint.
- [x] Dependencies, assumptions and decisions that materially affect the proof are identified.
