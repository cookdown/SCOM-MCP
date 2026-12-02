# Tasks — 016 · Find alerts by resolution state

[Specification](spec.md) · [Implementation plan](plan.md) · [Rerun instructions](proof.md)

- [x] T001 [US1] Implement the full state-filtered capture, saved paging, expiry and connection invalidation in src/Cookdown.Scom.Mcp.Adapter/Operations/Alerts/ and src/Cookdown.Scom.Mcp.Core/Alerts/. Register the tool in src/Cookdown.Scom.Mcp.Host/Tools/AlertTools.cs, keep the shipped strict input boundary and add the offline guidance in src/Cookdown.Scom.Mcp.Host/Tools/ToolHelp.json. Check build, schema, help and the bounded captured-value, expiry and invalidation probes.
- [x] T002 [US1] Prove stable active traversal, replay and an exact Closed result with tests/test-find-alerts-happy.ps1, and the rejected changed-filter cursor with tests/test-find-alerts-mismatched-cursor.ps1. Use the independent Fast Lab fixture and store each passing Claude Code/Sonnet medium summary under tests/results/.
- [x] T003 [US1] Record evidence, verdict, effective identity, timing and limitations in proof.md. Write the operator overview at../../docs/016-active-alert-discovery.md, then close and verify the owned fixture alerts and record handback.
