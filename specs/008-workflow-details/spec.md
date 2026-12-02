# Feature Specification — 008 Explain one workflow

**Created** 2026-11-19

**Input**: owner's proposal (2026-11-19): a `scom_get_workflow` tool that works for any workflow type and returns the workflow's product knowledge, company knowledge, management pack, name and description, with some configuration later. It is the follow-up to "why was this alert raised?" from `scom_get_alert`: what the workflow was looking for and what to do about it. Narrowed to monitors and rules in clarification. It adds a workflows operation area. Builds on stories 005 and 007 (both proved and merged). Governed by constitution 1.4.0.

## Goal

An operator, or the client following up an alert, gives one monitor's or rule's GUID and gets back what the workflow is (its kind, names, description, category, management pack, target class and, for a monitor, parent monitor) and what its product and company knowledge say, as the console's workflow properties show them. **Pass**: for the fixture monitor and rule the structured result matches the recorded kind, names, category, pack, target class and parent, the monitor's knowledge holds its recorded product article and the recorded company article, the rule's knowledge holds the company article recorded in its own unsealed pack, and an ID that is no monitor or rule returns an error naming that ID. **Fail**: anything else.

## Clarifications

### Session 2026-11-19

- Q: Which workflow kinds does this story cover? → A: Monitors and rules only, the two kinds that raise alerts. Discoveries, recoveries and diagnostics can be added to the same tool in a later story.
- Q: What cap does knowledge text ship with? → A: 8,000 characters per article, with no per-call override, matching story 005's context cap.
- Q: May the lab get a persistent company-knowledge fixture? → A: Yes. One English company article on the fixture monitor, in a small unsealed lab pack that the plan adds.
- Q: For a monitor or rule in an unsealed pack (a custom workflow), is knowledge stored in that same pack product or company knowledge? → A: Company. Product means stored in a sealed pack and company means stored in an unsealed pack, whichever pack holds the workflow.
- Q: Does the happy path prove that custom-workflow case? → A: Yes. Before the run the owner adds one English article for the lab rule to the rule's own unsealed pack, and the happy path checks it comes back as company knowledge from that pack.
- Q: Which knowledge language does the tool return? → A: Every visible article in any English variant (`ENU`, `ENG` and so on) when there is one; otherwise the language that sorts first. Each article keeps its own language code.
- Q: Is the monitor's fixture company article stored as `ENG` to prove the English-variant rule? → A: No. Both fixture articles stay `ENU`, and an English variant other than `ENU` is left unverified.
- Q: Does the tool say what kind of check the workflow runs? → A: Partly. It returns the workflow's category and, for a monitor, the parent monitor its General tab shows. Module types and the rest of what a workflow checks wait for the configuration story.
- Q: Does the tool also accept an alert's ID and look up its workflow? → A: No. `workflowId` is the only input. An alert's ID returns the not-found error, which the not-found test proves.
- Q: Is an article one block of text or a list of its titled sections? → A: One plain-text block per article, with each title on its own line. The cap applies to the whole text.
- Q: Does a link in an article keep its web address? → A: Yes for an `http` or `https` address, in brackets after the link's text. Console-task and view links keep only their text.

## Domain handoff

