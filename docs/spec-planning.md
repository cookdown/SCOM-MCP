# Preparing and aligning stories

**Reader:** the owner coordinating the queue and the builder about to implement or integrate a story.

The [constitution, Principle IV](../.specify/memory/constitution.md#iv-prepare-ahead-control-implementation) allows advance specs, plans and tasks, with a readiness check before implementation. The plan holds the canonical alignment and ownership record. Earlier story verdicts retain their original meaning.

The [coordinated story operating plan](coordinated-story-flow.md) assigns one Astra coordinator, one builder and an independent reviewer, with at most one story in review/rework and its immediate independent successor building. Use it when the owner selects that flow; the mechanics below apply to every queue.

## Draft PR queue

Use one branch and draft PR per story, carrying its spec, plan, tasks, implementation and proof through the same review history. For example, 014 targets `main`, 015 targets 014's branch, and 016 targets 015's branch. These are intended landing relationships, not claims that the stories depend on one another's behavior. Record actual dependencies separately. A preparation-only PR is an explicit exception and does not complete the story.

The plan records the story PR, declared target/predecessor PR, branch fork point, landing order and scope of the owner's execution/merge authorization. Until a plan exists, keep that information in the spec's dependency/decision notes. The PR description links to that record rather than duplicating it.

1. **Prepare:** draft and clarify the spec, then plan and create tasks as far ahead as useful. Keep later PRs draft. A complete plan is still provisional until alignment and an implementation assignment exist.
2. **Pick up:** in the serial queue, wait until the preceding PR has landed, unless the coordinator releases an eligible independent successor under the selected coordinated flow or the owner authorizes an implementation pair under Principle IV. Fetch and inspect the latest declared target, preserve local work, and update only this story's branch. At normal pickup after predecessors land, move it onto current `main` and retarget its PR there. An early independent builder also starts from current `main`, carrying only its own changes and retaining the landing order. Run explicit-story alignment, reconcile artifacts and assign the lab/session before building.
3. **Build and prove:** complete the agreed work and retained checks (two, or three with a second success path), record the proof and documentation, and hand back the lab/fixtures. Refresh and align again if the target changes; inspect affected checks and preserve historical evidence.
4. **Review and merge:** review the completed diff against current `main` with an independent reviewer. Address findings and satisfy the constitution's [review and merge gate](../.specify/memory/constitution.md#review-and-merge). The PR records the reviewed head/base revisions and evidence. Recheck them immediately before merging. Existing owner authorization for the named queue covers a merge once the gate passes.
5. **Advance:** after the merge, obtain a checkpoint from any active next builder before updating its worktree onto `main`. Confirm its remaining diff and align before its work begins or resumes. Rewriting a parent branch may require updating descendants; preserve each story's commits and update their recorded fork cutoffs. Never merge a child PR into an unmerged predecessor just to collapse the stack.

Updating a PR's base is separate from updating its branch. In particular, after a [squash merge](https://docs.github.com/en/pull-requests/reference/pull-request-merges), replay only the next story's changes onto `main`; do not accidentally carry the old predecessor commits into its PR. Use the recorded fork point and inspect the result. Coordinate any history rewrite with the branch owner and use an expected-head lease when pushing it. Changing the base can also invalidate review context, as [GitHub documents](https://docs.github.com/en/pull-requests/how-tos/create-pull-requests/changing-the-base-branch-of-a-pull-request); a review against a predecessor is not final approval of the diff against `main`.

### Next-action labels

An open story PR has exactly one current `Spec: …` label. It tells the next worker what to do; the linked artifacts and current evidence decide whether the transition is valid. Labels do not claim a lab or override the concurrency rules.

In the coordinated flow, `Spec: Needs Review` triggers the independent watcher. The reviewer owns `Spec: Needs Rework` and `Spec: Ready to Merge`; the coordinator owns capacity, blocker routing and merge. A successor awaiting its predecessor's integration stays draft with `Spec: Needs Align` even if its own proof is complete.

| Label | Next action |
| --- | --- |
| `Spec: Needs Clarification` | Resolve an outcome-changing owner decision; skip this state when none is open. |
| `Spec: Needs Planning` | Create or reconcile the implementation plan. |
| `Spec: Needs Tasks` | Turn the agreed plan into the bounded task list. |
| `Spec: Needs Align` | Refresh the declared target, then reconcile preparation against the current base. |
| `Spec: Needs Build` | Alignment is ready; an authorized builder can start with the recorded assignment. |
| `Spec: Building` | The assigned builder is preparing live fixtures, implementing, proving or running integration fixes/checks. |
| `Spec: Needs Review` | Implementation and proof are complete; review the final diff against `main`. |
| `Spec: Needs Rework` | Address actionable review findings and recheck the affected behavior. |
| `Spec: Ready to Merge` | Review and checks satisfy the gate; verify current head/base and merge authorization. |
| `Spec: Blocked` | Resolve the recorded blocker; the PR links to the reason and the step to resume. |

The usual path is Planning → Tasks → Align → Build → Building → Review → Merge. Clarification, rework and blocked are branches of that path, not mandatory stages. A material dependency/target change returns the story to `Spec: Needs Align`; alignment may then return it to planning or tasks. A blocked story stays visibly blocked until its recorded condition is resolved. Merge/closed status comes from GitHub, so there is no `Spec: Built` or `Spec: Done` label. Keep GitHub's draft/ready state consistent: planning and building stay draft; completed work becomes ready for final review, and material rework returns it to draft.

## Select the story explicitly

For a queued story, name its directory in the request:

```text
/speckit-align specs/012-list-performance-counters --check-only
/speckit-align specs/012-list-performance-counters
/speckit-clarify specs/012-list-performance-counters
/speckit-plan specs/012-list-performance-counters
/speckit-tasks specs/012-list-performance-counters
/speckit-implement specs/012-list-performance-counters
```

These are agent commands, not PowerShell commands. Only use the stages the story needs; alignment can reconcile an existing plan without regenerating it.

**Target resolution for repository skills:** an explicitly named story directory takes precedence over the active feature. Resolve it within the selected repository, then scope `SPECIFY_FEATURE_DIRECTORY` to that path and `SPECIFY_FEATURE_NO_PERSIST=1` for each helper-script invocation. Restore prior environment values afterward, including when a helper fails. Keep the same resolved target through the command and its hooks. With no explicit target, use the existing active feature. Confirm the returned `FEATURE_DIR`; do not infer it from a branch name, the largest story number or the last story discussed. Alignment and analysis never change `.specify/feature.json`.

Separate worktrees have separate feature selection and working files. Preparing another story in a worktree changes neither an active builder's target nor its implementation assignment.

## What alignment does

[`speckit-align`](../.claude/skills/speckit-align/SKILL.md) reads the current constitution, actual dependency proofs, relevant code/contracts and the target's assumptions. It makes evidence-determined corrections to the target's preparation artifacts. It reports choices that would change the agreed outcome rather than deciding them implicitly. `--check-only` produces the same assessment without edits.

`Preparation: Ready` is a statement about the inspected baseline, not a proof verdict. Missing plans/tasks, unfinished dependencies, absent implementation changes or unresolved owner decisions keep it provisional. A prior verdict does not establish readiness if the code it proves is missing from this worktree. Unrelated lower-numbered stories do not block a target.

`/speckit-implement` runs alignment before implementation hooks or application edits, then rereads the reconciled artifacts. It records `Implementation: Active` when work actually starts and `Closed` after the verdict and declared lab/fixture handoff. A coordinator-directed checkpoint with confirmed handback may set `Parked` while work remains; it carries no verdict and requires assignment/alignment before resuming. An independent alignment invocation preserves that status and ends at preparation.

## Two labs and two implementations

This section covers separately authorized two-builder assignments. The coordinated flow reserves the second lab for its independent reviewer and keeps one builder.

Use Principle IV's concurrency check in both plans before activating a pair. Record the named pair, accountable owners, worktree/branch assignments, lab profiles/groups/identities, fixture ownership, shared edits/contracts, integration order and affected checks. A spare lab does not settle a shared API or cache dependency. These assignments require coordination by the owner; the Markdown records do not provide locking.

Keep credentials and raw results in each worktree's ignored local locations. Shared fixture definitions can be versioned together; mutable fixture values and lab writes belong to the assigned story and lab. Record the environment and tested revision when reporting the result. Keep generated summaries in the ignored story result directory.

After the first story merges, bring the remaining story onto the agreed integrated base using the normal Git workflow, run alignment again, and check affected behavior before merging. Two separate green branches do not establish that their combined revision works. Reuse matching evidence only where behavior, environment and identity remain applicable under Principle VI.

An alignment review of a proved but unmerged story preserves its original verdict and current implementation status; the review itself needs no implementation slot. Preparation remains provisional until affected checks have matching evidence for the combined revision. An explicit integration request to `/speckit-implement` may carry out the identified fixes/rechecks once artifacts are reconciled, dependencies and decisions are settled, and an assignment is available under Principle IV. That work becomes Active, even if the original tasks are complete; preserve those task marks and link dated integration evidence from the plan. Failed or missing verification keeps preparation provisional. Close the assignment after recording the integration outcome and completing its lab/fixture handoff.

## Existing stories and tooling

Adopt the alignment/ownership sections when a queued story next enters implementation; no bulk rewrite of completed specs is needed. Read the constitution and skills from the worktree being used. The new skill is repository-owned, and the existing Spec Kit entrypoints contain project-specific integration instructions; preserve or reconcile those local changes during a Spec Kit upgrade.

When using the optional Codex Fast Lab environment, create an ignored `.codex/config.toml` in the primary checkout before starting a worktree. An empty file works when no local settings are needed. The environment setup copies it into the worktree.
