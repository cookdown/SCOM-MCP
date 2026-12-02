# Coordinated story flow

**Reader:** the project owner, the Astra coordinator, story builders and the independent PR watcher.

**Operating plan:** one coordinator manages a named queue, one story builds on Fast Lab, and the preceding story can be reviewed on the other assigned lab. Later stories prepare. [Constitution IV](../.specify/memory/constitution.md#iv-prepare-ahead-control-implementation) sets the authority and limits; [queue mechanics](spec-planning.md#draft-pr-queue) define branch refresh, labels and the merge gate.

## Roles and capacity

| Role | Owns |
| --- | --- |
| Owner | Outcomes, queue authorization, lab availability and decisions at genuine scope/fixture blockers. |
| Master Astra coordinator | Queue order, worktree/chat assignments, stage handoffs, the two-story limit, branch refresh, lab allocation, rework priority and gated merges. |
| Story chat | Its spec, plan and tasks during preparation; product changes, fixtures and proof only after release to the build slot. One writer per worktree. |
| Independent reviewer | A separate checkout of the submitted head, review-lab checks and the review decision. Findings return to the builder for fixes. |

There can be **one oldest story awaiting review, under review, awaiting merge or needing rework, plus its immediate successor building or waiting for integration**. Completing the successor's build does not open a place for a third story. Parked and blocked stories continue to count. Reordering or withdrawing one needs an explicit owner decision. Preparation may continue across later worktrees, using offline inspection and clearly marked assumptions; those chats do not use either lab or edit product code.

The build slot includes live fixture preparation, SDK probes, implementation, proof, rework and integration checks. The review lab belongs to one reviewer at a time. Record the actual profiles, management groups, effective identities and fixture ownership in the relevant plans. Check existing assignments before using either lab; no silent fallback to another profile. A second lab supplies independent evidence, not proof that separately tested revisions work when combined.

## Start a queue

The owner names the stories, order, authorized phases and labs, and identifies the reviewer. The coordinator keeps a short roster in its chat linking each PR, story plan, chat and worktree. Story plans remain the canonical ownership/alignment records; GitHub labels show the next action. Do not copy proofs into a second queue ledger.

Create or select one chat and isolated worktree per story. Confirm repository, branch and HEAD before dispatch or staging. Keep active worktrees outside disposable output directories. Assign a preparation-only stage explicitly when requesting `/speckit-plan` or `/speckit-tasks`; neither command grants the build slot. Review the result of each stage before releasing the next. Ask for decisions only where existing authorization and artifacts do not settle them.

Example kickoff:

```text
Coordinate stories <IDs in landing order> using docs/coordinated-story-flow.md.
Authorize <preparation / implementation / proof / review fixes / gated merge>.
Build lab: <local profile>. Review lab: <different local profile>.
Reviewer: <watcher/chat>. Use separate story chats/worktrees.
Keep one story in review/rework and only its next independent successor building.
```

## Release, prove and review

1. **Prepare ahead.** Preserve one operator outcome per story. Plans name actual dependencies, shared files/contracts, minimum fixture and uncertain SDK behavior. Tasks normally remain three concrete steps: implement, prove the retained paths, record and hand back. Live fixture facts stay provisional until checked in an assigned slot.
2. **Release one builder.** Refresh the declared target outside alignment and inspect the remaining diff. Run explicit-story alignment; confirm ownership, dependencies and any fixture gate before product edits. For an early independent successor, replay only its own preparation onto current `main` and target its draft PR there, retaining the landing order. In its plan, link the predecessor's plan/frozen review head and record the independence and assignment check. Preserve the submitted review head. A dependency on its unmerged contract prevents early release.
3. **Establish the fixture.** Before generating data, inspect existing qualifying rows and any creation limits. Use an owned disposable target, test a canary, then pace only the required deficit and verify each batch. Record cleanup and stop conditions. A fixture blocker gets `Spec: Blocked`, a concrete handback and an owner decision under Constitution I; it does not justify weakening acceptance or disabling lab controls.
4. **Build and prove.** Check affected schema, help and shared dispatch behavior alongside the implementation. Retain exactly the agreed client checks: two, or three when the spec keeps a second success path. Match tool inputs and results by call ID; assert JSON types when they matter, without language coercion. Record what the client actually sent. Bounded direct probes may support a claim but must be distinguished from client evidence.
5. **Hand off the oldest story.** Complete its tasks, proof, overview and build-lab handback. Target current `main`. After the final commit, record the submitted head, current remote main tip, tested revision and evidence in the PR description, then make the PR ready and set `Spec: Needs Review`. This label is the watcher's trigger. Keep the submitted head unchanged during review. The coordinator can now release the immediate independent successor if the two-story check passes.

The watcher checks the exact submitted head in its own worktree and selects relevant checks on its assigned review lab. Use that lab's independently selected fixtures and identity. Reuse the existing acceptance scripts where applicable, with raw output isolated locally. Record review evidence with the head/base, environment and check scope in the PR; keep the builder’s run local to its worktree. Additional review runs do not require additional retained acceptance scripts. Missing required review evidence prevents approval; record an environmental blocker rather than presenting it as a product defect.

Existing acceptance scripts write local summaries under the story’s ignored `tests/results/` directory. Rerun the script in the reviewer’s checkout for an independent result. Keep the review evidence and its environment in the PR, distinct from the builder's proof.

Before either review decision, the reviewer records fixture cleanup, any retained state and explicit review-lab handback in the PR. If handback is incomplete, report that the lab remains occupied; the coordinator records the blocker and prevents reassignment. After handback, the reviewer posts actionable findings and sets `Spec: Needs Rework`, or records no must-fix findings and sets `Spec: Ready to Merge`. The builder never approves itself. The coordinator manages `Spec: Blocked` for an unresolved environment/owner decision and records the step to resume. No label alone releases a lab or satisfies a merge gate.

## Rework and integration

Rework on the oldest story has priority. If its successor is building, request a checkpoint and wait for acknowledgement: preserved code/task progress, stopped work and a recorded fixture/lab handback. Mark it `Implementation: Parked`, keep it draft, and use `Spec: Needs Build` or `Spec: Needs Align` according to the next action. Only then release the older builder for fixes. A scheduling checkpoint carries no proof verdict. When resuming, refresh, align and reacquire the build slot. Do not start a third story to fill the pause.

If the successor finishes first, keep it draft with `Spec: Needs Align` and a note that integration awaits the predecessor. Once the oldest PR merges, checkpoint any active successor before changing its worktree. Refresh it onto integrated `main`, inspect only its own diff, align and run affected checks. Preserve the original proof and append dated integration evidence. Reuse unchanged evidence only under Constitution VI. Then release its review and, if eligible, the next independent builder.

The coordinator verifies the review's exact head and **current remote main tip** immediately before merge, using `git ls-remote origin refs/heads/main` or resolving `origin/main` after a fresh fetch. A local `main` branch or the PR's recorded proof/base SHA can lag that tip. If either revision moved, assess the delta and renew alignment, affected verification and independent review. Documentation-only changes can reuse matching runtime evidence, with the reviewed new base and reason recorded explicitly. Preserve branch protection and landing order. Coordinate history rewrites with the worktree owner, use the recorded fork cutoff and an explicit expected-head push lease, and update descendants' cutoffs after restacking.

## Coordination lessons

The coordinated flow allows one story in review and its immediate independent successor in build. Its throughput depends on review and fixture availability.

| Observed lesson | Apply it |
| --- | --- |
| 014 supplied offline help; later tools and errors needed matching guidance. | Plan schema/help/dispatcher impacts in the same story. |
| 015's client sent string `"0"`; a coercing assertion initially hid the difference. | Inspect actual wire inputs and separate client results from direct probes. |
| 016's burst suspended fixture generation; paced cohorts later met the original criterion. | Budget fixture preparation, verify canaries and use observed lab limits. Its successful pacing is evidence for that lab/session. |
| 016's reviewed main moved after proof, through historical documentation changes only. | Check the live main ref and record justified evidence reuse against the reviewed pair. |

After the next queue, use existing plan/proof timings and PR history to compare fixture wait, review wait, rework and integration cost. Record only concrete improvements here. Keep durable authorization, capacity and proof rules in the constitution; refine operating steps here as evidence arrives.
