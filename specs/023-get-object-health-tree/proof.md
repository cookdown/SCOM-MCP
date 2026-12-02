# Verification — 023 · Get object health tree

## Verification

Prepare the [local fixture](../../tests/fixtures/README.md#object-health-tree) for the [acceptance scenarios](spec.md). Run the retained checks using the configured profile and fixture.

- [test-object-health-tree-cut.ps1](tests/test-object-health-tree-cut.ps1)
- [test-object-health-tree-not-found.ps1](tests/test-object-health-tree-not-found.ps1)
- [test-object-health-tree-path.ps1](tests/test-object-health-tree-path.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.

Unverified runtime cases include unavailable trees, separately triggered cuts, duplicate parents, restricted visibility and large estates. Synthetic graph checks do not establish those behaviours on SCOM.
