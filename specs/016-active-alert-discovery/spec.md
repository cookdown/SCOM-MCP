# Feature Specification — 016 · Find alerts by resolution state

[Implementation plan](plan.md) · [Rerun instructions](proof.md)

The [first-release operator read contracts](../../docs/operator-read-contracts.md#alert-discovery-and-detail) extend this donor baseline.

## Goal

An operator can find visible alerts through bounded pages without a raised-time cutoff, getting all active alerts by default or one explicitly selected resolution state, including Closed.

## Dependencies and assumptions

- Finds visible alerts by resolution state and reports the scope of the result. Object-name discovery is a separate outcome.
- Tool name: `scom_find_alerts`. Preserve `scom_list_recent_alerts` as the raised-time query and `scom_get_alert` as the known-ID detail read. The story directory remains `016-active-alert-discovery` to preserve existing links and story identity.
- Each fresh query captures its matching results once for stable paging. Later pages preserve the captured rows and their values even if SCOM changes; a fresh query obtains a new observation. Collection can span an interval, so saving the results does not establish a transactionally consistent SCOM snapshot. Planning must validate complete collection and its cost before promising coverage.

## Domain handoff

- **Starting reference** — The web console's Active Alerts view and the evaluation's independent SDK read showed an older DNS warning absent from the default recent slice. The project owner now explicitly requests active-by-default behavior with a resolution-state filter. Existing Adapter code uses `MonitoringAlertCriteria`, `GetPartialMonitoringAlertReader` and `GetResolutionStates`; planning must validate state-filtered traversal rather than assume the raised-time algorithm already supplies it.
- **Fixture** — [Find-alert criteria](../../tests/fixtures/016-active-alert-discovery.md), independently observing the old/custom-state active population and newer Closed distractors under the assigned identity. Fixture ownership must be established before mutations.
- **Expected result** — Default continuation returns the captured independent active set without duplicates, including the older and custom-state IDs. An explicit Closed filter returns Closed rows. Both report their actual filter, capture interval and coverage; a cursor from the active query cannot silently become a Closed query.
- **Likely mistake** — Searching seven days instead of one still cannot prove there are no older active alerts; a full first page is not the whole population, and a custom non-Closed state must not be dropped by filtering only for New. A completed saved traversal describes its capture interval, not the current state when the last page is read.

## User Scenarios & Testing

1. **Happy path** — The reference client calls `scom_find_alerts` with a small valid `limit`, omits `resolutionState`, and follows continuation with that same scope to the end of the stable fixture within the expiry window. The union equals the independent active ID set, includes the old/custom-state alerts, excludes Closed rows, and has no duplicates. Pages maintain newest-raised ordering with a stable tie-breaker and carry the same capture interval and expiry. Replaying one continuation returns the same captured rows and values without extending expiry. In the same short scenario, start a fresh request with `resolutionState: 255` and a small valid `limit`: at least one independently known Closed alert is returned, every returned row is Closed, and the applied filter is 255. Per-page counts and continuation agree with the rows and stated scope.
2. **Named failure path** — Obtain a continuation from the fixture's active query, then pass it with `resolutionState: 255`. The tool returns an explicit mismatched-continuation failure with a restart instruction. It neither changes the token's query scope nor silently restarts at page one nor returns an empty successful result.

Retain exactly these two unattended Claude Code/Sonnet checks at medium effort, asserting structured results and recording exact client/model versions. They prove stable active traversal, the explicit Closed predicate and mismatched-cursor rejection. They do not prove complete traversal of the Closed population, every explicit custom-state code, every invalid-token variant, atomic SCOM snapshot consistency, all roles or every scale. Keep those limits in the proof. Focused local development probes must check preservation of captured row values after simulated source changes, absolute expiry and cache invalidation; record their results and limits without adding a third retained acceptance script or changing unrelated live alerts.

## Functional Requirements

- **FR-001** — Expose the read-only, idempotent `scom_find_alerts` tool with optional `resolutionState`, `limit` and `cursor`. Omitted/null `resolutionState` selects every visible non-Closed state (code other than 255), including custom states. An explicitly supplied integer selects that exact configured state: 255 selects Closed, 0 selects New, and configured custom codes are supported. Invalid or unconfigured codes fail clearly. No mode imposes a raised-time cutoff; visibility is limited to the configured identity and retained records.
- **FR-002** — Return bounded pages with an opaque continuation token when further traversal is possible. Omitted/null `limit` uses 25; an explicit integer from 1 through 200 overrides it for that request, and values outside that range fail clearly. Return newest-raised alerts first with alert ID as the stable tie-breaker; planning defines the exact ID comparison. Apply the selected state predicate before page limiting; do not take a top-N recent slice and then filter it. Give the default and maximum one named definition each, reused by enforcement, schema, help and errors.
- **FR-003** — Return the management group, initial capture start/end times, fixed expiry time, applied predicate (non-Closed or the exact selected code), returned row count, page limit and continuation/completion status. All pages of one traversal carry the same capture interval and expiry and identify their data as saved results. Completion means the saved result set has been exhausted, not that SCOM was observed atomically or is still in that state. Report a total only if it was actually counted with that captured scope; an unknown total cannot become zero. A partial, timed-out or failed initial collection must fail clearly and cannot be published as a complete result set or support a complete-enumeration claim.
- **FR-004** — Each alert provides the identity and lean triage fields needed to choose the next `scom_get_alert({ id:... })` call, including resolution-state code/name and raised time. Reuse existing field meanings rather than introducing another alert-detail format.
- **FR-005** — Continuation is bound to the saved query, normalized state predicate and connection identity/group. Callers repeat the same state filter while following a cursor; switching between default-active and an exact state fails, even if both could currently yield the same rows. Capture the full matching result set and the returned field values on the first request, then serve later pages from that saved set without re-reading or re-filtering against current SCOM state. Alerts added, changed or removed afterward do not change that traversal. Replaying the same cursor with the same inputs returns the same page while it remains valid; `limit` controls only how many saved rows that request returns.
- **FR-006** — Make the distinct purpose discoverable in both alert tools' descriptions. If offline help has shipped, update its catalogue/recipes in the same change. Examples must require traversal completion and respect visibility, capture age and consistency limits before concluding that no active alerts were found. Explain that a fresh query without a cursor reads SCOM again and a subsequent `scom_get_alert` may differ from the captured row.
- **FR-007** — Saved results and their tokens expire absolutely five minutes (300 seconds) after the first query starts; later requests and replacement cursors inherit that deadline and cannot extend it. Define the duration once and reuse it in enforcement and guidance. Do not return usable saved results if initial collection has already exhausted that lifetime. State belongs to the connection and is discarded on disconnect, reconnect, `ClearCache()` or server restart. Invalid, expired, unavailable or mismatched continuation tokens fail explicitly and tell the caller to start a fresh query without a cursor; never silently restart at page one. The plan records stable paging as the reason for this state cache, within the constitution's 600-second allowance.

**Tool-selection wording:** "Find alerts by resolution state, without a raised-time cutoff. Defaults to all active (non-Closed) states; pass resolutionState for one configured code, including 255 for Closed. Follow continuation through saved results, which expire five minutes after the query starts; start without a cursor for fresh data. Use scom_list_recent_alerts for raised-since searches and scom_get_alert for one known alert ID. This version does not filter by computer, owner or text."

## Success Criteria

- **SC-001** — The saved default traversal matches the independent stable active population despite age and Closed distractors, preserves captured values and reports a fixed capture interval/expiry; the fresh explicit-state request returns a qualifying Closed result and reports the selected scope.
- **SC-002** — A cursor cannot cross from the active predicate into the Closed predicate without an explicit failure and recovery instruction.

## Stop condition

Use one owner-agreed working session after the fixture assignment is recorded. If the SDK read cannot collect and retain the matching result set within the agreed lifetime and verified resource bounds while preserving the claimed coverage, or a stable independent fixture cannot be established, record the blocker. Do not silently cap the saved population or substitute a wider recent window and declare this outcome proved; any additional shipped result or cache limit requires an owner decision.

## Out of scope

- General alert query language; severity, owner, computer, text, date or arbitrary expression filters; multiple explicit states in one request; alert history or mutations.
- Object-name resolution, effective configuration, maintenance schedules or new performance queries.
- A global transactionally consistent SCOM snapshot, live refresh of saved pages, or persistent/resumable queries across expiry, cache clearing or connection/server restart.
- Reclassifying New as unhandled, unassigned or unacknowledged, or guaranteeing that a model writes a grounded final answer.

## Decisions

- **Owner, 2026-11-20:** requested the name `scom_find_alert(s)` and selected "Active by default, with an explicit state filter." This replaces the earlier active-only draft; Closed is now an intentionally supported query.
- **Owner, 2026-11-20 follow-up:** SCOM's richer alert query syntax is a future extension; keep this story's simple state filter. Do not add a raw criteria input, query language or extensibility scaffolding for that future work.
- **Naming decision:** use the plural `scom_find_alerts` for collection discovery, distinct from singular `scom_get_alert` for a known ID. Clear task boundaries and descriptive names follow [Anthropic's tool-design guidance](https://www.anthropic.com/research/writing-tools-for-agents). This is a design judgment, not a measured claim that this exact name improves model selection. The two forced-call acceptance scripts do not measure spontaneous tool choice; later evaluation must establish that.
- **Specification design:** one optional integer `resolutionState` selects an exact configured code; omission is the owner-chosen active default. The scope and continuation must agree. No time-window or general search expression is added.
- **Owner clarification, 2026-11-20 — page policy:** selected 25 rows by default, maximum 200, with a valid range of 1–200 and newest-raised ordering with a stable tie-breaker.
- **Owner clarification, 2026-11-20 — consistency:** selected "Save the first query's results for stable paging." Preserve both captured membership and row values. This gives a stable saved observation, not an atomic SCOM snapshot or a guarantee of current state on later pages.
- **Owner clarification, 2026-11-20 — lifetime:** selected five minutes from the first query, with a clear fresh-query error after expiry or server restart/reconnect. Subsequent pages do not renew the deadline; normal connection cache clearing also invalidates the saved set.
- **Implementation evidence:** the [plan](plan.md) and [proof](proof.md) record the independent fixture, collection measurements, release and review handoff.
