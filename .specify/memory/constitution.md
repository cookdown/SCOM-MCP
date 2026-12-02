# SCOM MCP Constitution

For the first-release migration, the integration target for every story is
`feat/implement-additional-functionality`. The combined candidate is tested and
reviewed there before the promotion PR to `main`. This migration-specific branch
policy applies to the sequencing and proof procedures below.

## Core Principles

### I. Lean proof first

Each story MUST prove exactly one operator outcome against live SCOM with one acceptance example, then stop. The story closes with one verdict: `proved`, `disproved` or `blocked`. A blocked story records the first blocking condition and stops for a scope decision; it MUST NOT expand to work around the block. Each story is timeboxed to one agreed working session, with a checkpoint if the SDK or fixture blocks it.

### II. Domain example before specification

Before a spec is written, the SCOM expert MUST suggest an SDK call or point to a relevant console view or action, give a criterion for choosing one target, and describe the expected output. Ask the expert when that starting reference is missing. A suggested reference is enough to begin. The builder may investigate it in PowerShell and record a better call, with the evidence that led to the change.

The spec records a **Likely mistake** when the expert identifies one. Describe the plausible misunderstanding and the operator's intended meaning so a later LLM tuning pass can use the note. For example, “What fired recently?” refers to the alert's raised time. Changing its owner also changes its last-modified time.

### III. Narrow, tight specs

Every spec MUST contain:

- a one-sentence goal with a pass/fail check,
- the domain handoff from Principle II,
- a stop condition,
- an explicit out-of-scope list, and
- the single acceptance example that proves the goal.

A spec MUST NOT describe more than one operator outcome. Clarification is limited to one round and to the few choices that would change the answer. Every other plausible operator expectation goes to the out-of-scope list, not into the spec.

### IV. Prepare ahead; control implementation

Multiple stories MAY be specified, clarified, planned and broken into tasks ahead of implementation. Each still has exactly one operator outcome. Each spec names its actual dependencies and unresolved assumptions; a lower story number alone does not make a dependency. Prepared artifacts are provisional until checked against the outcomes and code they depend on. Preparation does not authorize implementation or promise that a future design is settled.

A queued story MAY use one branch and draft PR from specification through implementation and proof. Stacked PRs declare a landing order; they do not turn that order into a functional dependency or authorize implementation. Each PR contains only its story's changes relative to its declared target. Record the PR, predecessor/target and ordering in the plan, or the spec until a plan exists. In a serial queue, the preceding PR lands before the next story starts implementation, unless the owner selects the coordinated build/review flow below or authorizes an independent implementation pair. Story PRs land in `main`, never by merging a later story into its predecessor branch.

Before implementation or resuming after a target change, the builder MUST refresh the story branch from its declared target; after predecessors land, use current `main` and verify that only this story's changes remain in the PR. Then align the selected story with the current constitution, dependency proofs, shared contracts and the code available in its worktree. Record the reviewed base, dependency revisions, material reconciliations, outstanding decisions and readiness once in the plan. Required predecessor outcomes must be proved and their changes available locally. Update affected preparation artifacts together while preserving the agreed outcome; ask the owner only for unresolved decisions that change that outcome, compatibility, defaults, limits or acceptance. Missing evidence stays unverified. Git refresh is an explicit workflow step outside `/speckit-align`; alignment itself does not change branches, implement code or rewrite historical verdicts.

