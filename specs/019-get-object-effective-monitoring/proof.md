# Story 019 proof — Get object effective monitoring

## Verification

Prepare the [local fixture](../../tests/fixtures/README.md#object-effective-monitoring) for the [acceptance scenarios](spec.md). Run the retained checks using the configured profile and fixture.

- [test-effective-monitoring-list.ps1](tests/test-effective-monitoring-list.ps1)
- [test-effective-monitoring-not-found.ps1](tests/test-effective-monitoring-not-found.ps1)
- [test-effective-monitoring-unestablished.ps1](tests/test-effective-monitoring-unestablished.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.

SCOM permission scope, rule and monitor eligibility, paging and override precedence depend on the independently recorded fixture. See the specification for unsupported workflow and override cases.
