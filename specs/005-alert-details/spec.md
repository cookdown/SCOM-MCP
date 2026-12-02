# Feature Specification — 005 Explain one alert

**Created** 2026-11-18

**Input**: owner's story 005 prompt (2026-11-18): an operator gives one alert's ID and learns why it was raised, through a new read-only tool `scom_get_alert`. Builds on stories 003 and 004. Governed by constitution 1.4.0.

## Goal

An operator gives one alert's GUID and gets back what the alert is, which object raised it, which monitor or rule raised it, and the data that triggered it. **Pass**: for each fixture alert the structured result names the recorded workflow kind and workflow, and an ID that is no alert returns an error naming that ID. **Fail**: anything else.

## Clarifications

### Session 2026-11-18

- Q: For the object that raised the alert, should the tool return only what is stored on the alert, or read more about the object? → A: The alert's own fields plus the host computer, and the object's class (one class lookup). No live health or maintenance state.
- Q: Should the tool say which management pack the raising monitor or rule comes from? → A: Yes: name, display name and whether it is sealed, from the workflow already being read.
- Q: Should the trigger context be returned as SCOM's raw XML, or should key fields be extracted? → A: Raw XML only, capped at 8,000 characters. Parsing waits for the later tuning pass.
- Q: Should the happy path compare the new fields to recorded values, or only check they are present? → A: Compare computer, class display name, pack name and sealed flag to values recorded in the fixture file.

## Domain handoff

