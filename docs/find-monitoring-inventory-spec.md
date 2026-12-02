# Find monitoring inventory

Design brief for [story 024, monitoring inventory](../specs/024-find-monitoring-inventory/spec.md).

An operator asks “What are we monitoring on WEB01?” Starting with that name alone, the assistant should find the server and show the actual monitored instances grouped by role, including healthy disks and IIS sites. When the operator picks “the C: disk,” the assistant should already have its SCOM object ID and be able to show which rules and monitors are enabled for it.

## Tool signature and defaults

| Argument | Meaning |
| --- | --- |
| `query?: string` | Literal name to search for. Omit to list the visible inventory in the chosen scope. |
| `match?: "exact" \| "prefix" \| "contains"` | Defaults to `exact`. Compare names case-insensitively. For servers, match both short names and fully qualified names supplied by or derived from the discovered computer identity. For other instances, match the SCOM display name. |
| `type?: "server" \| "disk" \| "iisSite" \| "database" \| "any"` | Defaults to `server` for an estate search and `any` when `withinObjectId` is supplied. An explicit type takes precedence in either scope. |
| `withinObjectId?: string` | SCOM GUID of the selected inventory root. Return the monitored instances beneath that root. Apply the name and type filters to the descendants, allowing traversal through intermediate objects of other types. |
| `limit?: integer` | Maximum object rows per page across all roles. Proposed default 100, range 1–200, following the management-pack search convention. |
| `cursor?: string` | Continue with the returned `nextCursor` and the same search criteria. Reject expired or mismatched cursors with instructions for starting a fresh search. |

**Server includes Windows and Linux/UNIX.** Return discovered server computer instances from the applicable installed management-pack classes, including their derived classes. A computer, its agent and a role can share a name. Use class identity to select the server and return its actual class and platform. Expose which platform families were searched and whether any family was unavailable. Keep a missing management pack distinguishable from a successful search with zero visible matches.

The other type values are operator-facing filters. `disk` selects logical disk or filesystem instances, `iisSite` selects IIS website instances, and `database` selects database instances. `any` includes visible monitored instances from other classes and custom packs. Keep unfamiliar classes selectable under their SCOM class name. Record the class mappings and platform coverage in installed tool help.

## Search and result behavior

- **Resolve names before expanding.** `{"query":"WEB01"}` uses exact matching. A miss stays empty even if `WEB010` exists. If two domains each contain a server named WEB01, show both qualified identities and IDs for selection. An assistant may expand a single exact match immediately when the result establishes it is unique.
- **Make partial searches deliberate.** For “which servers start with SQL?” use `{"query":"SQL","match":"prefix"}`. Return every visible matching server across pages, including a server literally named SQL if present. Treat wildcard characters as literal query text. The match mode supplies the search behavior.
- **Show how each instance belongs.** Within a selected object, include directly and indirectly hosted instances. Include a workload associated through containment when SCOM relationship evidence specifically places it in that root's inventory. Preserve the relationship kinds and intermediate identities so the path can be explained. For example, a computer can contain a SQL engine that hosts a database. Group membership, a shared name, an alert source or a performance series alone cannot establish that a workload belongs to the server.
- **Keep the result selectable.** Return the resolved scope, type and match mode. Each row has a stable SCOM object ID, display name, class identity, role label, stored health and enough path or qualified-name context to distinguish same-name instances. Include the relationship evidence for scoped rows. Group scoped results by role, count each instance once by ID and include healthy, unhealthy and unmonitored instances. Represent unreadable health as unknown.
- **Explain coverage.** Keep paging and incomplete discovery distinct. Provide stable ordering across pages, a continuation when more rows are available, and an explicit reason for a failed branch, unavailable read or traversal limit. A complete empty IIS-site result means zero visible sites within the selected server. An unreadable branch leaves that conclusion open. A missing or inaccessible root yields a root lookup failure. All reads respect the connected SCOM identity.

## Primary acceptance case — WEB01 to its C: disk

| Operator step | Expected conversation and evidence |
| --- | --- |
| 1. “What are we monitoring on WEB01?” | Starting with no GUID, call `scom_find_monitoring_inventory({"query":"WEB01"})`. Verify the exact computer against the SCOM console. If unique, use the returned server ID in the next call during the same answer. |
| 2. In the same first answer, show the inventory. | Call `scom_find_monitoring_inventory({"withinObjectId":"<returned server ID>"})`. Show named instances under roles such as Operating system, Disks, Network adapters and IIS sites. Compare the IDs, names and states with the console role views for that same server. If the operator specifically asks for IIS sites, `type:"iisSite"` within the same ID must agree with the unfiltered inventory at equivalent coverage. |
| 3. “Pick the C: disk. Which rules and monitors are enabled for it?” | Carry the displayed disk's ID into `scom_get_object_effective_monitoring({"objectId":"<returned disk ID>"})`. Show the enabled rules and enabled monitors separately and disclose any unresolved settings or omitted rows. The operator supplies neither a GUID nor a second server name. Inventory browsing itself does not require an effective-workflow read for every instance. |

In the assigned lab, use the console to identify the server’s operating system, disks, network adapters and visible websites. Record the selected disk’s enabled rules and monitors with the effective-monitoring tool. Refresh both observations for acceptance.

## Additional acceptance checks

1. **Platform coverage.** Use known monitored Windows, Linux and UNIX computer instances. The default estate search includes each and excludes a same-name non-server role. Where the integration lab lacks a platform, use representative class/instance fixtures for that mapping and identify which platform still lacks live verification.
2. **Name behavior.** Exercise the exact WEB01/WEB010 distinction, duplicate short names in different domains, a qualified name that selects one, and explicit prefix and contains searches that return multiple matches.
3. **Scoped inventory.** Check a nested workload with a known relationship path, a healthy object that has no alert, and a same-name instance on another server. Verify the selected root, class filter and object IDs across all pages. A traversed object reachable by two paths appears once.
4. **Partial results.** Force a second page and, separately, an unreadable branch. Following all valid pages returns each visible captured row once. Exhausting the pages still reports the failed branch. A successful empty selection, an unavailable class family and an unresolved root remain distinguishable.

**Planning handoff.** Confirm the platform and workload class mappings against installed packs, choose bounded traversal for hosting and containment, and verify paging on a wide server. The prototype exercised class-scoped name search and hosted descendants separately. Its descendant row limit bounded output but could still fetch an entire subtree. The combined operator flow above is the product acceptance target.
