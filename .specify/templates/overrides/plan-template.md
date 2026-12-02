# Implementation Plan — [story]

**Spec** [link] · **Date** [date] · **Branch** [branch]

**Implementation** Not started

## Pre-implementation alignment

**Preparation** Provisional

[Canonical readiness record: reviewed base commit/date and relevant uncommitted changes; constitution version; required dependency proofs/revisions and whether their changes are present locally; material reconciliations and unresolved decisions. Mark Preparation Ready only after `/speckit-align` establishes readiness. Recheck after dependency or integration-base changes. Implementation is Not started, Active, Parked or Closed; a scheduling checkpoint carries no verdict.]

## Ownership and concurrency

[Name the owner, branch/worktree, assigned lab/profile/group/identity, fixture ownership/handoff and result destinations; never include credentials. Default to serial implementation. For an owner-authorized pair, link the partner plan and record independent outcomes, shared file/contract ownership, merge order and affected checks after integration. If a dependency is unresolved, preparation remains provisional.]

[If using the coordinated flow, name the coordinator, story chat and reviewer. An early successor links the oldest story's plan/frozen review head and records the one-review/one-builder capacity check, independence/shared edits and separate assignments, without editing the submitted head. A parked story records its checkpoint, handback and resumption step. Keep per-story detail here and follow the operating plan rather than copying it.]

For a queued story, record its PR, declared target/predecessor, branch fork point, landing order and execution/merge authorization here. Refresh the target before alignment. Follow the [draft PR queue](../../docs/spec-planning.md#draft-pr-queue); final review and merge must use current `main` and the constitution's review gate.

[Coordinated story flow](../../docs/coordinated-story-flow.md).

## Approach

[Name the existing host tool, connection or adapter path this story will use or change. Cite the SDK call or console behavior that supports the approach. Give paths only for files the story needs, including affected schemas, help and shared dispatch contracts.]

<!-- When the story changes a default or product maximum, identify its one named definition and the callers, validation and tool descriptions that use it. Persistent override loading belongs to its own story. -->

<!-- For an uncertain SDK overload, tools/scom/Invoke-ScomSdkProbe.ps1 allows offline inspection or an explicit lab query. Keep throwaway experiments local. -->

## Live proof

[Link the fixture definition under `tests/fixtures/` and identify the short client checks (the happy path, the named failure and any second success path the spec keeps), and the prerequisites for rerunning them. State the relevant timebox or blocker from the spec.]

[If fixtures must be created, record the minimum population, canary/pacing method, observed limits, verification and cleanup. Establish feasibility in the assigned build slot before product edits. Match actual MCP inputs/results; use JSON-type assertions where type matters and distinguish client evidence from direct probes.]

## Constitution Check

[Check the approach against the current constitution. Confirm the single operator outcome, the retained checks (two, or three with a second success path), and the architecture constraints affected by this change. Record deviations below.]

## Complexity Tracking

[For an exception, give the reason and the simpler alternative considered. Omit this section when there are no exceptions.]
