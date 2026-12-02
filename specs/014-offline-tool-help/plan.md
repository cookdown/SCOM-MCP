# Implementation plan — 014 · Offline tool help

[Specification](spec.md) · [Rerun instructions](proof.md)

## Approach

Use the host's installed MCP tool registrations and protocol schemas for names, read-only flags and inputs. Join to one bundled guidance entry per exact name. Return the same version as the server handshake. Selection descriptions point to named help. Keep the instructions for safe writes discoverable before invocation. The help handler has no SCOM connection dependency. No SDK, Adapter, data query, caching, new defaults, product limits or configuration change is required.

## Live proof

[Fixture criteria](../../tests/fixtures/014-offline-tool-help.md). Publish the Release host from this worktree into a unique local directory outside the checkout. Launch that package with its own working directory under the installed Windows Codex read-only sandbox. Direct sockets from a preflight child using that policy were denied by Windows to both the configured SDK endpoint (TCP 5724) and a public address (TCP 443). Repeat the controls for the published fixture, capture independent MCP discovery/schema and record the executable hash and source revision. The online Claude Code parent uses stdio. This setup requires no changes to shared network settings.

Run exactly two retained unattended Claude Code/Sonnet medium checks. One client requests the catalogue and then details for `scom_list_recent_alerts`. Compare names to independent discovery, verify its example against the input schema, and assert raised-time scope, Closed inclusion and truncation from structured results. A second client requests `scom_nonexistent_tool`. Assert the exact erroneous name, catalogue recovery and absence of other calls. Locally check the other entries against installed contracts and schemas. Stop on the first material SDK or fixture blocker, or with the verdict after both checks.
