# Feature Specification — 015 · Reject unsupported tool arguments

[Implementation plan](plan.md) · [Rerun instructions](proof.md)

## Goal

An MCP caller that supplies an unsupported argument receives a clear failure before the tool executes, rather than receiving results from a silently broader request.

## Dependencies and assumptions

- Existing accepted argument names, values, defaults and successful results remain the compatibility baseline. The dispatch filter matches argument names using ordinal comparison.

## Domain handoff

- **Starting reference** — Existing `scom_list_recent_alerts` with unsupported filters: adding `resolutionState: 0` or `computer: "AGENT01.scomlab.test"` returned the same broad alert population. Its advertised parameters are `since` and `limit`.
- **Fixture** — [Unsupported-argument criteria](../../tests/fixtures/015-reject-unknown-arguments.md), reusing an existing visible alert with independently recorded ID/window. The named failures extend the same supported request and require no write fixture.
- **Expected result** — The valid request still returns its qualifying alert; each unsupported-key request returns a machine-readable failure naming the tool, unsupported keys and accepted keys, with no alert payload and no tool execution.
- **Likely mistake** — Successful MCP transport is not evidence that the requested filter was applied.

## User Scenarios & Testing

1. **Happy path** — The reference client calls `scom_list_recent_alerts` with supported `since`/`limit` values for the known fixture. It receives the expected qualifying result with the existing success semantics.
2. **Named failure path** — One short parameterized check replays R04 and R07 with the fixture's valid `since`/`limit`. Both are rejected as unsupported arguments, with the offending keys and allowed keys visible. A focused host-level invocation check establishes that rejection occurs before the handler; a returned error alone cannot prove that nothing executed.

Retain these two client checks. Inspect the advertised catalogue for the schema rule and verify the dispatch boundary locally. Do not exercise write tools merely to prove shared argument rejection. Record the scope of the common-boundary evidence and any tool-specific behavior left unverified.

Both retained checks run unattended through Claude Code/Sonnet at medium effort and assert structured results, including the failure flag and recovery fields. Record exact client/model versions. Local dispatch inspection/probes support the no-execution claim without creating a third retained acceptance script.

## Functional Requirements

- **FR-001** — Validate supplied top-level argument names for every advertised tool against that tool's accepted input keys before invoking its handler. Unknown arguments cannot be ignored, dropped or passed through as though applied.
- **FR-002** — Publish `additionalProperties: false` on each tool's root input-object schema, with the accepted properties retained. Runtime validation is required even if a client ignores the schema. This does not prohibit keys inside an explicitly supported map-valued parameter.
- **FR-003** — Rejection is a failed MCP tool result with `isError: true`, a stable machine-readable unknown-argument code, the tool name, all offending key names, and accepted key names. Do not echo argument values or include a success payload. The error guides the caller to the installed schema/help rather than inventing a substitute filter.
- **FR-004** — No rejected request may invoke the target handler, query SCOM or perform a mutation. Do not retry or execute a partially accepted request.
- **FR-005** — Supported calls retain their existing behavior. Missing required parameters, invalid values, domain failures and confirmation results keep their existing handling. A mechanism that would change those contracts requires a scope decision rather than an incidental rewrite in this story.

## Success Criteria

- **SC-001** — The valid call retains its expected result and both recorded silent-filter reproductions become explicit failures.
- **SC-002** — Catalogue inspection and dispatch-boundary evidence establish schema/runtime agreement without claiming every tool's complete validation contract was retested.

## Stop condition

Stop after the two retained checks and bounded boundary verification establish the verdict. If the current MCP integration cannot reject keys before invocation without a broader dispatcher rewrite, record the blocker and obtain a scope decision instead of expanding the story.

## Out of scope

- Adding the unsupported filters, renaming parameters, adding aliases or tightening unrelated value validation.
- A universal outcome-envelope redesign, answer-quality grading, cache changes, write retries or new discovery tools.
- Changing every tool's historical proof or claiming this validates all existing domain errors.

## Decisions

- **Specification decision:** argument rejection is based on each tool's own schema, not a shared list of argument names across tools. `resolutionState` remains invalid on `scom_list_recent_alerts` even after story 016 adds it to `scom_find_alerts`.
