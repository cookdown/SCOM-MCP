# Verification — 020 · Get management group status

## Verification

Prepare the [local fixture](../../tests/fixtures/README.md#management-group-status) for the [acceptance scenarios](spec.md). Run the retained checks using the configured profile and fixture.

- [test-management-group-status-agents-unavailable.ps1](tests/test-management-group-status-agents-unavailable.ps1)
- [test-management-group-status-compare.ps1](tests/test-management-group-status-compare.ps1)
- [test-management-group-status-server-filter.ps1](tests/test-management-group-status-server-filter.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.

The unavailable-agents test has a known fixture blocker. Connection recovery retries a disposed group, and the Release debugger could not assign the substitute fault to the agent class or class-name argument. The compare and server-filter checks exercise different paths.