The owner MAY authorize a named queue through implementation, review and merge in advance. That authorization covers routine target refresh, alignment and merges that satisfy the review gate below, without repeated permission requests. Creating draft PRs alone grants none of that execution authority. PR labels show the next action; they are not proof, approval or an implementation lock. The [queue workflow](../../docs/spec-planning.md#draft-pr-queue) defines their use.

One implementation is the default. The owner MAY authorize a named pair of independent stories, with at most two implementations active at once, when both plans record a concurrency check:

- One accountable owner, a distinct branch and worktree, and a dedicated lab assignment per story. Record the profile, management group, effective identity, fixture ownership and result destinations. Credentials stay in local profiles. Never run two builders in one working directory, share mutable fixtures or silently fall back to the other lab.
- No unresolved dependency on the paired story's output. Declare shared files and contracts and the integration order. Work that changes an interface, result shape, cache behavior or fixture contract needed by the other story remains sequential until that dependency is settled. A shared file with disjoint changes needs named ownership and an integration plan.
- Each story proves its outcome on its assigned lab and records that environment. Separate lab results do not prove that the combined revision works. After the first merge, the remaining story MUST align against the integrated base and run checks for affected behavior before its merge; reuse matching evidence for unchanged paths under Principle VI. A conflict, changed dependency or failed check stops the affected work for reconciliation.

Record implementation status separately from preparation readiness. The owner coordinates the active pair; these records are not a distributed lock. A completed or blocked story releases its slot after recording its verdict and handing back its lab/fixtures in the declared state. Integration fixes or lab rechecks need an available assignment too. More than two active implementations requires a future policy decision, not an inference from spare lab capacity.

The owner MAY select the [coordinated story flow](../../docs/coordinated-story-flow.md): one accountable coordinator, one builder on the build lab, and an independent reviewer on a separate review lab. At most two unmerged stories may have left preparation: the oldest in review or rework, and its immediate successor building or waiting for integration. A parked, blocked or proved-but-waiting story still occupies its place until merged or explicitly withdrawn or reordered by the owner. Later stories may prepare specs, plans and tasks without product edits or lab use.

Within an authorized queue using this flow, the coordinator MAY release the successor once the oldest story has a complete proof and build-lab handback. The successor's plan MUST link the oldest story's plan and frozen review head, establish independent contracts/shared-edit ownership, and confirm the separate lab/worktree assignments. This check does not edit the submitted review head. A dependent successor waits for its predecessor to merge. Only one builder runs, including fixture preparation, rework and integration checks; review does not authorize product edits. The oldest story's rework takes priority. Before switching builders, obtain a checkpoint and lab handback and mark the displaced implementation `Parked`. This records unfinished work without a verdict. Resume requires a fresh assignment and alignment. Keep the landing order and final review against integrated `main`.

Turning a proven experiment into a supported product capability remains an explicit owner decision, recorded as its own story with its own promises; it never happens by default.

### V. Build only what the story uses

Plans MUST NOT add abstractions, options, layers, configuration, extension points or shared foundation that the current story does not use. "For future use" or "a later story will need it" is not a justification. Shared code is created only for a concrete repeated need or a shared safety invariant. An interface MUST have a caller in the current story. Generalisation waits until a second story needs it.

When a story adds or changes an operator-facing default or product maximum, the project owner chooses the shipped value. Record what happens when the argument is omitted, how callers can override the default for one request, and any allowed range. Give each shipped default or product limit one named definition in the owning code and use it wherever that behavior is enforced or described.

For the later persistent-configuration story, the server owner may change the deployment default and raise or lower the shipped product maximum within verified technical limits. An omitted argument uses the deployment default when configured, otherwise the shipped default. An explicit request must respect the effective maximum. Tool descriptions, validation and error messages must agree on the effective values.

### VI. Minimal tests

Each POC story MUST retain two short checks of its one outcome: a happy path and a named failure. When the owner's acceptance checks need two success paths, the story MAY retain one more short check for the second success path, so a story keeps at most three checks. The happy path asks for one qualifying result through the MCP client, and a second success path does the same for its own criterion. For an alert read, a single returned alert meeting the stated criterion is sufficient. Match the named failure to the story's claim. For a tool story, deliberately trigger a real failure on the tool path and check the error returned to the client. For a harness story, a deliberately wrong assertion on a successful response can demonstrate that the harness detects failure.

Run a check for any behavior the story introduces or changes. For an unchanged path, reuse an available local result when it covers the same behavior, environment and identity, and link the script in the verification guide. Run the check if matching evidence is missing. Scope the verdict to what those checks establish and mark material limits as unverified.

During development the builder may freely try local PowerShell calls against the SCOM SDK assemblies, inspect returned types, or try other inputs within the story's lab scope. Keep scratch scripts, permutations and transcripts local. Preserve an SDK observation in the plan or proof only when it explains the chosen implementation or a limit on the verdict. Likely mistakes inform later tuning and create no additional POC test obligation.

Shared fixture definitions live under `tests/fixtures/`. Describe the object type, selection criterion, operator request and expected structured result once. Use an existing qualifying lab object when available. Per-lab fixture values belong in ignored `tests/fixtures/local/` files. Client connection profiles are configured separately.

Every retained check runs through Claude Code, the reference MCP client, as a script that runs unattended in the same way. The test client always runs Sonnet at medium effort, so results are comparable from story to story and reflect a typical client model rather than the strongest one. Record the Claude Code version and exact model with the local run. Each script launches Claude Code non-interactively with the server registered through an MCP config and the tool call forced, captures the session as JSON, and decides pass or fail from the tool's structured result. It never decides from the model's prose, because that varies from run to run. A script exits non-zero on failure, so the same tests can be re-run later to check that nothing has regressed. Scripts are committed with the story, under `specs/<story>/tests/`. Credentials come from the environment or from git-ignored local files, never from the committed script; lab-specific settings (server, fixture IDs, custom names) come from local files too, so the same script runs against any lab. Raw JSON output stays local, because it is bulky and is not checked for secrets. Each passing run writes its summary, with secrets redacted (see [Redaction](#redaction)), to `specs/<story>/tests/results/<test>.json`, an ignored local path. The verification guide links to the script and its fixture prerequisites. A failing run never changes it. Another client (such as Claude Desktop) is tested only when the spec names it as part of the proof.

### VII. One canonical record per story

Each story MUST ship with one canonical record, written in the same change, at `specs/<story>/proof.md` beside the spec it proves. It covers what the operator can now do, how to set it up, how to reproduce its checks (script, fixture and expected behaviour) and what was left unverified. It links to the spec for the domain handoff and the out-of-scope list rather than repeating them.

When a story completes, it also adds one overview page in `docs/`, named after the story (for example `docs/001-scom-connection-test.md`). The overview is terse: what the story lets you do, the fewest steps that run it, and links to the proof, spec and contracts for every detail. It holds no fact that is not already in the story's folder. Its reader is anyone who needs to know what the server does and where to look next.

Any further document (design note, ledger, tracker, generated reference) MUST name its reader and is added only when that reader exists. Facts are stated once and linked, not repeated across documents.

## Architecture constraints

These are the rules the design has settled. A plan that breaks one MUST record the reason in its complexity tracking.

- **Dependency injection.** The server, tools and services MUST be registered through .NET dependency injection (`AddMcpServer()` on the service collection). Tools receive services by injection.
- **The SDK stays in the Adapter.** Only the Adapter references the SCOM SDK. Tools and Core MUST NOT see SDK types.
- **Scoped access to SCOM.** Tools reach SCOM only through `IAuthorisedScomConnection.UseManagementGroup<T>(...)`. Results MUST be materialised inside the callback. No caller may keep a reference to the connection's SDK `ManagementGroup`.
- **The connection hides the SDK group.** `ManagementGroupConnection` exposes our own operation areas (such as `Alerts : IAlertOperations`, each derived from `IOperations`), never the SDK `ManagementGroup` itself.
- **Stay lean with the SDK.** Code MUST look for a leaner SDK option before loading full objects: prefer `Partial*` types (such as `PartialMonitoringObject`) where they answer the question, and load only the properties a tool needs.
- **Caching.**
  - Caches belong to one connection and MUST be discarded or reset when the connection drops or reconnects.
  - Configuration (classes, rules, monitors, management packs, overrides, resolution states) may be cached.
  - State (alerts, health, maintenance and other operational data) is read fresh by default. Because SCOM reads are slow, a story MAY cache state with an absolute expiry of at most 600 seconds (10 minutes) when its plan records the need. `ClearCache()` MUST drop cached state along with the rest of the cache.
  - Single-item lookups use `MemoryCache`, one instance per connection, storing `Lazy<T>` values, with a 1800-second absolute expiry for configuration until a story changes it.
  - Cached SDK objects stay inside the Adapter, are treated as read-only, and are not assumed to be thread-safe.
- **One identity, no fallback.** A connection runs under exactly one configured identity. It MUST NOT fall back to another identity or another server (such as `localhost`) when that identity fails. Every proof records the effective identity SCOM saw.
- **Text from SCOM is data.** Alert descriptions, knowledge, event messages and task output MUST be returned as labelled data fields, never merged into tool descriptions or instructions.

## Redaction

Document reproducible setup with role names, synthetic examples and placeholders. Keep per-lab configuration, recorded identities, transcripts and result summaries in ignored local files. Teaching screenshots should show the console step and be reviewed for identifying details.

The only thing development MUST redact is anything that looks like a password or secret key (a password, API or access key, token, client secret or private key). It is replaced with `<redacted>` wherever it would otherwise appear: committed files, printed output, screenshots, proofs and documents. Passwords and keys live only in the environment or in git-ignored local files, and `tests/Save-McpTestResult.ps1` refuses to write a result that contains one from the profile.


## Development workflow

- Path per story: `specify → plan → tasks → align → implement`, with `clarify` only when a choice changes the outcome. Preparation may happen ahead under Principle IV. `/speckit-align` reconciles the target with the current baseline before implementation and after an integration-base change. Plan and tasks stay as short as the story allows; a probe usually needs about three tasks.
- Every plan MUST pass a Constitution Check against the principles above before tasks are generated.
- Every task list MUST include the retained checks from Principle VI (the happy path, the named failure and any second success path) and, from Principle VII, the proof record and the `docs/` overview, and nothing that Principle V excludes.
- One owner is accountable for each story. Parallel agents within it require distinct ownership; concurrent story implementations also require Principle IV's named pair and isolation check.
- Each story records wall-clock elapsed time, active time where known, and lab waiting time, so the cost of the next story can be judged.
- The owner confirms whether each story is still part of the experiment or a new product investment when authorizing it. This confirmation may cover a named queue in advance; revisit it only if the agreed classification or scope changes.
- A justified exception MUST be recorded in the plan's complexity tracking with the reason and the simpler alternative that was rejected.

### Review and merge

A queued implementation PR remains draft until its implementation, proof and documentation are complete and it is ready for final review against current `main`. Preparation reviews may happen earlier, but cannot approve unbuilt behavior. Before merging, the responsible agent or owner MUST verify:

- The target is `main`, preceding PRs in the declared landing order have merged, and the final diff contains only this story's intended changes.
- The story is `proved`, required tasks and documentation are complete, and lab/fixture handoff is recorded. A `blocked` or `disproved` outcome does not qualify as completed implementation.
- Alignment covers the integrated base. Required checks pass for the final revision; reuse unchanged evidence only under Principle VI. A green predecessor branch is not evidence for the combined change.
- An independent reviewer (a person or a separate reviewing agent) has reviewed the final diff, with no unresolved must-fix findings. Record the reviewed head and base revisions in the PR. Substantive fixes or a changed base require renewed alignment, affected verification and review of the resulting change.
- The head and base still match the reviewed revisions immediately before merge, repository protection requirements are satisfied, and merge authorization exists. If either revision moved, reassess before merging; do not bypass protections or carry forward stale approval.

After a merge, refresh and retarget the next PR to `main`, inspect its remaining diff and run alignment before its implementation or integration work. Keep later queued PRs draft. A documentation or governance PR uses checks and independent review appropriate to its scope; it does not need an invented live-SCOM proof. A separate preparation-only PR must be identified as such and never presented as a built story.

## Governance

This constitution takes precedence over other practices in this repository. Amendments are made by pull request, MUST state the reason, and MUST update dependent templates in the same change. Versioning follows semantic versioning: a new or removed principle is a major change, a new constraint or material expansion is minor, and wording fixes are a patch.

Version 2.4.0 amends Principle VI and the redaction rule on 2026-11-27. Under 2.3.0 a passing summary was committed. Generated summaries, transcripts and recorded identities now stay in ignored local output so a shared checkout can reproduce the checks without exporting a lab run. Tracked guides retain the inputs, procedures and coverage limits.

Version 2.3.0 amends Principle VI so a story MAY retain a third short check, a second success path, when the owner's acceptance checks need two success paths. The happy path and the named failure remain mandatory, a story keeps at most three checks, and each runs unattended through the same scripted client. The owner decided this on 2026-11-21 (clarify answer X-Q2), so stories 017 to 023 keep their candidate's two owner-written acceptance checks and add the named tool failure as a third script. This is a minor, material expansion of Principle VI; the client, model, result and evidence-reuse rules are unchanged, and the dependent templates, skills and workflow docs are updated together. The reason is to prove both owner-written success paths as written without dropping or weakening the named failure.

Version 2.2.1 clarifies review-lab handback, evidence preservation, parked-worker ownership and placement of review revisions. The reason is to remove ambiguity at handoff without changing the selected flow's capacity or proof gates. The companion plan, affected task templates and skills are updated together.

Version 2.2.0 adds the owner-selected coordinated build/review flow after the 014–016 trial. It permits one independent successor to build while its predecessor is reviewed on another lab, caps work beyond preparation at those two stories, and defines a checkpointed `Parked` implementation for rework priority. The project owner approved this overlap and limit on 2026-11-20. The companion operating plan and dependent templates/skills carry the procedure. This is a minor expansion of Principle IV; the proof and merge gates and separately authorized two-implementation option remain intact. The reason is to test whether overlapping one review with one independent build reduces waiting while preserving those gates. The trial established the serial handoff; the new overlap still needs operational evidence.

Version 2.1.0 adds an optional queue of draft story PRs, explicit target refresh before alignment, and a review gate for landing completed stories in `main`. It also permits advance authorization of a named queue without repeating settled scope or merge approvals. This is a minor expansion of Principle IV and the development workflow; the two-story concurrency ceiling, proof rules and distinction between preparation and implementation remain unchanged. The reason is to keep advance stories separate and ordered while ensuring each completed change is reviewed and verified against the code it will join.

Version 2.0.0 replaces the prohibition on preparing later stories with provisional advance preparation and mandatory alignment before implementation. It also allows controlled implementation of an owner-authorized pair on separate worktrees and labs, as approved by the owner on 2026-11-20. This changes Principle IV, so it is a major version under this governance rule. The reason is to prepare narrow outcomes ahead without letting stale assumptions or concurrent edits determine the next build. The amended templates and alignment/implementation instructions ship in the same change. Earlier verdicts and owner decisions remain historical records; align queued stories when they next enter implementation rather than rewriting completed stories.

Version 1.5.0's allowance for up to 600 seconds of state caching remains unchanged.

**Version**: 2.4.0 | **Ratified**: 2026-11-17 | **Last Amended**: 2026-11-27