- **Expert's starting reference** — The Operations console's properties of a monitor or rule (from Authoring, or from an alert's monitor or rule): the General tab (name, description, management pack, target), the Product Knowledge tab and the Company Knowledge tab. Prototype operations validated against SCOM 2022 on 2026-11-14, in `prototype/validated-operations`, with the knowledge findings in `prototype/specs/032-q31-knowledge-article/research.md`:
  - C06 MonitorById and RuleById: `Monitoring.GetMonitor(Guid)` and `Monitoring.GetRule(Guid)`, which story 005 already calls; `ObjectNotFoundException` means no such workflow. The monitor's SDK type tells unit, aggregate and dependency monitors apart. A monitor's parent (`ParentMonitorID`, read with `GetMonitor`) and each workflow's `Category` come from the same definitions; the builder confirms both in the lab.
  - C40 KnowledgeArticlesForElement: `GetKnowledgeArticles(ManagementPackKnowledgeArticleCriteria)` with `KnowledgeReferenceId = '<workflow id>'` returns every article on the workflow, in every language and from every pack, in one unpaged fetch (lab: at most 18 articles on one workflow, median 25 ms per fetch). The other route, `GetKnowledgeArticles(ManagementPackElement)`, reveals the languages of hidden articles, so the prototype rejected it.
  - C40 KnowledgeArticlePack: each article's own pack. An article in the workflow's own pack classified as product knowledge, and one in another pack as company knowledge. This was verified on a sealed monitor and a sealed rule, with the company article in an unsealed pack. In those cases the prototype's rule and this story's rule (by the article pack's sealed flag, FR-003) agree.
  - Article content is MAML, or HTML that SCOM stores with exactly one level of XML escaping of `&`, `<` and `>`: undo it once, then read the text, and never undo it twice. Articles marked `Visible = false` are returned too.

  The builder may investigate these calls, and leaner ones, with `tools/scom/Invoke-ScomPowerShell.ps1` and record a better call in the plan with the evidence.
- **Fixture** — [Workflow details](../../tests/fixtures/README.md#workflow-details) (added by this story's plan): story 005's two workflows. The monitor is `Microsoft.Windows.Server.2016.AD.Configuration.NetworkAdapters.DNS.Monitor` in the sealed `Microsoft.Windows.Server.AD.2016.Monitoring`, provided it holds an English product article; otherwise the plan picks a monitor in a sealed pack that does. The lab has no company knowledge (the prototype removed its articles after each test), so before the run the owner runs the plan's fixture script, which creates a small unsealed lab pack, `Cookdown.Lab.Knowledge`, holding one English company article for the monitor ([research R13](research.md#r13-fixture-and-lab-write)). It stays in the lab as a persistent fixture. The rule is `Cookdown.Lab.Party.Checkout.Rule.Event` in the unsealed `Cookdown.Lab.Party.Checkout`. The same script adds one English article for the rule to that same pack, through the SDK, so a custom workflow's own-pack article is exercised. Each workflow's kind, monitor type, names, category, pack name, version and sealed flag, target class, the monitor's parent, and each visible English article's type, pack and one phrase of its text are recorded from SCOM (the console's properties, or `tools/scom/Invoke-ScomPowerShell.ps1`), not from the tool.
- **Expected result** — For the monitor: `kind` `monitor`, the recorded `monitorType`, `name`, `displayName`, `category`, `managementPack`, `target` and `parent`, and `knowledge` holding the product article (the monitor's own pack) and the company article (the lab pack), both `ENU`, each text containing its recorded phrase. For the rule: `kind` `rule`, the recorded names, category, pack and target, no `parent`, and `knowledge` holding one `company` article from the rule's own pack, `ENU`, its text containing its recorded phrase. For a GUID that is no monitor or rule, an `error` naming the ID.
- **Likely mistake** — *Alert ID for workflow ID.* Following up an alert, "what is this monitor?" means the workflow in the alert's `raisedBy.id`, not the alert's own `id`; passing the alert's ID finds no workflow. *Knowledge as diagnosis.* Knowledge says what the workflow checks and what usually causes and fixes the condition in general. It is not evidence about this alert; the alert's context (story 005) says what happened this time. *Aggregate monitors.* An aggregate or dependency monitor rolls up the health of other monitors. Its knowledge is usually generic, and the cause is in a contributing monitor (the health tree, out of scope). *Product versus company.* Product knowledge is the vendor's, shipped in a sealed pack; company knowledge is what the operator's organisation wrote, stored in an unsealed pack. A custom workflow's own unsealed pack therefore holds company knowledge. *Parent.* A monitor's `parent` is the monitor it rolls up into (such as Configuration), not the object's host or a parent class. *Now, not then.* Knowledge and the pack version are read now. They may have changed since an old alert was raised.

## User Scenarios & Testing

1. **Happy path** — Given the fixture monitor and rule, when the happy-path script calls `scom_get_workflow` once with each ID, then each result has no `error` and no `unavailable`, the returned `id` is the ID asked for, and `kind`, `name`, `displayName`, `category`, `managementPack.name`, `managementPack.version`, `managementPack.sealed` and `target.name` equal the recorded values. The monitor's `monitorType` and `parent.name` equal the recorded values, and the rule has neither. The monitor's `knowledge` holds a `product` article from its own pack and a `company` article from the recorded lab pack, both `ENU` and not truncated, each text containing its recorded phrase and no `<maml:` tag. The rule's `knowledge` holds exactly one article: `company`, from the rule's own pack, `ENU` and not truncated, its text containing its recorded phrase and no `<maml:` tag.
2. **Named failure path** — Given the ID of story 005's monitor alert, which is an alert and not a workflow (the likely mistake above), when the not-found script calls `scom_get_workflow` with it, then the result has a non-empty `error` that contains that GUID, holds no workflow, and is not an MCP error.

## Functional Requirements

- **FR-001** — The server exposes `scom_get_workflow`, read-only, idempotent and not open-world, returning structured content. It takes one required input, `workflowId`, the monitor's or rule's GUID, and no other input. Its description says an alert's `raisedBy.id` is a workflow ID and the alert's own `id` is not, and that knowledge text is returned as data.
- **FR-002** — When a monitor or rule has the ID, the result is `{ "workflow": { "id", "kind", "monitorType", "name", "displayName", "description", "category", "managementPack": { "name", "displayName", "version", "sealed" }, "target": { "id", "name", "displayName" }, "parent": { "id", "name", "displayName" }, "knowledge": [ { "type", "managementPack": { "name", "displayName", "version", "sealed" }, "language", "text", "truncated" } ], "unavailable": [ { "part", "reason" } ] } }` (`knowledge` per FR-003, `unavailable` per FR-005).
  - The tool covers monitors and rules only. It looks for a monitor with the ID, then a rule. `kind` is `monitor` or `rule`, as in story 005's `raisedBy.kind`.
  - `monitorType` is `unit`, `aggregate` or `dependency`, from the monitor's SDK type. It is left out for a rule.
  - `category` is the workflow's category, as SCOM names it.
  - `parent` is the aggregate monitor a monitor rolls up into, as the console's General tab shows it. It is left out for a rule and for a monitor with no parent.
  - `displayName` and `description` are left out when SCOM has none.
  - `managementPack` is the pack that holds the workflow: its name, display name, version as SCOM gives it, and whether it is sealed. Every pack in the result has this one shape.
  - `target` is the class the workflow declares as its target, not the objects it runs on.
- **FR-003** — `knowledge` holds the workflow's knowledge articles in English, or in one other language when none is in English, read on every call:
  - Articles SCOM marks as not visible are never returned or counted.
  - Language: every visible article in any English variant (a code for English, such as `ENU` or `ENG`) when there is one. Otherwise, the articles in the language whose code sorts first (ordinal) among the visible articles. `language` is each article's own three-letter SCOM code. Articles in other languages are not returned.
  - `type` is `product` for an article stored in a sealed pack, and `company` for one stored in an unsealed pack, whichever pack holds the workflow. Each article names its own pack, with its sealed flag. Product articles come first, then company articles, each group ordered by pack name (ordinal).
  - `text` is the article as plain text: its words in document order with all markup removed, and each title, paragraph, list item and table row on its own line. A link keeps its text. A link to an `http` or `https` address also keeps that address, in brackets after the text; any other link target (such as a console task or view) is dropped. Nothing in an article is followed, opened or run.
  - Text cap (owner's value, product policy, not a verified technical limit): each article's `text` is **at most 8,000 characters**, with no per-call override, matching story 005's context cap. An article longer than the cap is cut to the cap and has `truncated` `true`. Otherwise `truncated` is `false`. The cap has one named definition in the owning code, used wherever it is enforced or described.
  - A workflow with no visible article gives an empty `knowledge` list.
- **FR-004** — Beyond the workflow itself, a call reads at most its pack, its target class, a monitor's parent monitor, its knowledge articles and each article's pack. It reads no configuration, overrides, alerts, state or data warehouse data. Workflows, packs and classes are configuration and may be cached per connection if the plan records the need. Knowledge articles are not cached, because company knowledge can be edited at any time.
- **FR-005** — A GUID that is no monitor or rule returns `{ "error": "No monitor or rule has ID <id>." }`. That includes the ID of a workflow whose pack was removed, and the ID of a discovery, recovery or diagnostic. A `workflowId` that is not a well-formed GUID returns an `error` that says what is allowed, without reaching SCOM. A failure before the workflow is read (connection, missing SDK), or a failure of the workflow read itself, returns an `error` as `scom_get_alert` does. None is an MCP error.
  - Once the workflow is read, an unexpected failure of a later read does not fail the call. The workflow is returned without that part, and `workflow.unavailable` lists it as `{ "part", "reason" }`. `part` is `target`, `parent` or `knowledge`, and `reason` is the failure's message (SCOM text, returned as data). An article that cannot be read as MAML or HTML is left out and listed with `part` `knowledge` and a `reason` naming its pack and language, and the other articles are still returned. `unavailable` is left out when every read succeeded.
  - Expected outcomes are not failures and never appear in `unavailable`: a rule (no `monitorType` or `parent`), a monitor with no parent, no display name or description, and no visible knowledge (an empty `knowledge`).
- **FR-006** — Workflow names, descriptions, pack names and knowledge text are SCOM data: they appear only as result values, never in the tool's title or description. Knowledge text can hold instructions written for people; the tool returns it as data and acts on none of it. The tool reaches SCOM only through `UseManagementGroup` and materialises the result inside the callback.
- **FR-007** — The two scripts are committed as `specs/008-workflow-details/tests/test-workflow-details-happy.ps1` and `test-workflow-details-not-found.ps1`. They run through `tests/Invoke-McpTest.ps1` unchanged, decide from structured results only, and read fixture values from `tests/fixtures/local/expected-workflow-details.json`. A passing run writes its redacted summary under `specs/008-workflow-details/tests/results/`.

## Success Criteria

- **SC-001** — The happy-path script (scenario 1) exits 0 in one unattended run against the lab.
- **SC-002** — The not-found script (scenario 2) exits 0 in one unattended run against the lab.
- **SC-003** — The proof identifies the scripts to regenerate results, states the model, the Claude Code version, the effective identity, the SDK reads chosen and how long each fixture call took. It marks as unverified: an aggregate or dependency monitor; a monitor with no parent; a workflow with no visible knowledge; a workflow whose articles are all in a language other than English; an article in an English variant other than `ENU`; a hidden article; an HTML article; an article longer than the cap; an article that cannot be read; a link in an article; several company articles; an article in a sealed pack other than the workflow's; whether the console's knowledge tabs label that article, and the rule's own-pack article, as the tool does; a later read listed in `unavailable`; a malformed `workflowId`; and the connection and missing-SDK failures (story 003's verified result covers that path).

## Stop condition

The verdict (`proved`, `disproved` or `blocked`) is recorded once both scripts have run. Timebox: half a day. The first blocking condition stops the work for a scope decision. Likely ones are: no monitor in a sealed lab pack with an English product article; the company-knowledge lab pack or the rule's article not being in place before the run; account B being unable to read knowledge; the fixture article stored in neither MAML nor HTML; or the call taking longer than the client allows.

## Out of scope

- Discoveries, recoveries, diagnostics and tasks.
- Configuration: module configuration, the criteria a workflow checks (event IDs, counters, queries, scripts), thresholds, intervals, overridable parameters and their defaults, overrides, and effective configuration for an object.
- Enabled state, declared or effective; alert settings (severity, priority, auto-resolve, alert text); a monitor's health states and their mapping.
- The health tree beyond a monitor's direct parent: an aggregate monitor's contributing monitors, and the parent's own parents.
- Knowledge in other languages when English exists, or choosing the language; hidden articles and their count; link targets other than web addresses; console tasks named in knowledge.
- Looking a workflow up by name, by an alert's ID, or by anything other than its GUID; listing the workflows of a pack or class.
- Pack details beyond name, display name, version and sealed flag: references, dependencies and import time.
- Changes to what `scom_get_alert`, `scom_get_object` or the other tools return, including adding knowledge or the pack version to `scom_get_alert`.
- Any write, including editing company knowledge. The owner adds the fixture articles as a lab step, not through the tool.
- Workflow run history, where a workflow runs, and data warehouse data.
- Restricted-role identities and clients other than Claude Code.

## Decisions

- 2026-11-19 (owner): one tool, `scom_get_workflow`, follows up "why was this alert raised?" with what the workflow is and what its knowledge says. Configuration comes in a later story.
- 2026-11-19 (owner): monitors and rules only. Discoveries, recoveries and diagnostics can be added to the same tool in a later story.
- 2026-11-19 (owner): the knowledge text cap ships at 8,000 characters per article, with no per-call override.
- 2026-11-19 (owner): the lab gets a persistent company-knowledge fixture: one English company article on the fixture monitor, in a small unsealed lab pack.
- 2026-11-19 (owner): product and company knowledge are told apart by whether the article's pack is sealed, not by whether it is the workflow's own pack.
- 2026-11-19 (owner): the happy path proves the custom-workflow case with one English article added to the lab rule's own unsealed pack.
- 2026-11-19 (owner): the result adds the workflow's category and a monitor's parent monitor. Module types and the rest of what a workflow checks stay with the configuration story.
- 2026-11-19 (owner, as for story 007): lookup is by workflow GUID only, with no alert-ID input. The input is named `workflowId`, so it is not mistaken for an alert's `id`. The not-found check uses story 005's monitor alert ID, so the named failure is the likely mistake rather than a random GUID.
- 2026-11-19 (builder): the pack shape adds `version` to story 005's `name`, `displayName` and `sealed`. Story 005's result is unchanged.
- 2026-11-19 (owner): knowledge comes back in every English variant, so company knowledge written as `ENG` is not hidden by vendor knowledge in `ENU`. Otherwise the first language in sort order. This replaces the builder's ENU-first draft.
