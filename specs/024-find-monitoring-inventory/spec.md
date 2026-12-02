# Feature Specification — 024 · Find monitoring inventory

[Implementation plan](plan.md) · [Rerun instructions](proof.md)

**Source** — the project owner's feature brief, `docs/find-monitoring-inventory-spec.md`, for the read-only tool `scom_find_monitoring_inventory`.

## Goal

Starting with only the name WEB01, an operator can pick its C: disk from a role-grouped inventory and see the enabled rules and monitors for that disk, with success measured by agreement with the console role views and the workflow read for the same disk ID.

## Dependencies and assumptions

- The drill-down consumes the existing `scom_get_object_effective_monitoring(objectId, limit?)` contract. It reports effective Enabled by workflow, with counts, a truncation flag and evidence of unresolved settings. The inventory must return an ID that this tool accepts directly. [Story 019 proof](../019-get-object-effective-monitoring/proof.md) · [Shipped tool](../../src/CookdownCommunity.Scom.Mcp.Host/Tools/EffectiveMonitoringTools.cs)
- The new tool follows the installed offline-help and closed argument-schema conventions. [Tool help](../014-offline-tool-help/spec.md) · [Argument validation](../015-reject-unknown-arguments/spec.md)
- The SDK supports class-scoped discovery and relationship reads. C11 observed a SQL computer containing an engine that hosted its databases. Its row limit alone could still fetch an entire subtree. Planning must establish the class mappings, inventory-bearing relationship classes and traversal bounds, including how a cut is reported. Coverage across management-pack versions, restricted roles and large estates remains to be verified.

## Domain handoff

