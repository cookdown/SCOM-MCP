# Find management packs

Use `scom_find_management_packs` to find installed packs visible to the connected SCOM identity. Supply a pack GUID, system name, display name or name fragment. A GUID searches by identity. Exact name matches take precedence over substrings. Leave the query blank to list visible packs.

Each row gives the system name, display name when supplied by SCOM, four-part version and sealed state. Rows are ordered by display name, then system name and pack ID. Packs without a display name sort last.

The default page holds 100 rows. Set `limit` to an integer from 1 to 200 to choose a different page size. Pass the returned `nextCursor` unchanged with the same query until a result omits it. The first call saves the matching rows for five minutes from the time it starts. Later pages use those saved rows. Omit the cursor to read SCOM again, including after a cursor expires or the tool reports a query mismatch.

An empty result means no matching pack was visible to the connected identity at capture time. The tool uses SCOM's configuration cache for fresh reads, and visibility and refresh behavior beyond the tested environment remain unverified. Call `scom_get_help` with `{"toolName":"scom_find_management_packs"}` for the installed schema and recovery guidance.

[Story specification](../specs/017-get-management-packs/spec.md) · [Rerun instructions](../specs/017-get-management-packs/proof.md)
