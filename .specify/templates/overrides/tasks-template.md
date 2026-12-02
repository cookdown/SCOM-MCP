# Tasks — [story]

**Spec** [link] · **Plan** [link]

**Before implementation:** run `/speckit-align` for this story. Use the plan's readiness and ownership/concurrency record; preparing this task list does not start the build. Re-align after an integration-base change and identify the affected checks to rerun.

**Queued PRs:** refresh the plan's declared target before alignment. After proof and handoff, follow the [draft PR queue](../../docs/spec-planning.md#draft-pr-queue) through independent review of the final diff against `main` and the constitution's merge gate. Completed task boxes alone do not authorize a merge.

**Coordinated flow:** obtain the build slot before live fixture work or product edits. Complete the plan's fixture feasibility gate before T001. Checkpoint/hand back before parking for older-story rework; preserve completed tasks and align on resumption. A proved successor stays draft pending predecessor integration. Follow the [operating plan](../../docs/coordinated-story-flow.md).

## User Story 1 — [operator outcome]

- [ ] T001 [US1] Implement [minimum behavior] in [affected paths from plan], including affected schema/help and shared contracts.
- [ ] T002 [US1] Prove the happy path [one qualifying MCP result] and the named failure path [tool error, or failed assertion for a harness story], plus the second success path [second qualifying MCP result] only when the spec keeps one. For each path, link the script and identify its prerequisites. Match actual call inputs and structured results; assert JSON types where relevant. Save each new passing result locally under the owning story's ignored `tests/results/`.
- [ ] T003 [US1] Record rerun steps, fixture links and coverage limits in `specs/<story>/proof.md`. Keep the client version/model, effective identity, timings and handback with the local run. Add the terse `docs/<story>.md` overview with its material caveat. After the final commit, record the submitted head, current remote main tip and tested revision in the PR description for review.

<!-- Replace placeholders with concrete paths and observable outcomes. Split a task when a real dependency or separate owner needs it. The shared harness lives under tests/ and fixture definitions under tests/fixtures/. -->
