# Specification Quality Checklist: List recent alerts

**Purpose**: Validate specification completeness and quality before proceeding to planning
**Created**: 2026-11-18
**Feature**: [spec.md](../spec.md)

## Content Quality

- [ ] No implementation details (languages, frameworks, APIs)
- [x] Focused on user value and business needs
- [ ] Written for non-technical stakeholders
- [x] All mandatory sections completed

## Requirement Completeness

- [x] No [NEEDS CLARIFICATION] markers remain
- [x] Requirements are testable and unambiguous
- [x] Success criteria are measurable
- [ ] Success criteria are technology-agnostic (no implementation details)
- [x] All acceptance scenarios are defined
- [x] Edge cases are identified
- [x] Scope is clearly bounded
- [x] Dependencies and assumptions identified

## Feature Readiness

- [x] All functional requirements have clear acceptance criteria
- [x] User scenarios cover primary flows
- [x] Feature meets measurable outcomes defined in Success Criteria
- [ ] No implementation details leak into specification

## Constitution (v1.2.0, Principles III, V, VI and VII)

- [x] One-sentence goal with a pass/fail check
- [x] Domain handoff (known SDK calls, known target, expected output, likely trap)
- [x] Stop condition
- [x] Explicit out-of-scope list
- [x] Single acceptance example
- [x] One operator outcome only
- [x] Exactly two tests (Principle VI), and the acceptance fixture can detect the likely trap (trap pair whose raised and modified order differ; before-window alert modified after `since`)
- [x] Tests run through Claude Code, Sonnet at medium effort, unattended, decided from structured results (Principle VI)
- [x] Nothing added that the story does not use (Principle V): one new method on the existing area, one Core result type, one tool on the existing `AlertTools`
- [x] Proof record in the spec folder and a terse `docs/` overview (Principle VII)

## Notes

- The four unchecked items are deliberate, as in stories 001 to 003. The owner's prompt names the SDK calls, the Adapter method and the code organisation, and constitution Principle II requires the known calls in the spec. The reader is a developer or the agent running the build.
- No [NEEDS CLARIFICATION] markers. The clarify round (2026-11-18, five questions) settled the open items: recent means time raised; every state including Closed; `since` defaults to 24 hours with no maximum; `limit` defaults to 25 with a ceiling of 200; the over-limit test makes one call.
- Added beyond the prompt:
  - Ties on `timeRaised` ordered by `id` ascending (FR-008), so the order is stable.
  - FR-009's "newest `limit`" is not checked by either test (owner declined the prefix check); the proof reports it as unverified.
  - Input validation returns `error` rather than clamping (FR-005), and a `since` with no offset is refused rather than guessed.
  - ~~Alert names, source names and IDs are sanitised in local results (FR-023).~~ Superseded 2026-11-18 by constitution 1.3.0: only passwords and secret keys are redacted.
- Plan risk (Assumptions): the validated SDK rows shape "newest first" in memory. If no reader returns rows newest first, FR-009 (newest `limit`) and FR-016 (bounded read) conflict; that is the story's first likely blocking condition.
- Secondary trap "criteria not in UTC" is not detectable in a UTC+0 lab; the spec says the proof reports it as unverified.
