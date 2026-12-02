# Feature Specification — 018 · Get group health

[Implementation plan](plan.md) · [Rerun instructions](proof.md)

**Input**: the owner's candidate [Get Group Health specification](../../docs/get-group-health-spec.md), specified as one story on 2026-11-20 at the owner's request. See the [plan](plan.md), [tasks](tasks.md) and [proof](proof.md) for implementation and verification. The candidate holds the SCOM performance and reliability evidence; this spec carries forward only what decides the design.

## Goal

An operator who gives `scom_get_group_health` a group's ID gets how many of its direct members are in each stored health state, how many are available, not available or in maintenance, and, unless they ask for counts only, its Warning and Error members worst first, at most 25 by default, saying when the list was cut. **Pass**: the members and counts-only checks below agree member for member with an independent read of the group's direct members recorded just before the run, and the not-a-group check gets its `error`. **Fail**: anything else.

## Clarifications

### Session 2026-11-21 (the owner's answers to the clarify batch for stories 017–023, given 2026-11-20)

- Q: Is every failure in stories 017–023 `{ error }` in the result, or story 016's `isError` result with a `code` (X-Q1)? → A: `{ error }` in the result for every batch tool, as tools 001–013 return it. This settles the style of 018-Q4's not-a-group error.
- Q: May a story keep a third script for its named failure rather than fold it into check 2 (X-Q2)? → A: Yes. Principle VI is to be amended so that each story keeps the candidate's two acceptance checks and adds its named tool failure as a third script. Here the call on an object that is not a group becomes its own script.
- Q: What are the member list's default and maximum (X-Q3, settles 018-Q1)? → A: Default 25, allowed 1–200, in 018, 019 and 023 alike.
- Q: May a fixture use a lab write that no check strictly needs (X-Q4, settles 018-Q8)? → A: Yes: the optional writes are added too, and this story's fixture gains the candidate's Error member, scripted with `Set-PartyCheckoutEndpoint.ps1 -Fail`.
- Q: What does a healthy count mean (X-Q6)? → A: Both values are counted: health and availability are two separate sets of counts. The state counts go by stored health state, whatever the member's availability, and the availability counts are `available` and `notAvailable`. With X-Q13 the healthy count is `success`.
- Q: Which health words does the tool use (X-Q13, settles 018-Q3)? → A: SCOM's SDK names everywhere in the batch: Success, Warning, Error and Uninitialized, with count keys `success`, `warning`, `error` and `uninitialized`. Shipped stories 007 and 011 keep their words.
- Q: Is the group's ID input named after the shipped convention (X-Q15)? → A: Yes: `objectId`, as every other object input. The tool's name and title, the story's directory and its branch keep their names.
- Q: Are the 2026-11-20 probe figures acceptable as recorded only in the spec (020-R2, for all seven specs)? → A: Yes, as recorded; the build re-records them.
- Q: Is a non-integer `limit` named as a second exception to "no MCP error" (021-R1, for 018, 019, 021 and 023)? → A: No exception is named, and a fractional `limit` stays unverified.
- Q: Does the result count members that are not available or in maintenance, and list them (018-Q2)? → A: Counts only: `available`, `notAvailable` and `inMaintenance` beside the state counts. The member list stays Warning and Error members.
- Q: How is an object that exists but is not a group answered (018-Q4)? → A: `{ "error": "Object <id> is not a group." }`, distinct from not-found.
- Q: Is a listed member that is itself a group flagged (018-Q5)? → A: No.
- Q: How are listed members ordered (018-Q6)? → A: Error, then Warning, then any other value; then display name, then ID.
- Q: Does the result carry the group's own health (018-Q7)? → A: No; the description points to `scom_get_object`.
- Q: How can an operator supply a group GUID (018-R1)? → A: Yes; the ID comes from outside the server.

## Dependencies and assumptions

