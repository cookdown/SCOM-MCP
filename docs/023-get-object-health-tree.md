# Get object health tree

Call `scom_get_object_health_tree` with the monitored object's GUID. If you start with an alert, use `alert.source.id`. The tree follows stored Warning and Error monitor paths through aggregate and dependency roll-ups. Each path ends at the deepest unhealthy monitor observed or at a cut. Use `complete`, `cut.reason` and `unavailable` to distinguish a fully read tree from one with gaps. The result shows observed state and does not establish causation.

Omit `limit` to keep up to 25 nodes, including the root. Supply a JSON integer from 1 to 200 to change the bound for the call. Use `scom_get_help` with `{"toolName":"scom_get_object_health_tree"}` for the installed schema and example.

[Rerun instructions](../specs/023-get-object-health-tree/proof.md) · [Specification](../specs/023-get-object-health-tree/spec.md)

The retained checks cover a complete path, a bounded cut and an unknown object. They do not count individual SDK operations.
