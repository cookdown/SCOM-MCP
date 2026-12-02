# Feature Specification — [story]

**Feature branch** [branch] · **Created** [date] · **Status** [status]

## Goal

[One sentence giving the operator request and the observable pass/fail condition.]

## Dependencies and assumptions

[Name the predecessor outcomes or shared contracts this story needs, or state none. Link their current records; distinguish proved behavior from unresolved assumptions. A draft may be prepared before its dependencies are complete. Implementation readiness is recorded in the plan after alignment.]

## Domain handoff

- **Expert's starting reference** — [SDK call the expert suggests, or the relevant console view or action they identify.]
- **Fixture** — [Link the fixture definition and its selection criterion.]
- **Expected result** — [Minimum structured result that answers the request.]
- **Likely mistake** — [If identified, describe the plausible misunderstanding and the intended behavior for later LLM tuning.]

## User Scenarios & Testing

1. **Happy path** — Given [qualifying target], when [MCP request], then [one observable success].
2. **Named failure path** — Given [one deliberate failure on the path this story proves], when [request], then [expected tool error, or failed assertion for a harness story].
3. **Second success path** (optional) — Given [second qualifying target], when [MCP request], then [one observable success]. Keep it only when the owner's acceptance checks need two success paths; otherwise delete it. A story keeps at most these three paths.

## Functional Requirements

- **FR-001** — [Behavior required for this outcome. Add a requirement only when this story needs it.]

<!-- For a new or changed operator-facing default or product maximum, record the owner's chosen value, its units, what omission means, the per-call override (if available), and the allowed range. Identify whether a maximum is product policy or a verified technical limit. -->

## Success Criteria

- **SC-001** — [What the structured client results must show to prove the goal. Reference each path above.]

## Stop condition

[State when to declare the verdict, the agreed timebox, and the first lab or SDK condition that would block the proof.]

## Out of scope

- [Operator expectation reserved for another story.]

## Decisions

[Record any scope-changing clarification and its source. Omit this section when none arose.]
