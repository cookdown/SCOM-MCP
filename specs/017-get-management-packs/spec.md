# Feature Specification — 017 · Get management packs

[Implementation plan](plan.md) · [Rerun instructions](proof.md)

**Input**: the owner's candidate [Get Management Packs specification](../../docs/get-management-packs-spec.md), specified as one story on 2026-11-20 at the owner's request. See the [implementation plan](plan.md) for current preparation status. The candidate holds the SCOM performance and reliability evidence; this spec carries forward only what decides the design.

## Goal

An operator who gives `scom_find_management_packs` a pack ID, an exact system or display name, a name fragment or nothing gets every visible matching pack's system name, display name, version and sealed state, 100 per response unless `limit` asks for 1 to 200, with a cursor for the rest of the matches saved by the first call. **Pass**: the lookup and pages checks below agree row for row with a catalogue recorded independently just before the run, and the wrong-cursor check gets its `error`. **Fail**: anything else.

## Clarifications

### Session 2026-11-21 (the owner's answers to the clarify batch for stories 017–023, given 2026-11-20)

- Q: Is every failure in stories 017–023 `{ error }` in the result, or story 016's `isError` result with a `code` (X-Q1, settles 017-Q6)? → A: `{ error }` in the result for every batch tool, as tools 001–013 return it.
- Q: May a story keep a third script for its named failure rather than fold it into check 2 (X-Q2)? → A: Yes. Principle VI is to be amended so that each story keeps the candidate's two acceptance checks and adds its named tool failure as a third script. Here the cursor reused under another query becomes its own script.
- Q: Which fields does each pack row carry (X-Q14, settles 017-Q1)? → A: Story 008's pack shape, `{ name, displayName, version, sealed }`.
- Q: Is the tool named after story 016's convention (X-Q15)? → A: Yes: `scom_find_management_packs`, as `find` names a paged search. The story's directory and branch keep their names.
- Q: Are the 2026-11-20 probe figures acceptable as recorded only in the spec (020-R2, for all seven specs)? → A: Yes, as recorded; the build re-records them.
- Q: What does a row show when SCOM has no display name (017-Q2)? → A: Leave it absent.
- Q: When a query exactly matches a pack's system or display name, do partial matches still appear (017-Q3)? → A: No, exact matches only.
- Q: How are packs ordered (017-Q4)? → A: Display name (none last), then system name, then ID.
- Q: How are pages served (017-Q5)? → A: From a saved result set, like story 016: the first call captures the matches, and later pages come from that saved set, which expires 5 minutes after the first call. It is held as state within the constitution's 600-second allowance.
- Q: Is the page size fixed at 100 (017-Q7)? → A: No: caller `limit`, default 100, allowed 1–200.

## Dependencies and assumptions

