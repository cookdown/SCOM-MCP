# Find monitoring inventory

Use `scom_find_monitoring_inventory` to go from a server name to the SCOM IDs of the monitored instances beneath it. Use the ID of the instance you select to read its effective Enabled rules and monitors. [Specification](../specs/024-find-monitoring-inventory/spec.md) · [Rerun instructions](../specs/024-find-monitoring-inventory/proof.md)

1. Call `scom_find_monitoring_inventory({"query":"WEB01"})`. Exact matching is the default. Check `coverage` and follow any `nextCursor` before treating the result as unique. If several computers match, choose by qualified name.
2. Call the same tool with the selected server's row ID as `withinObjectId`. Read the named instances grouped by role. Use `type:"iisSite"`, `"disk"` or `"database"` when you need a specific class family.
3. Pass the chosen row's ID to `scom_get_object_effective_monitoring` as `objectId`. Check the workflow counts, truncation and unresolved settings before reporting the enabled rules and monitors.

Inventory reads under the connected identity. A cursor means another page of captured rows is available. Keep the same search criteria when continuing and check discovery coverage even on the final page. Effective Enabled describes configuration. Thresholds and execution require separate evidence. [Effective monitoring](019-get-object-effective-monitoring.md)
