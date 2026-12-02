# Offline help fixtures — story 014

**Reader:** the builder planning or rerunning this story's two client checks. The [proof](../../specs/014-offline-tool-help/proof.md) describes the deployment, rerun commands and isolation checks. Lab-specific values belong in ignored `tests/fixtures/local/` files; connection settings stay in local client profiles.

- **Object:** a published MCP host and its bundled help, launched outside the source checkout with the normal installation prerequisites.
- **Criterion:** server-side internet access is unavailable and the configured SCOM endpoint is unreachable. Record how both conditions are established; successful help alone is not proof of isolation. The reference client can retain its own model-service connection.
- **Request:** obtain the installed tool catalogue, then detailed help for `scom_list_recent_alerts`. The failure request names `scom_nonexistent_tool`.
- **Expected result:** the catalogue matches this host's `tools/list`, including help itself; selected help describes the installed input/output contract and its scope. The unknown-name response is an error with a catalogue recovery hint. Neither path invokes another tool or opens a SCOM session.
- **Local record:** deployed build identity, deployment path, isolation evidence, independently obtained catalogue and selected tool schema. No SCOM object or mutable fixture is required. Planning names the isolation mechanism; do not disconnect a shared lab while preparing this fixture.
