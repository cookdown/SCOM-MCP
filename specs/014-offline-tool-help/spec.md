# Feature Specification — 014 · Get tool help without internet

[Implementation plan](plan.md) · [Rerun instructions](proof.md)

## Goal

An agent can discover the installed MCP tools and obtain enough locally supplied guidance to call a selected tool correctly, without the server contacting the internet or connecting to SCOM.

## Dependencies and assumptions

- Depends on the installed tool catalogue and the contracts of the tools it describes. It does not depend on performance history, object-name discovery, or the other drafts in this batch being implemented.
- Align against the actual catalogue before implementation. Help for a newly shipped or changed tool must ship with that change; a future spec is not an installed capability.
- The host's existing deployment prerequisites remain. Help must work when the configured SCOM server is unreachable; this story does not remove SDK installation or host-startup requirements.

## Domain handoff

- **Owner's starting reference** — the project owner's 2026-11-20 request: a get-help MCP action with no arguments lists tools; a tool name returns a more robust how-to, because SCOM servers may lack internet. The existing host's `tools/list` catalogue supplies the installed names and input contracts; this tool adds on-demand usage guidance.
- **Fixture** — [Offline help criteria](../../tests/fixtures/014-offline-tool-help.md). The selected target is `scom_list_recent_alerts` in the published deployment's catalogue. The fixture defines server isolation and the independent catalogue/schema evidence once.
- **Expected result** — The exact installed tool names with short purposes, then detailed help explaining supported arguments, raised-time scope, Closed alerts, truncation and a valid example for the selected tool.
- **Likely mistake** — A link to GitHub is not usable offline help; a recent-alert slice is not a complete active-alert inventory; mentioning a proposed tool does not make it callable.

## User Scenarios & Testing

1. **Happy path** — Through the reference MCP client, call `scom_get_help({})`, select `scom_list_recent_alerts`, then call `scom_get_help({"toolName":"scom_list_recent_alerts"})`. The catalogue matches that host's `tools/list` names, including help itself; the detail identifies the installed server version, contains a schema-valid example and the scope limitations above. Both responses succeed from the published deployment with no server internet or SCOM connection. This is one discovery-to-guidance example, retained as one short check.
2. **Named failure path** — Call `scom_get_help({"toolName":"scom_nonexistent_tool"})` under the same conditions. Receive an explicit unknown-tool error with the requested name and a recovery hint to request the catalogue, without fabricated help or another tool being invoked.

The proof claims only this representative detailed-help path and catalogue coverage. Other tools' explanatory content is reviewed against their contracts; it is not evidence that every documented operation was executed.

Retain exactly these two unattended Claude Code/Sonnet checks at medium effort. Judge their structured tool results, not the model's prose, and record the exact client/model versions. The client may use its own internet connection; the deployed server must satisfy the fixture's offline conditions.

## Functional Requirements

- **FR-001** — Add the read-only, idempotent `scom_get_help` tool with one optional string argument, `toolName`. Omission or null returns the catalogue. A supplied name selects that exact advertised tool; blank or unknown names return an explicit error rather than silently selecting something else.
- **FR-002** — The catalogue contains every tool advertised by this server, including `scom_get_help`, exactly once, with its name, short purpose and whether it changes SCOM. It also returns the installed server version and explains how to request detail. Do not list unimplemented or unadvertised tools as available.
- **FR-003** — Named help returns the tool's purpose, when to use it, questions it cannot answer, input names/types/requiredness/defaults/limits, meaningful output fields, omission/partial/truncation/freshness semantics, failure and recovery guidance, and a concise end-to-end usage example. Relevant next-tool steps identify the correct output-to-input ID mapping and any conditions for the step.
- **FR-004** — Examples must conform to the installed input schema. Dynamic IDs and lab values are labelled examples or values to obtain from prior results, never implied live evidence. Write guidance preserves exact-comment approval, monitor-close confirmation and permission boundaries; obtaining help never authorizes or executes an action.
- **FR-005** — All required help ships with the server deployment and is readable without HTTP, remote documentation, a model service, or an SDK query from the server. URLs may be supplementary; they cannot carry information needed to follow the how-to. Help must not invoke the described tool or initialize a SCOM session to answer.
- **FR-006** — Maintain each usage explanation in one bundled source associated with its tool; reuse existing machine-readable contract facts where practical. Keep selection descriptions concise and point to this tool for detail. Documentation may reuse or link to that same guidance; do not maintain a separate contradictory help catalogue.
- **FR-007** — Content must distinguish supported capabilities from limitations: current versus historical observations, recent versus active alerts, source/host/workflow IDs, top-monitor versus triggering-monitor history, current maintenance versus schedules, and pack knowledge versus effective configuration. Describe the current build honestly; do not promote experimental prompts or future tools into supported behavior.
- **FR-008** — Detailed help covers every installed tool, including performance-counter discovery and help itself. Missing help for an advertised tool is a release defect. Align changed names, arguments, defaults, result semantics and examples together before shipping.

## Success Criteria

- **SC-001** — The happy-path structured results establish catalogue parity and useful, accurate guidance for the selected installed tool under the stated isolation conditions.
- **SC-002** — The named failure is distinguishable from success, provides a recovery route, and causes no downstream tool invocation.

## Stop condition

Stop with a bounded verdict after the two retained checks. If help needs online retrieval, an SDK connection, an uninstalled tool or a source-checkout file, stop for reconciliation rather than weakening the offline requirement.

## Out of scope

- Implementing new data queries, changing current tool defaults, fixing write semantics, or repairing all existing result envelopes.
- Searching external knowledge, retrieving SCOM management-pack knowledge, generating help with an LLM, semantic search, localisation or user-edited help.
- Guaranteeing that a model follows the guidance, or treating documentation review as execution proof for every tool.
- Removing existing host deployment prerequisites or supplying a fully offline language model.

## Decisions

- **Owner, 2026-11-20:** no arguments lists tools; supplying a tool name gives richer how-to information; server internet access cannot be assumed.
- **Specification design:** `scom_get_help` and `toolName`, exact advertised-name lookup, structured catalogue/detail results, and help shipped with the installed version. No arbitrary text limit or new operator-facing maximum is introduced.
- **Constitution fit:** the owner-requested outcome is locally available MCP guidance, so its two checks deliberately require no live SCOM read. Record this narrow exception to the live-SCOM/domain-handoff proof wording in the plan; do not invent an SDK call for help. The reference-client, structured-assertion and historical-proof rules still apply.
- The [implementation plan](plan.md) records the isolation mechanism, assigned session and alignment against the installed catalogue.