- **Story 007** (proved): its object load (`GetObject<PartialMonitoringObject>`, with `ObjectNotFoundException` meaning no object), its not-found error text, its rule that a stored health value outside the known four is returned as its number in invariant text, and story 004's UTC time rule are reused ([007 research R1](../007-object-details/research.md#r1-the-object-load), [R9](../007-object-details/research.md#r9-health-words)). Its console health words (`ObjectOperations.Words`) are not: this story reports SCOM's SDK names (decision 3). The code is present in this worktree.
- **Stories 014 and 015** (proved, merged): an installed tool must ship a bundled help entry ([014 FR-008](../014-offline-tool-help/spec.md)), and its root input schema is closed with unknown keys rejected before the handler ([015](../015-reject-unknown-arguments/spec.md)). The code is present.
- **Unverified assumptions**, carried from the candidate:
  - `ObjectNotFoundException` also covers an object the account cannot see (decompilation only), and a restricted role counts only the members it can see;
  - whether an unavailable (gray) member keeps its last stored state in general: a gray agent kept Success in the prototype's Q05 run, while the 250 unavailable members of the candidate's large-group run all read Uninitialized;
  - no standing lab group has an Error direct member, so the fixture makes one with a lab write (decision 11). No fixture group then holds both Error and Warning members, so Error before Warning in one list stays unproved;
  - no group above 250 direct members has been read, and the one 250-member group read had connector-written membership, not a populator's; no standing lab group has more than 20 direct members (probe, 2026-11-20).

## Domain handoff