- **Expert's starting reference** — `OperationalData.GetMonitoringAlert(Guid)` (C04 AlertById in prototype design notes (`alert-operations-sdk-usage.md`)), where `ObjectNotFoundException` means no such alert. The alert's `Context`, `Parameters`, `UnformattedDescription` and `IsMonitorAlert` (C05 AlertContextById) explain why it fired. The workflow comes from `GetMonitor(Guid)` when `IsMonitorAlert` is true and `GetRule(Guid)` when it is false, and its management pack from that workflow (`GetManagementPack()`). The source object's computer is the alert's `PrincipalName`, and its class comes from the alert's `MonitoringClassId` through `EntityTypes.GetClass(Guid)`. State names come from story 003's cached catalogue. The builder may investigate these calls, and leaner ones, with `tools/scom/Invoke-ScomPowerShell.ps1` and record a better call in the plan with the evidence.
- **Fixture** — [Alert details](../../tests/fixtures/README.md#alert-details): one open monitor alert and one open rule alert whose description takes parameters, each with its workflow, management pack, computer and class recorded from SCOM, not from the tool.
- **Expected result** — An alert whose `raisedBy` kind, name and display name, `raisedBy.managementPack` name and sealed flag, `source.computer` and `source.class.displayName` equal the recorded values, with non-empty `context.data` and a named resolution state. For the rule alert, `description` equals the recorded formatted description. For a GUID that is no alert, an `error` naming the ID.
- **Likely mistake** — *Monitor versus rule.* "Which workflow raised this?" means the monitor for a monitor alert and the rule for a rule alert. The alert's rule ID field holds the monitor's ID for a monitor alert, so reading it as a rule fails or names the wrong workflow. Also: "the description" means the text the console shows, with parameters filled in, not the raw text with `{0}` placeholders.

## User Scenarios & Testing

1. **Happy path** — Given the fixture's monitor alert and rule alert, when the happy-path script calls `scom_get_alert` once with each ID, then each result has no `error`, the returned `id` is the ID asked for, `raisedBy` matches the recorded kind, name and display name, `raisedBy.managementPack` matches the recorded name and sealed flag, `source.computer` and `source.class.displayName` match the recorded values, `context.data` is non-empty and `resolutionState.name` is present; the rule alert's `description` equals the recorded formatted description and contains no `{n}` placeholder.
2. **Named failure path** — Given a fixed, well-formed GUID that is no alert, when the not-found script calls `scom_get_alert` with it, then the result has a non-empty `error` that contains the GUID, holds no alert, and is not an MCP error.

## Functional Requirements

- **FR-001** — The server exposes `scom_get_alert`, read-only, idempotent and not open-world, returning structured content. It takes one required input, `id`, the alert's GUID, and no other input.
- **FR-002** — When the alert exists the result is `{ "alert": { "id", "name", "description", "severity", "priority", "resolutionState": { "code", "name" }, "timeRaised", "lastModified", "repeatCount", "owner", "source": { "id", "displayName", "path", "computer", "class": { "id", "displayName" } }, "raisedBy": { "kind", "id", "name", "displayName", "managementPack": { "name", "displayName", "sealed" } }, "context": { "data", "truncated" } } }`. `name` and `description` have parameters filled in, as the console shows them. `severity`, `priority` and times follow story 004 (SCOM's names; UTC ISO 8601 with `Z`). `source.computer` is the host computer's principal name stored on the alert. `owner`, `source.path` and `source.computer` are left out when SCOM has none (for example, an object hosted by no computer).
- **FR-003** — `raisedBy.kind` is `monitor` when SCOM marks the alert as a monitor alert, otherwise `rule`. `raisedBy.name`, `raisedBy.displayName` and `raisedBy.managementPack` are read as that kind of workflow. When the workflow no longer exists (for example its management pack was removed), `raisedBy` keeps `kind` and `id` and leaves out `name`, `displayName` and `managementPack`, and the alert is still returned. In the same way, when the source object's class cannot be read, `source.class` keeps `id` and leaves out `displayName`.
- **FR-004** — Beyond the alert itself, a call reads at most the raising workflow (with its management pack) and the source object's class. It reads no live state of the object, such as health or maintenance. Workflows and classes are configuration and may be cached per connection if the plan records the need.
- **FR-005** — `resolutionState.name` comes from story 003's cached catalogue; a code not in it gives `code` and no `name`.
- **FR-006** — Context cap (owner's value, product policy, not a verified technical limit): `context.data` holds at most **8,000 characters** of the alert's context as SCOM stores it, and `context.truncated` is `true` exactly when text was cut. There is no argument to change it per call. The cap has one named definition in the owning code, used wherever it is enforced or described.
- **FR-007** — A GUID that is no alert returns `{ "error": "No alert has ID <id>." }`. An `id` that is not a well-formed GUID returns an `error` without reaching SCOM. Any other failure (connection, missing SDK, a read that throws) returns an `error` as `scom_list_recent_alerts` does. None is an MCP error.
- **FR-008** — Alert text, context and workflow names are SCOM data: they appear only as result values, never in the tool's title or description. The tool reaches SCOM only through `UseManagementGroup`, materialises the result inside the callback, and does not cache the alert.
- **FR-009** — The two scripts are committed as `specs/005-alert-details/tests/test-alert-details-happy.ps1` and `test-alert-details-not-found.ps1`, run through `tests/Invoke-McpTest.ps1` unchanged, decide from structured results only, and read fixture values from `tests/fixtures/local/expected-alert-details.json`. A passing run writes its redacted summary under `specs/005-alert-details/tests/results/`.

## Success Criteria

- **SC-001** — The happy-path script (scenario 1, two calls) exits 0 in one unattended run against the lab.
- **SC-002** — The not-found script (scenario 2) exits 0 in one unattended run against the lab.
- **SC-003** — The proof identifies the scripts to regenerate results, states the model, the Claude Code version, the effective identity and the SDK read chosen, and marks as unverified: a context longer than the cap, a removed workflow, an unreadable class, a source with no computer, an unknown state code, a malformed `id`, and the connection and missing-SDK failures (story 003's verified result covers that path for the alert area).

## Stop condition

The verdict (`proved`, `disproved` or `blocked`) is recorded once both scripts have run. Timebox: half a day. The first blocking condition stops the work for a scope decision; likely ones are the lab having no open monitor alert that stays open or no rule alert whose description takes parameters, account B being unable to read alerts, monitors, rules, management packs or classes, or the SDK not returning a field FR-002 needs.

## Out of scope

- Looking an alert up by name, by object, or by anything other than its GUID (owner decision; a candidate later story).
- Listing or searching alerts; changes to `scom_list_recent_alerts`, `scom_list_resolution_states` or the test harness.
- Alert history, knowledge, current effective configuration and overrides, health tree, tasks and recoveries, related events or performance data.
- Fields not in FR-002, such as ticket ID, custom fields, category, the raw description, the parameter list or the management pack version; parsing or interpreting the context (deferred to the later tuning pass).
- The source object's live state: its health, maintenance mode or availability.
- Any write; caching alerts; catalogue refresh, `ClearCache()`, `InvalidateCaches()` or reconnect.
- Restricted-role identities and clients other than Claude Code.

## Decisions

- 2026-11-18 (owner): lookup is by alert GUID only.
- 2026-11-18 (owner): the happy path calls once with a monitor alert and once with a rule alert, so the monitor-versus-rule mistake is checked in both directions. This is more than constitution 1.4.0 requires.
- 2026-11-18 (owner): a GUID that is no alert returns an `error` naming the ID. It is the story's named failure.
- 2026-11-18 (owner): the context cap ships at 8,000 characters with no per-call override.