- **Story 008** (proved): its pack mapping, `ManagementPack.Version.ToString()`, an empty display name made null, and `Sealed`, is reused ([008 research R4](../008-workflow-details/research.md#r4-packs)). The code is present in this worktree.
- **Stories 014 and 015** (proved, merged): an installed tool must ship a bundled help entry ([014 FR-008](../014-offline-tool-help/spec.md)), and its root input schema is closed with unknown keys rejected before the handler ([015](../015-reject-unknown-arguments/spec.md)). The code is present.
- Management-pack pages capture a saved result set with a five-minute expiry, as in story 016. The default page size is 100 and the allowed range is 1 to 200. Domain errors use `{ error }`.
- **Unverified assumptions**, carried from the candidate: a restricted role may see fewer packs (I03); display names come in the connection's language, and no non-English connection has been tried; large-catalogue performance is unverified; a pack imported from another console may not reach the SDK's configuration cache promptly.

## Domain handoff

- **Expert's starting reference** — `ManagementGroup.ManagementPacks.GetManagementPacks()`, validated on SCOM 2022 as an administrator (C43 enumeration, C43 by name, Q34). Its rows carry ID, system name, display name and version, which cover every search mode, and `Sealed`, which story 008 already maps. The console's equivalent is Administration → Management Packs. The candidate's [SCOM notes](../../docs/get-management-packs-spec.md#scom-notes-for-performance-and-reliability) settle the call shape, the cost and the matching.
- **Fixture** — the candidate's [suggested lab fixture](../../docs/get-management-packs-spec.md#suggested-lab-fixture): use existing packs on the assigned lab and record the catalogue independently before and after each run. The candidate listed the historical SCOMLAB catalogue. Fast Lab supplies builder proof and SCOM Lab supplies independent reviewer evidence. Both fixtures are read-only. The plan adds the definition to `tests/fixtures/README.md`.
- **Expected result** — The GUID `01c8b236-3bce-9dba-6f1c-c119bcdc2972` selects `System.Library`; the exact system name selects only `Cookdown.Lab.Fixtures`. Compare all fields, including version and sealed state, against the independent catalogue. Both exact queries must exclude additional substring matches. The catalogue must contain more than 100 unique packs, including one with no display name. Blank-query pages contain up to 100 rows and report the recorded total. The last page omits the cursor. Reusing a cursor with another query returns an `error` without `managementPacks`.
- **Likely mistake**:
  - *Empty means not installed.* An empty list means no pack is visible to the server's account. Every read so far ran as an administrator, so a scoped role's view is unknown.
  - *The console name for the system name.* Operators quote the console's display name, while workflow results (story 008) carry the system name. The tool searches both, and returns both.
  - *`VersionId` for the version.* `VersionId` changes on every commit to an unsealed pack while `Version` stays the same. Only `Version` is returned.
  - *A later page is a fresh read.* Pages after the first come from the matches the first call saved, up to five minutes old. A pack imported since then appears only in a fresh query without a cursor.

## User Scenarios & Testing

1. **Lookup** (the candidate's check 1) — Given the recorded catalogue, when the lookup script asks, in one session, for the GUID above, `cookdown.lab.fixtures`, `System Center Core Monitoring`, `Windows Server` and `Cookdown.Lab.NoSuchPack`, then each result's `packs` equal the rows the catalogue predicts under FR-003 and FR-005, field for field and in order, with the predicted `match` and `total`. The miss returns an empty `packs` and `total` 0.
2. **Pages** (the candidate's check 2) — Given a recorded catalogue of more than 100 packs, when the pages script, in one session, asks with a blank query and no `limit` and follows `nextCursor` until a result has none, then every response holds at most 100 rows, the pages together list each recorded pack exactly once in the predicted order, including the packs with no display name, every `total` equals the catalogue size, and only the last page lacks `nextCursor`.
3. **Wrong cursor** (this story's named failure, a third script under the Principle VI amendment) — Given the same catalogue, when the wrong-cursor script, in one session, asks with a blank query and then passes that first page's `nextCursor` with query `Windows Server`, then the second result is the cursor-mismatch `error` in the structured result, not an MCP error, and holds no `managementPacks`.

## Functional Requirements

- **FR-001** — The server exposes `scom_find_management_packs`, titled "Find management packs": read-only, idempotent, not open-world, with structured content. Its description is fixed text with no SCOM text and ends with story 014's help hint. It says that later pages come from the matches the first call saved, which expire five minutes after that call, and that a call without a cursor reads SCOM again. It has a bundled help entry, and story 015's closed schema and unknown-argument rejection apply unchanged.
- **FR-002** — Inputs. None is required, and no other input exists.

  | Input | Rule |
  |---|---|
  | `query` | Trimmed. Omitted, null, empty or whitespace lists every visible pack. Any other text is matched under FR-003 and never sent to SCOM. At most 256 characters after trimming, with no control characters, as story 012's `nameFilter`. |
  | `limit` | Whole number of rows for this response. Omitted or null uses **100**; 1 to 200 overrides it for this call, with or without a cursor. Any other whole number is an `error` that names the range (FR-007). The default and the maximum each have one named definition, used wherever the rule is enforced or described (decision 6). |
  | `cursor` | `nextCursor` from an earlier result for the same query, while its saved result set lasts. Omitted, null, empty or whitespace starts a fresh query: SCOM is read and a new result set saved. |

- **FR-003** — Matching, on the copied values, in code (decisions 3 and 2):
  - a query that parses as a GUID returns the pack with that ID, or none (`match: id`);
  - otherwise, if any pack's system name or display name equals the query, ignoring case (ordinal), only those packs are returned (`match: exact`);
  - otherwise the packs whose system name or display name contains the query, ignoring case (ordinal), are returned (`match: contains`);
  - a blank query returns every pack (`match: all`).

  A pack with no display name never matches on its display name; its system name still matches.
- **FR-004** — The read, from the candidate's SCOM notes: a call without a cursor makes one `Group.ManagementPacks.GetManagementPacks()`, inside the `UseManagementGroup` callback, copying each pack's ID, system name, display name, version and sealed flag in one pass, then matches and sorts the copies and saves the sorted matches as this query's result set. No criteria, no obsolete `ManagementGroup.GetManagementPacks*` member, and no `References`. A call with a cursor reads nothing from SCOM. A throw during the read is the call's `error`, never a short page or a saved set. The saved result set is the only thing this story stores (decision 5): copied values, never SDK objects, per connection, held as state within the constitution's 600-second allowance, with the plan recording stable paging as the need. The catalogue itself is not cached by this story: the SDK's `CacheMode.Configuration` cache serves a warm read.
- **FR-005** — Order and pages:
  - rows sort by display name (ordinal, ignoring case, packs with none last), then system name (ordinal, ignoring case), then ID text (decision 4);
  - a response holds at most `limit` rows (FR-002, decision 6);
  - `cursor` is opaque text naming the saved result set, its normalised query and the position after the last returned row. The next page is the saved rows after that position, served without reading SCOM again, so a pack imported, changed or removed after the first call changes nothing in that traversal. `limit` decides only how many saved rows a call returns;
  - a saved result set and its cursors expire absolutely 5 minutes (300 seconds) after the first call starts, and later pages cannot extend that. The expiry has one named definition. The set belongs to the connection and is dropped on disconnect, reconnect, `ClearCache()` or server restart;
  - `nextCursor` is present only when more saved rows follow the page; `total` counts every match in the saved set, the same on every page.
- **FR-006** — The result holds exactly one of `managementPacks` or `error`. Null members are left out. `managementPacks` is `{ "query", "match", "total", "packs", "nextCursor" }`, where `query` is the normalised query and each row is story 008's pack shape, `{ "name", "displayName", "version", "sealed" }` (decision 1). `displayName` is null, and so left out, when SCOM has none or an empty one, as story 008 handles it; there is no fallback (decision 2). `version` is the four-part `Version.ToString()`, and `sealed` is `ManagementPack.Sealed`, true or false. Names are SCOM text, returned only as data.
- **FR-007** — Failures are `{ "error": "<text>" }` in the result, as tools 001–013 return them, and none is an MCP error except story 015's rejection (decision 8):
  - a `query` that breaks its rule returns an `error` that says what is allowed;
  - a `limit` outside 1 to 200 returns an `error` that names the range;
  - a cursor that does not decode to a saved result set this tool wrote returns an `error` that says to leave it out or pass `nextCursor` unchanged;
  - a cursor whose saved result set has expired or been dropped returns an `error` that says to start a fresh query without a cursor, never a silent first page;
  - a cursor whose query differs from the request's normalised query, ignoring case, returns an `error` that says to start a fresh query without a cursor, as story 016's does;
  - all of these are checked before SCOM is reached;
  - a connection failure or missing SDK returns an `error` as the other tools do.
- **FR-008** — The three scripts are `specs/017-get-management-packs/tests/test-management-packs-lookup.ps1`, `test-management-packs-pages.ps1` and `test-management-packs-wrong-cursor.ps1`. They run through `tests/Invoke-McpTest.ps1` unchanged, decide from structured results only, compute expectations from `tests/fixtures/local/expected-management-packs.json`, and save passing summaries under `specs/017-get-management-packs/tests/results/`.

## Success Criteria

- **SC-001** — The lookup script (scenario 1) exits 0 in one unattended run against the assigned build lab (Fast Lab).
- **SC-002** — The pages script (scenario 2) exits 0 in one unattended run against the assigned build lab (Fast Lab).
- **SC-003** — The wrong-cursor script (scenario 3) exits 0 in one unattended run against the assigned build lab (Fast Lab).
- **SC-004** — The proof records the client version, model and effective identity, and the measured cost of a first (cold) read and a following page in one host process, as the candidate asks. It marks restricted roles, non-English connections, catalogues above the lab's size and changes made from another console as unverified, and also an explicit, out-of-range or fractional `limit` and the saved result set's expiry and its loss on reconnect or `ClearCache()`, which no script exercises.
- **SC-005** — If the build changes code an earlier story uses, such as to share story 008's pack mapping or story 016's saved-set paging, it re-runs every earlier story's scripts with their fixtures brought up, as story 011's SC-005 did. Otherwise the proof says no shared code changed.

## Stop condition

Record the verdict once all three scripts have run. Timebox: one working session. The first blocking condition stops the work: the assigned lab is unreachable, the catalogue has 100 packs or fewer, a check-1 pack is missing, or the catalogue changes between recording and the run.

## Out of scope

- Pack contents: elements, XML, references or dependencies, overrides, knowledge.
- Key token, import time, `FriendlyName`, `VersionId` and pack ID as returned fields.
- Importing, exporting, deleting or comparing packs, and pack health.
- Filtering by vendor, sealed state or version; caller-chosen sort.
- Localised display names; restricted-role proof; data warehouse packs.
- An area cache of the catalogue or a change hook; live refresh of saved pages; a saved result set that outlives its five minutes, a reconnect, `ClearCache()` or a restart.

## Decisions

Owner decisions, answered 2026-11-20 in the clarify batch for stories 017–023 and recorded on 2026-11-21 (see [Clarifications](#clarifications)). Decisions 1 to 6 keep the numbers of the provisional builder decisions they replace: the owner confirmed 2, 3 and 4 and changed 1, 5 and 6.

1. **Row identity** — Owner, 2026-11-20 (X-Q14): each row is story 008's pack shape, `name`, `displayName`, `version` and `sealed`, and no `id`. Twelve lab packs have no display name and would otherwise be indistinguishable. `sealed` comes on the same SDK row, and the row matches the pack that story 008's `scom_get_workflow` returns.
2. **Null display name** — Owner, 2026-11-20 (017-Q2), confirming the provisional pick: `displayName` is null (left out of the row); no fallback to `FriendlyName` or the system name. A display-name test never matches it; system-name matching still applies. It keeps SCOM's value and story 008's handling.
3. **Exact precedence** — Owner, 2026-11-20 (017-Q3), confirming the provisional pick: a GUID query returns that ID or nothing. Otherwise exact system- or display-name matches, ignoring case, replace substring matches; with none, substring matches are returned. Matching runs in code, never in SCOM criteria, because criteria save no time on a `Configuration` connection and need escaping (candidate notes).
4. **Sort key** — Owner, 2026-11-20 (017-Q4), confirming the provisional pick: display name (ordinal ignoring case, nulls last), then system name, then ID. It follows what an operator reads, and system names break every tie because they are unique ignoring case.
5. **Saved result set** — Owner, 2026-11-20 (017-Q5): the first call's sorted matches are saved per connection, as story 016 does, and later pages are served from that set. It is state within the constitution's 600-second allowance, expiring absolutely 5 minutes after the first call starts, and is dropped on disconnect, reconnect, `ClearCache()` or restart. The catalogue itself is not cached: the SDK's `CacheMode.Configuration` cache serves a warm read in under 1 ms (Principle V).
6. **Paging** — Owner, 2026-11-20 (017-Q5 and 017-Q7): caller `limit`, default 100, allowed 1 to 200, each value one named definition. The opaque `cursor`/`nextCursor` names the saved result set, its normalised query and the position in it, not an offset. A cursor for another query, or one that cannot be decoded, has expired or was dropped, is a structured error. `nextCursor` appears only when more saved matches exist, and `total` is always returned.
7. **Named failure** — Owner, 2026-11-20 (X-Q2): the cursor reused under another query is its own third script (scenario 3), and the candidate's two checks stay checks 1 and 2. This rests on the Principle VI amendment (Dependencies).
8. **Errors** — Owner, 2026-11-20 (X-Q1, settling 017-Q6): every failure is `{ error }` in the result, as tools 001–013 return it, not story 016's `isError` result with a `code`.
9. **Tool name** — Owner, 2026-11-20 (X-Q15): `scom_find_management_packs`, titled "Find management packs", since story 016 names a paged search of a collection `find`. The directory and branch keep `get-management-packs`.

Builder decisions (2026-11-20, specification):

- The result names the applied rule as `match`, so a caller can tell an exact hit from a substring list. The lookup and pages scripts assert it.
- Check 1 uses `cookdown.lab.fixtures` and `System Center Core Monitoring` rather than the candidate's examples, because each exact name is also contained in other packs' names, so the checks see exact precedence.