- **Expert's starting reference** — In the SCOM console, find WEB01's Windows computer, then compare its operating system, logical disks, network adapters and IIS Web Site State rows using their computer identity. In the November 21 evaluation, WEB01 showed a Windows Server 2022 operating system, a healthy C: disk and a healthy SCOMLab 0 adapter. The only visible Default Web Site belonged to SCOM01. Those views established selected roles. The existing MCP returned six enabled rules and ten enabled monitors for the selected disk. Refresh both observations for proof.
- **Fixture** — Use a uniquely identifiable WEB01 computer and its visible C: disk for the conversation. Record expected role instances, server-family coverage and the failure input independently. [Shared selection criteria](../../tests/fixtures/README.md#monitoring-inventory-discovery)
- **Expected result** — A server lookup yields a selectable computer ID. Scoping a second call to that ID yields role groups with named instances, stable object IDs, class, health, relationship path and coverage. Selecting one row supplies the ID for a separate effective-workflow read.
- **Likely mistake** — A model can mistake alert sources or performance-counter targets for everything monitored, assign SCOM01's Default Web Site to WEB01, or read workflows on the Windows computer when the operator picked its disk. The inventory path establishes ownership, and the selected object ID determines which overrides apply. An enabled workflow establishes configuration. Inferring that it ran or that a threshold has its pack default requires other evidence.

## User Scenarios & Testing

Retain three short client checks for this one outcome. Judge the structured results and the IDs passed between calls against independently recorded facts. Use the project's unattended reference client and record client version, exact model, effective identity and observation time. [Proof convention](../../.specify/memory/constitution.md#vi-minimal-tests)

1. **Happy path — WEB01 to C:.** Start the conversation with “What are we monitoring on WEB01?” and no GUID. Call the inventory tool with `{"query":"WEB01"}`. Once the exact result establishes a single visible computer, call it again with only `withinObjectId` set to that computer's returned ID. In the first answer, group the returned instances by role and identify coverage. For IIS, compare an explicitly filtered read under the same root with the IIS rows in the unfiltered inventory at equivalent coverage. “Pick the C: disk. Which rules and monitors are enabled for it?” must pass the disk row's ID to the existing workflow tool. Show the enabled rules and monitors separately by name. If the workflow response is truncated, use the existing tool's larger allowed limit to obtain the available rows and disclose any remaining omissions or unknown settings. Compare the selected role rows with the console and the workflow rows with the pre-recorded result for that disk.
2. **Named failure — unresolved inventory root.** Pass a well-formed GUID independently known to identify a visible alert and no monitored object as `withinObjectId`. Require a structured root-lookup error for the supplied ID. Returning a successful empty inventory, falling back to an estate search or continuing with another matched object fails this check.
3. **Second success — the default server population.** With a small explicit page size, omit `type`, `query` and `withinObjectId` and follow every continuation. For a qualified small estate, compare the returned IDs with the visible server computers independently recorded for Windows and Linux/UNIX. Each appears once with its class and platform, including derived server classes. Exclude a same-name agent or role. Check the reported coverage for each family. Where the assigned lab lacks Linux or UNIX coverage, exercise that mapping with representative class/instance data and identify exactly which platform is still unverified live.

## Functional Requirements

| Argument | Operator-visible behavior |
| --- | --- |
| `query?: string` | A literal name. Omitting it lists visible inventory within the chosen scope and type. |
| `match?: "exact" \| "prefix" \| "contains"` | Default `exact`. All three modes are case-insensitive. Partial matching is explicit. Wildcard characters are literal text. |
| `type?: "server" \| "disk" \| "iisSite" \| "database" \| "any"` | Default `server` for an estate search, `any` when `withinObjectId` is supplied. An explicit type takes precedence in either scope. |
| `withinObjectId?: string` | SCOM object GUID. Search descendants of this root, excluding the root itself. Omission selects the connected estate within the caller's visibility. |
| `limit?: integer` | Maximum distinct object rows per page across all roles. Omitting `limit` uses 50. An explicit integer from 1 through 200 inclusive sets the page size for the request. Values outside that range return a validation error. |
| `cursor?: string` | Continue with the returned `nextCursor` and the same criteria. A changed scope, mismatched query or expired cursor returns an error explaining how to restart. |

- **FR-001 — Resolve the right object.** For servers, match the discovered computer's short or fully qualified name. For other objects, match the display name. Exact `WEB01` excludes `WEB010`. Exact matching on a missing name yields zero visible matches. When two domains contain WEB01, show both qualified identities and IDs and let the operator select one. Expand automatically only after uniqueness under the connected identity is established, including paging and search coverage. A prefix of `SQL` includes a computer named `SQL` as well as `SQL01` and excludes `DB01`. A contains search matches the literal fragment anywhere.
- **FR-002 — Search by SCOM class.** The `server` type includes discovered Windows server computers and Linux/UNIX server computers, including applicable derived classes. Report platform and class. Exclude agents, watchers and hosted roles that share a computer's name. `disk` selects logical disks or filesystems, `iisSite` IIS websites, and `database` database instances. `any` includes visible monitored instances from custom and unfamiliar classes. Keep these selectable under their SCOM class name.
- **FR-003 — Establish scope from relationships.** Traverse direct and indirect hosting plus verified containment that places a workload on this root. Apply name and type filters to descendants after establishing reachability, even when an intermediate object has another type. A scoped database search must be able to follow computer → contained SQL engine → hosted database. Keep relationship kinds and intermediate object identities sufficient to reconstruct an evidenced path. Group membership, name similarity, alert source and performance data alone cannot qualify a row.
- **FR-004 — Show what can be selected.** Return the resolved scope, type and match mode. Group scoped rows by role. Each row carries its object ID, display name, class identity, role, stored health and enough path or qualified-name context to distinguish same-name instances. Include healthy, unhealthy and unmonitored objects. Distinguish an observed unmonitored state from unreadable health, reported as unknown. Emit each ID once across roles and pages even when several paths reach it.
- **FR-005 — Explain what was searched.** Report which platform or class families were searched, absent or unreadable. Searches respect the connected SCOM identity. Use stable ordering and return a continuation whenever further captured rows remain. Preserve incomplete coverage across pages. If a branch failed or traversal reached a bound, identify the affected scope and reason even on the last page. Zero visible IIS sites is a valid conclusion only after the relevant search completes for that root. An inaccessible or unresolved root produces a lookup failure.
- **FR-006 — Support the handoff.** Advertise the defaults, supported class mappings, platform coverage, partial-name syntax and selected-object follow-up in installed tool help. Browsing inventory requires no per-row workflow reads. For the chosen instance, pass its returned ID to story 019, consult its effective values, counts, truncation and unresolved settings, and qualify any list whose rows are incomplete.

## Success Criteria

- **SC-001** — In check 1, the returned server, scoped role rows and selected disk agree with the independent role observations. The first answer contains actual instance names, including the C: disk. Any listed IIS site has a verified path to WEB01. The second turn uses the same disk ID without asking the operator for it, and the enabled rule and monitor lists agree with the refreshed reference up to the workflow tool's stated limits.
- **SC-002** — In check 2, the error identifies the failed root lookup and the structured result offers no inventory rows or continuation.
- **SC-003** — In check 3, all pages together equal the recorded visible server ID set, with no duplicate or non-server IDs. The proof distinguishes live Windows, Linux and UNIX observations, representative mapping checks and missing live coverage.
- **Page-size boundary check during development** — With 51 qualifying objects and complete coverage, omitting `limit` returns 50 distinct objects on the first page and the remaining object on continuation. Explicit limits of 1 and 200 are valid. Limits of 0 and 201 return a validation error.
- **Specification coverage** — During development also check duplicate short names and FQDN selection, explicit prefix and contains, a nested contained engine and hosted database, a descendant reachable by two paths and an unreadable branch after paging. Across all pages of a scoped class filter, include a healthy object with no alert and exclude a same-name instance belonging to another server. Exercise expired and mismatched cursors, filtered emptiness and absent packs. Use focused examples or controlled data for cases the live fixture cannot supply. Identify the evidence for each claim when reporting the verdict.

## Stop condition

Timebox the future proof to one agreed working session. Stop at the first missing prerequisite that prevents a named check, such as an unqualified WEB01 or unavailable baseline, and record `blocked`. Record `disproved` for a mismatch against stable evidence. When the three checks agree with their references, record `proved` for the observed coverage and name remaining limits. The spec itself records requirements and historical observations only.

## Out of scope

- Generating per-object workflow inventories for the entire estate, changing overrides, or inferring execution, thresholds or root cause from Enabled.
- Returning alert history, counter catalogues, a health-rollup analysis, or every group and related object that mentions a server.
- Deployment configuration, an installation skill, a new model-guidance tool and internal SDK tracing.

## Decisions

The project owner requested a single server default covering Windows and Linux/UNIX, an initial answer grouped by role and a follow-up driven by the object the operator picks. The brief supplies scoped `any`, exact matching and the WEB01 example. Planning owns the installed class mappings and traversal limits.

**2026-11-21 · Inventory page size.** the project owner chose a shipped default of 50 distinct objects per page and approved the inclusive range of 1–200. This supersedes the proposal in the original brief and the initial specification checklist.