- **Expert's starting reference** — the prototype's C42 members by health state and C14 group members, validated on SCOM 2022 as an administrator, and the Q33 user story. The console's equivalent is a state view scoped to the group. The candidate's [SCOM notes](../../docs/get-group-health-spec.md#scom-notes-for-performance-and-reliability) settle the three reads, the cost and the health mapping. A read-only probe on 2026-11-20 found 113 lab groups with 196 direct members in all, none of them in Error; the owner accepted its figures as recorded, and the build re-records them (020-R2).
- **Fixture** — the candidate's [suggested lab fixture](../../docs/get-group-health-spec.md#suggested-lab-fixture), read-only except for the candidate's Error member, which the owner added as a lab write (decision 11):
  - *Group*: a lab group whose direct members, recorded just before the run, include at least two in Warning or Error and at least one in another state. The starting choice is `MSSQL Reporting Services: Reporting Services Alerts Scope Group`. SCOM doesn't hold product health fixed, so the fixture is chosen by this criterion, not by name.
  - *Error member (lab write)*: before recording, `Set-PartyCheckoutEndpoint.ps1 -Fail -AllowLabWrite`, run on the agent that holds the `Checkout API` endpoint (AGENT01 today), drives the endpoint's availability monitor to Error. `Party Checkout Scope Parent` (`Cookdown.Lab.Party.Checkout.ScopeParent`) then holds that endpoint and the nested group `Party Checkout Scope Nested`, which the candidate found Uninitialized. `-Clear -AllowLabWrite`, once the scripts have run, returns the monitor to Success and auto-resolves its alert.
  - *Independent read*: for each fixture group, the targets of the group's `System.Containment`-derived relationships (derived classes recursive, one level, deleted rows dropped), each with its stored state, availability and maintenance flag. The candidate found this matches the one-level member read on all 64 non-empty lab groups.
  - *Not a group*: the `Party Checkout` service (`Cookdown.Lab.Party.Checkout.Service`, a singleton in the lab pack). Its one-level read returns its 2 components.
  - Values go in `tests/fixtures/local/expected-group-health.json`. The plan adds the definition to `tests/fixtures/README.md`.
- **Expected result** — Compare the complete direct-member counts and sorted Warning and Error members with the independent fixture record. With `limit: 1`, the qualified group returns the first member, `truncated: true` and unchanged counts. With `countsOnly: true`, it returns the same counts without members. The failed Checkout API endpoint appears in Error in Party Checkout Scope Parent. The Party Checkout service ID returns the not-a-group error naming that ID.
- **Likely mistake**:
  - *A group's own health is not its members' health.* The probe found two nested lab groups Uninitialized although each holds one Success member, and their parents Uninitialized too. "Is anything in group X unhealthy?" means this tool. "What is group X's health?" is `scom_get_object` on the group.
  - *SDK words, not the console's.* States are SCOM's SDK names. `scom_get_object` (story 007) shows the same states in the console's words, so Success there is Healthy, Error is Critical and Uninitialized is Not monitored.
  - *Uninitialized is not Success.* A member with no stored state counts as `uninitialized`, never as `success`.
  - *Direct members only.* A nested group is one member with its own stored state, and its members are not counted.
  - *Availability and maintenance are not states.* `available`, `notAvailable` and `inMaintenance` are counted beside a member's state, not in place of it. A member in maintenance reads Uninitialized after about two and a half minutes (story 007).
  - *Success does not mean available.* A gray member can keep its stored state: when the prototype's Q05 run stopped AGENT02's health service, its agent went not available while its stored health stayed Success. Such a member is counted in both `success` and `notAvailable`.
  - *Empty is not proof.* An empty list for a scoped role does not show that the group is empty.
  - *A non-group's related objects are not members.* SCOM's member read returns a computer's or a service's contained or hosted objects without an error, so the tool refuses an object that is not a group rather than report them.

## User Scenarios & Testing

1. **Members** (the candidate's check 1) — Given the fixture group and its record, when the members script calls `scom_get_group_health` with its `objectId` and no other input, then the result has no `error`, `group.id` is that ID, each `counts` value equals the record's, and `members` lists exactly the recorded Warning and Error members in FR-005's order, each with its recorded state, availability and maintenance flag, with `truncated` false. A second call in the same session with `limit: 1` returns only the first of those rows, `truncated` true, and the same `counts`. A third call, with the `objectId` of `Party Checkout Scope Parent` while the endpoint is failed, returns `counts` equal to that group's record and `members` holding only the `Checkout API` endpoint, in `Error`.
2. **Counts only** (the candidate's check 2) — Given the same group and record, when the counts script calls once with the `objectId` alone and once with `countsOnly: true`, then both `counts` equal the record's and each other, and the second result has no `members` and no `truncated`.
3. **Not a group** (this story's named failure, a third script under the Principle VI amendment) — Given the fixture's `Party Checkout` service, when the not-a-group script calls with its ID as `objectId`, then the result is an `error` in the structured result that contains that GUID and is the not-a-group error, not the not-found one, with no `groupHealth` and no MCP error.

## Functional Requirements

- **FR-001** — The server exposes `scom_get_group_health`, titled "Get group health": read-only, idempotent, not open-world, with structured content. Its description is fixed text with no SCOM text and ends with story 014's help hint. It says that only direct members are counted and nested groups are not expanded, that counts cover every visible direct member while the list holds Warning and Error members only, up to `limit`, that states are SCOM's SDK names (Success, Warning, Error, Uninitialized) counted apart from availability, and that a group's own health comes from `scom_get_object`. It has a bundled help entry, and story 015's closed schema and unknown-argument rejection apply unchanged.
- **FR-002** — Inputs. No other input exists.

  | Input | Required | Rule |
  |---|---|---|
  | `objectId` | yes | The group's GUID, found outside the server (decision 12). |
  | `countsOnly` | no | `true` leaves the member list out. Omitted or null is `false`. |
  | `limit` | no | The most rows in the member list. When omitted or null, the **default is 25**. A caller may pass **1 to 200**. It is checked even with `countsOnly: true`, where it has no effect. |

  The default and maximum are product policy chosen by the owner, not verified technical limits (decision 1). Each has one named definition in the owning code, used wherever it is enforced or described: validation, error message, tool description and help entry.
- **FR-003** — The read, from the candidate's SCOM notes, at most three reads per request (fewer for an unknown ID or a non-group) and none per member, inside the `UseManagementGroup` callback:
  1. the group, with `EntityObjects.GetObject<PartialMonitoringObject>(objectId, new ObjectQueryOptions())`, as story 007 loads an object;
  2. `IsInstanceOf` against `System.Group` (`EntityTypes.GetClass(SystemClass.Group)`), which derived group classes such as computer groups pass. An object that fails it gets the not-a-group error, and its members are never read (decision 4);
  3. the members, with `EntityObjects.GetRelatedObjects<PartialMonitoringObject>(objectId, TraversalDepth.OneLevel, new ObjectQueryOptions())`: no relationship-class filter, never `Recursive`, no criteria.

  Counting, filtering, sorting and cutting run in code on the copied rows. No per-member `GetObject`, `GetStateHierarchy` or `GetMaintenanceWindow`, and no full `MonitoringObject`. Nothing is cached by this story: health is read on every call, and the `System.Group` class comes from the SDK's `CacheMode.Configuration` cache. A throw during any read is the call's `error`, never zero counts.
- **FR-004** — Counts. `counts` is `{ "total", "success", "warning", "error", "uninitialized", "available", "notAvailable", "inMaintenance" }`, with health and availability counted separately over the same members (decision 2):
  - `total` is every direct member read, each counted once by ID, the same whatever `limit` and `countsOnly` say;
  - the four state counts go by stored health state, whatever the member's availability, in SCOM's SDK names (decision 3): `success` (Success), `warning` (Warning), `error` (Error) and `uninitialized` (Uninitialized, and a member with no stored state). They sum to `total`, save for the case below;
  - `available` counts members whose `IsAvailable` is true and `notAvailable` those whose `IsAvailable` is false, so the two sum to `total`. `inMaintenance` counts those in maintenance mode. They are flags, not states, outside the state sum: a gray member that keeps Success is counted in both `success` and `notAvailable`;
  - a stored value outside the four (none seen) is listed under FR-005 with its number as invariant text, story 007's rule, and is in `total` but in none of the four state counts.
- **FR-005** — The member list, unless `countsOnly` is true:
  - `members` holds the direct members whose state is Warning or Error, or a value outside the four. Success and Uninitialized members are counted, not listed, whatever their availability or maintenance (decision 2);
  - rows sort Error, then Warning, then any other value, then by display name (ordinal, ignoring case), then by ID text (decision 6);
  - the sorted list is cut to `limit` rows. `truncated` is true exactly when more such members exist than were returned, and `counts` are never cut;
  - each row is `{ "id", "displayName", "path", "state", "stateLastModified", "isAvailable", "inMaintenance" }`. `state` is the SDK name, or the number as invariant text for a value outside the four. `path` and `stateLastModified` are left out when SCOM has none, and times are UTC ISO 8601 with `Z`, as in story 007;
  - a member that is itself a group is a row like any other, neither flagged nor expanded (decision 5);
  - a group with no visible direct members returns `total` 0 and an empty `members`, not an error.
- **FR-006** — The result holds exactly one of `groupHealth` or `error`. Null fields are left out. `groupHealth` is `{ "group": { "id", "displayName" }, "counts", "members", "truncated" }`, with `members` and `truncated` left out when `countsOnly` is true. Display names and paths are SCOM text, returned only as data.
- **FR-007** — Failures are `{ "error": "<text>" }` in the result, as tools 001–013 return them, and none is an MCP error except story 015's rejection (decision 8):
  - a malformed `objectId`, or a `limit` outside 1 to 200, returns an `error` that says what is allowed, before SCOM is reached;
  - an ID that is no object, or (unverified) one the account cannot see, returns `{ "error": "No object has ID <id>." }`, story 007's text;
  - an object that is not a group returns `{ "error": "Object <id> is not a group." }` (decision 4);
  - a connection failure or missing SDK returns an `error` as the other tools do.
- **FR-008** — The three scripts are `specs/018-get-group-health/tests/test-group-health-members.ps1`, `test-group-health-counts-only.ps1` and `test-group-health-not-a-group.ps1`. They run through `tests/Invoke-McpTest.ps1` unchanged, decide from structured results only, compute expectations from `tests/fixtures/local/expected-group-health.json`, and save passing summaries under `specs/018-get-group-health/tests/results/`.

## Success Criteria

The builder runs on Fast Lab. The independent reviewer uses SCOM Lab for its selected checks.

- **SC-001** — The members script (scenario 1) exits 0 in one unattended run on Fast Lab.
- **SC-002** — The counts script (scenario 2) exits 0 in one unattended run on Fast Lab.
- **SC-003** — The not-a-group script (scenario 3) exits 0 in one unattended run on Fast Lab.
- **SC-004** — The proof records the client version, model and effective identity, and the measured cost of a first (cold) and a following call on the fixture group in one host process. It marks as unverified: restricted roles; Error before Warning in one member list unless a live fixture holds both; an unavailable member, a member in maintenance and a member that is a group, unless the fixture has one; a stored value outside the four; an empty group; groups above 250 direct members; an ID that is no object; a malformed `objectId` and an out-of-range or fractional `limit`; and the connection and missing-SDK failures.
- **SC-005** — If the build changes code an earlier story uses, such as to share story 007's object load, it re-runs every earlier story's scripts with their fixtures brought up, as story 011's SC-005 did. Otherwise the proof says no shared code changed.

## Stop condition

Record the verdict once all three scripts have run. Timebox: one working session. The first blocking condition stops the work: the assigned lab is unreachable; no lab group meets the fixture criterion just before the run; the `-Fail` write does not leave the `Checkout API` endpoint in Error as a direct member of `Party Checkout Scope Parent`; either fixture group's direct members or their states change between recording and the run; at recording, SCOM's one-level member read and the independent read disagree; or the `Party Checkout` service is missing or reads as a group.

## Out of scope

- Class health (every instance of a class), which the candidate defers.
- Nested groups' members, member computers' hosted objects and any `Recursive` read.
- Flagging or expanding members that are groups.
- The group's own rolled-up health, its monitors and its alerts (`scom_get_object`, the alert tools).
- Looking a group up by name; listing or searching groups. The group's ID comes from outside the server (decision 12).
- Why a member is unhealthy, its alerts, history and maintenance windows.
- Listing Success, Uninitialized or only-unavailable members; filtering by state, availability or maintenance; caller-chosen sort; paging past `limit`.
- A read time, a state cache, data warehouse availability, restricted-role proof.

## Decisions

Owner decisions, answered 2026-11-20 in the clarify batch for stories 017–023 and recorded on 2026-11-21 (see [Clarifications](#clarifications)). Decisions 1 to 6 keep the numbers of the provisional builder decisions they replace: the owner confirmed 4, 5 and 6, confirmed 2 with an `available` count added, and changed 1 and 3.

1. **Member-list cap** — Owner, 2026-11-20 (X-Q3, settling 018-Q1): `limit` defaults to 25 and allows 1 to 200, as stories 004, 006 and 016 do for their lists, and the same in stories 019 and 023. The list is cut after sorting and says so with `truncated`; counts always cover every direct member. SCOM has no bounded member fetch, so the cap bounds the output, not the read.
2. **Availability and maintenance counts** — Owner, 2026-11-20 (018-Q2 with X-Q6): counts only, with the member list unchanged. Health and availability are two separate sets of counts over the same members: the state counts by stored health state, whatever the availability, and `available` and `notAvailable` beside them, with `inMaintenance`, all outside the state sum. Story 020 counts its agents the same way. They are free on the same rows, Q33 asks for them, and they are flags, not health states.
3. **Health words** — Owner, 2026-11-20 (X-Q13, settling 018-Q3): SCOM's SDK names, Success, Warning, Error and Uninitialized, as in the candidate's check 1, with the count keys `success`, `warning`, `error` and `uninitialized`. Every batch tool reports them; shipped stories 007 and 011 keep the console's words.
4. **A non-group ID** — Owner, 2026-11-20 (018-Q4), confirming the provisional pick: the structured error `Object <id> is not a group.`, distinct from story 007's not-found error. The `System.Group` check runs before the member read, because that read answers a non-group with its contained or hosted objects.
5. **Members that are groups** — Owner, 2026-11-20 (018-Q5), confirming the provisional pick: not flagged and not expanded. Each member's own stored state is what counts, and the likely mistake above warns that a nested group's own state may say nothing about its members.
6. **Member-list order** — Owner, 2026-11-20 (018-Q6), confirming the provisional pick in SDK words: Error, then Warning, then any other value; then display name, ordinal ignoring case; then ID. Worst first is what the operator acts on (Q33), and the ID breaks display-name ties.
7. **Named failure** — Owner, 2026-11-20 (X-Q2): the call on the `Party Checkout` service, an object that is not a group, is its own third script (scenario 3), and the candidate's two checks stay checks 1 and 2. This rests on the Principle VI amendment (Dependencies).
8. **Errors** — Owner, 2026-11-20 (X-Q1): every failure is `{ error }` in the result, as tools 001–013 return it, not story 016's `isError` result with a `code`.
9. **Input name** — Owner, 2026-11-20 (X-Q15): the group's ID is `objectId`, as every other object input in the batch and the shipped tools, so a caller who passes `objectId` is not rejected by story 015. The tool keeps `scom_get_group_health`, titled "Get group health", and the directory and branch keep their names.
10. **The group's own health** — Owner, 2026-11-20 (018-Q7): left out; `scom_get_object` returns it, and a group's own row may say nothing about its members (likely mistake).
11. **An Error member by a lab write** — Owner, 2026-11-20 (X-Q4, settling 018-Q8): the fixture gains the candidate's Error member. `Set-PartyCheckoutEndpoint.ps1 -Fail` drives the `Checkout API` endpoint's availability monitor to Error before recording, and `-Clear` follows the scripts.
12. **Finding a group's ID** — Owner, 2026-11-20 (018-R1): accepted. The operator can find the group's GUID in the SCOM console or shell.

Builder decisions (2026-11-20, specification):

- The availability count is `notAvailable`, not `unavailable`, because stories 007 and 011 use `unavailable` for parts that failed to read.
- Check 1 makes a second call with `limit: 1`, so it sees a cut list beside unchanged counts, as the candidate asks.
- Check 1 makes a third call, on `Party Checkout Scope Parent` while the endpoint is failed, so the Error member of decision 11 is read in the candidate's check 1, which compares stored states (2026-11-21, recording the clarify answers). No fixture group holds both Error and Warning members, so Error before Warning stays unverified.
- The fixture group is chosen by a criterion, starting with the candidate's MSSQL Reporting Services group, because SCOM doesn't hold product health fixed.

## Notes: bulk-read review (2026-11-21, not yet applied)

The owner asked for faster bulk listings of states and agents. A read-only lab review on 2026-11-21 compared routes for this story's member read and found the drafted single `GetRelatedObjects<PartialMonitoringObject>(id, OneLevel)` is already the floor: 42–55 ms warm on groups of 2–20 members, byte-identical to an independent containment read. Passing `ObjectQueryOptions.Default` instead of `new()` saves about 1–3 ms warm and 5 ms cold with identical output; the plan may adopt it. Caveats for planning: `PartialMonitoringObject.IsAvailable` reads true when the stored value is NULL, so `available + notAvailable = total` holds only through that mapping; the member read is unpaged (a 10,000-member group is roughly 1.5–2.3 s and 190 MB transient, extrapolated). No requirement text has been changed for this review.
