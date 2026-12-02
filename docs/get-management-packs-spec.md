# Get Management Packs specification

Design brief for story 017. The [numbered specification](../specs/017-get-management-packs/spec.md) records the shipped behavior and test assertions. The prototype measurements and design alternatives below explain the original choices.

`scom_find_management_packs` takes a search string, `query`, and returns 100 matching packs per page by default (range 1–200). Each pack includes its system name, version, sealed state and display name when available. Use the returned `nextCursor` with the same query to continue the five-minute capture.

- A blank or whitespace-only query lists the packs visible in the connected management group, 100 at a time by default.
- A GUID matches the management pack ID. An exact system name or display name returns the matching packs. Display names can have multiple matches.
- A partial string searches system names and display names. Matching is case-insensitive, with exact name matches taking precedence over substring matches.
- A single match is a one-entry list. No visible match is an empty list.

C43 verified case-insensitive lookup by exact system name and full enumeration under an administrator account on SCOM 2022. The catalogue rows contain pack ID, system name, display name and version, which gives us the fields for all proposed search modes. Verify GUID, exact display-name, partial and blank queries through the MCP tool. Check stable ordering and continuation on a catalogue with over 100 matches. The SDK enumeration fetches the full catalogue even with a capped response, so measure the cost of the initial read and subsequent pages. Restricted-role visibility remains unverified.

## SCOM notes for performance and reliability

"Probe" below means a read-only SDK probe made for this note on 2026-11-20 in SCOMLAB as account B, with the server's default connection settings. It is recorded nowhere else, so treat its figures as unverified until the plan repeats them.

- **Connection mode.** The server connects with default settings, so the SDK uses `CacheMode.Configuration`; the probe read `Configuration` back. The prototype's MCP connection set `CacheMode.None`, so its `None` timings describe a different mode. [Connect code](../src/CookdownCommunity.Scom.Mcp.Adapter/Connection/AuthorisedScomConnection.cs)
- **Call shape.** Make one `Group.ManagementPacks.GetManagementPacks()` call. Inside the `UseManagementGroup` callback, copy each pack's ID, system name, display name and version into plain values, then match, sort and page those. Avoid the obsolete `ManagementGroup.GetManagementPacks*` members. Packs have no `Partial*` type and no lighter read: the list is metadata only, and pack XML loads only when elements are read. Leave `References` alone: a reference to a pack outside the returned set costs a server call, and `ManagementPackReferenceCollection.CopyTo` throws.
- **Measured cost.** A cold configuration-cache read includes SDK initialization. Compare the first full catalogue read and subsequent reads on the same connection. Large catalogues and restricted roles require separate measurement.
- **Match in code, not in criteria.** `ManagementPackCriteria` accepts `Id`, `Name` and `DisplayName` with `=` and `LIKE`, and ignores case. In the probe, `Name LIKE '%x%' OR DisplayName LIKE '%x%'` returned the same packs as an ordinal case-insensitive filter for three fragments, and `Id = '<guid>'` returned one row or none. Criteria save no time on this connection: the SDK applies them to its cached list (decompiled), and each criteria read in the probe took 21–107 ms, against under 1 ms for a warm full read. On `None` they saved little: 77–97 ms against 114–137 ms. Criteria text also needs escaping. `_` and `%` are `LIKE` wildcards (`Name LIKE '%_%'` matched all 138), an unescaped `'` throws `InvalidCriteriaException`, and `Name =` ignores a trailing space. Bracket escaping (`[_]`) parsed, but no lab pack name contains `_`, so it is unproven. Matching the copied values with `StringComparer.OrdinalIgnoreCase` and `Guid.TryParse` keeps caller text out of SCOM.
- **Display names.** SCOM returns display names in the connection’s language. Display names can be missing or duplicated. Match the system name independently and omit an absent display name from the response.
- **Version.** Return the pack’s `System.Version` as text. `VersionId` can change after an unsealed pack is edited even if its declared version stays the same.
- **Ordering and continuation.** Sort each match set by display name (missing last), then system name, then ID. An opaque cursor resumes the saved set with the same normalized query. Changes in the live catalogue do not rearrange its later pages.
- **Caching.** Each fresh query asks the SDK for the catalogue. The server saves the ordered matches as plain values for five minutes from the start of that query. A new query without a cursor reads again.
- **Failure modes.** One whole-catalogue read threw "Collection was modified" while another agent imported packs (ad hoc, cause unknown). Copy the list in one pass, and treat a throw as a failed call, never as a short page. No pack read has timed out in validation. The connection sets no `SendReceiveTimeout` or `InactivityTimeout`. Our other products read the full list and rely on the SDK cache or a static list refreshed by hand; none adds an expiry or a change hook.
- **Visibility.** Every pack read so far ran as an Operations Manager Administrator. Whether a scoped role sees fewer packs is untested (I03), so an empty result means none is visible, not none is installed.

## Acceptance checks

1. Using known visible packs, check a GUID, system name, display name and shared name fragment against an independently recorded catalogue. Check the pack identity and metadata on each result and an empty result for a known miss.
2. On a stable catalogue with over 100 visible packs, submit a blank query and request more. Each response with the default limit contains at most 100 packs. Together the pages cover the catalogue once, including packs with the same display name.

## Suggested lab fixture

Record the visible catalogue on the assigned lab before each run. The [fixture guide](../tests/fixtures/README.md#management-pack-catalogue) lists the exact query inputs, the required null display-name case and the minimum catalogue size for checking a continuation.
