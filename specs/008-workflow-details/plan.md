# Implementation Plan — 008 Explain one workflow

**Spec** [spec.md](spec.md) · **Date** 2026-11-19 · **Branch** `claude/busy-goodall-fb7dd1` · **Constitution** 1.4.0

## Approach

A new tool, `scom_get_workflow`, on a new `WorkflowTools` class, calls one method on a new workflows area: `UseManagementGroup(c => c.Workflows.GetWorkflow(id))`. It builds on story 005, which already reads the monitor or rule that raised an alert, and on story 007, which added the `unavailable` pattern and is proved and merged.

- **Host** (`src/CookdownCommunity.Scom.Mcp.Host/Tools/WorkflowTools.cs`): the tool and `WorkflowDetailResult { Workflow?, Error? }`. It parses `workflowId` with `Guid.TryParse` before reaching SCOM. Not found and failures are handled as `scom_get_object` handles them ([R11](research.md#r11-input-and-errors)). The existing `WithToolsFromAssembly()` registers it.
- **Connection** (`src/CookdownCommunity.Scom.Mcp.Adapter/Connection/ManagementGroupConnection.cs`): adds `Workflows : IWorkflowOperations`, created on first use through a private `Lazy`, beside `Alerts`, `Maintenance` and `Objects`.
- **Adapter** (`src/CookdownCommunity.Scom.Mcp.Adapter/Operations/Workflows/`): `IWorkflowOperations.GetWorkflow(Guid)` and `WorkflowOperations : BaseManagementGroupOperation`. In order:
  1. `Monitoring.GetMonitor(id)`, then `Monitoring.GetRule(id)`, moving on after each `ObjectNotFoundException`; if neither is found, null. Then the identity, category, monitor type and `GetManagementPack()` of the one found ([R1](research.md#r1-the-workflow-read), [R2](research.md#r2-category), [R4](research.md#r4-packs)). A failure here is the call's `error`.
  2. Then three guarded parts. An unexpected exception in one is caught, its part is left out, and `{ part, reason }` is added to `unavailable` ([R10](research.md#r10-partial-failure-and-unreadable-articles)):
     - `target`: `EntityTypes.GetClass(Target.Id)` ([R3](research.md#r3-target-and-parent)).
     - `parent`: for a monitor with a `ParentMonitorID` only, `Monitoring.GetMonitor(ParentMonitorID.Id)` ([R3](research.md#r3-target-and-parent)).
     - `knowledge`: one `Knowledge.GetKnowledgeArticles(criteria)` fetch, then the visible articles only, the English rule, each article's pack and type, and its text and cap ([R5](research.md#r5-the-knowledge-read) to [R9](research.md#r9-text-cap)). An article that cannot be read is left out and listed; the rest are returned.
  3. `KnowledgeText`, internal and static, in the same folder: MAML to text, HTML to text, and the surrogate-safe cut ([R7](research.md#r7-maml-text) to [R9](research.md#r9-text-cap)). `ScomValues.NullIfEmpty` is reused; `ScomValues` does not change.
- **Core** (`src/CookdownCommunity.Scom.Mcp.Core/Workflows/`): the new types in the [tool contract](contracts/scom_get_workflow.md#types). Story 007's `UnavailablePart` and `ObjectClassRef` are reused. `UnavailablePart` gains three part constants, and both get a wider summary. Story 005's `AlertWorkflow.MonitorKind` and `RuleKind` give `kind`. Every nullable member is a constructor parameter with a `null` default.
- **Fixture**: the lab-write script `specs/008-workflow-details/tests/Set-KnowledgeFixture.ps1` ([R13](research.md#r13-fixture-and-lab-write)), and the [Workflow details](../../tests/fixtures/README.md#workflow-details) section of `tests/fixtures/README.md`, added in this change.

**Default and maximum**: `WorkflowKnowledgeArticle.MaximumTextLength = 8000` in Core (owner's value, product policy, no per-call override). `KnowledgeText`'s cut uses it. The tool description states it as literal text ([Complexity Tracking](#complexity-tracking)). No input takes a number, so there is no range to validate.

**SDK evidence**: every member above was confirmed by offline reflection over the installed SCOM 2022 console SDK on 2026-11-19 ([research](research.md)). The knowledge read, the MAML reader settings and the pack writes are the prototype's validated operations. Four things can only be seen live, so the owner checks them in quickstart steps 0 and 1 (lab checks L1 to L4). L1, L2 and L4 come before any code. L3, the fixture write, may run alongside the code, because tasks T002 and T003 run in parallel:

- each fixture workflow's runtime type, category, parent and target;
- the knowledge rows under account B, including the link shape;
- the fixture write;
- each read's time.

**Order of work**

1. Owner: quickstart step 0, the read-only lab checks L1, L2 and L4. Record the outcomes in [research R14](research.md#r14-lab-check-outcomes).
2. Write `Set-KnowledgeFixture.ps1`. The owner runs it with `-AllowLabWrite` (quickstart step 1, lab check L3), and it writes the expected file.
3. The Core types and the two story 007 changes, `KnowledgeText`, `WorkflowOperations`, the connection property and the tool. Build.
4. The two test scripts, then the runs (quickstart steps 3 and 4).
5. Story 001's connection test, for the effective identity (quickstart step 5).
6. `proof.md`, `docs/008-workflow-details.md` and the secret search.

## Live proof

- **Fixture**: [Workflow details](../../tests/fixtures/README.md#workflow-details). `Set-KnowledgeFixture.ps1` writes the values to `tests/fixtures/local/expected-workflow-details.json` from SCOM.
- **Happy path**: `test-workflow-details-happy.ps1`, one call each for the fixture monitor and rule, with the assertions in [contracts/test-scripts.md](contracts/test-scripts.md#happy-path).
- **Named failure**: `test-workflow-details-not-found.ps1`, one call with story 005's monitor alert ID, expecting an `error` naming it ([contract](contracts/test-scripts.md#not-found)).
- **Reused evidence**: story 003's verified result covers the connection and missing-SDK failure path. No earlier story's code path changes. Story 007's two Core types gain only constants and wider summaries, and `ManagementGroupConnection` gains only a property, so stories 003 to 007's scripts are not re-run.
- **Timebox and blockers**: half a day. Blocking: no monitor in a sealed lab pack with an English product article; the fixture write failing, in particular adding the rule's article to its own pack; account B unable to read knowledge; a fixture article stored in neither MAML nor HTML; or the call taking longer than the client allows.

## Constitution Check

Checked against 1.4.0, before and after design. **Result: pass, with two deviations (Principles III and IV) and one exception recorded.**

| Rule | Result |
|---|---|
| I. Lean proof first | Pass. One outcome, three verdicts, half-day timebox, blocking conditions named. |
| II. Domain example | Pass. The spec holds the console's monitor and rule properties, the prototype's validated reads (C06, C40) and writes (A06, A01), the fixture criterion and the expected result. The likely mistakes are recorded for tuning. |
| III. Narrow spec | Deviation, at the owner's request. Principle III allows one clarify round. The owner asked for a second round covering every open question (eight questions), as with stories 006 and 007. Both rounds are in the spec's Clarifications, and the checklist records the second. One outcome; FR-004 bounds what is read. |
| IV. One story at a time | Deviation. Story 007 has its verdict (`proved`), so 008 may be specified and planned. But another session is drafting story 009 (object timeline) at the same time, before 008 has a verdict. The owner is running both, so it is recorded here and belongs in 009's plan too. |
| V. Build only what the story uses | Pass. Every new type and member has a caller in this story. `IWorkflowOperations` has one caller, the tool, as the other areas do, and `KnowledgeText` has one caller. Story 007's `UnavailablePart` and `ObjectClassRef` are reused, not copied, because they are the same shape for the same thing. The surrogate-safe cut repeats story 005's three lines rather than moving them ([R9](research.md#r9-text-cap)). No cache, no options and no new package: HTML is handled with regular expressions ([R8](research.md#r8-html-text)). This story's proof uses the fixture script. The cap has one named definition, with the description exception below. |
| VI. Two checks | Pass. A happy path (one call per fixture workflow) and a real tool failure, through Claude Code and the unchanged harness, deciding from structured results. Introduced behaviour the checks do not exercise is listed as unverified in SC-003. Scratch probing stays local; only the L1 to L4 outcomes are kept. |
| VII. One record | Pass. `proof.md` and `docs/008-workflow-details.md` follow the verdict. `research.md`, both contracts and `quickstart.md` name their readers. `data-model.md` is not generated: the tool contract's Types table is the one definition of the shapes, as in stories 005 and 007. The fixture section in `tests/fixtures/README.md` is added in this change. |
| Dependency injection | Pass. `WorkflowTools` receives `IAuthorisedScomConnection` by injection, as `ObjectTools` does. |
| Connection hides the SDK group | Pass. `Workflows : IWorkflowOperations` is our own area; the SDK group stays private. |
| SDK stays in the Adapter | Pass. The workflow, class, parent, articles and packs are read and dropped inside `GetWorkflow`. `KnowledgeText` is `internal` to the Adapter and works on strings. Only Core types leave. |
| Scoped access | Pass. Every read, the text extraction and the mapping happen inside the callback. |
| Lean with the SDK | Pass. Keyed lookups only, and one knowledge fetch filtered by element ID, with no full pack or object loads. The fetch has no row bound because the SDK offers none ([R5](research.md#r5-the-knowledge-read)); rows are dropped after mapping. |
| Caching | Pass. Nothing is cached ([R12](research.md#r12-caching-and-cost)), and knowledge is never cached (FR-004). |
| One identity, no fallback | Pass. No connection change beyond the new area property. The fixture script, a lab write, connects as story 006's does: as the Windows user, or with `SCOM_USERNAME` and `SCOM_PASSWORD`. |
| Text from SCOM is data | Pass. Names, descriptions, categories, pack names, knowledge text and failure reasons are result values only. The tool description is fixed text and says knowledge is returned as data (FR-006). Knowledge content is parsed with DTDs prohibited and no resolver; no link is followed and no script is run. |

## Complexity Tracking

| Exception | Reason | Simpler alternative rejected |
|---|---|---|
| The knowledge text cap (8,000) appears as literal text in the tool description as well as in `WorkflowKnowledgeArticle.MaximumTextLength` (Principle V asks for one named definition used wherever a value is described). | `[Description]` text must be a compile-time constant, and C# cannot turn an `int` constant into constant text. The constant's doc comment names the description, and quickstart step 2 checks they agree. Stories 006 and 007 record the same exception. | Registering the tool at runtime with a description built from the constant. That adds a second registration path beside `WithToolsFromAssembly()` for one string. |

Story 003's two Principle V exceptions (`BaseManagementGroupOperation`, and `IOperations.ClearCache()` with no caller) remain as recorded in [story 003's plan](../003-resolution-states/plan.md#complexity-tracking). `WorkflowOperations` is the base class's fourth subclass.
