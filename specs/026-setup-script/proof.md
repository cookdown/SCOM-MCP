# Verification — 026 · Setup script

## Verification

Prepare the [local fixture](../../tests/fixtures/README.md#setup-script) for the [acceptance scenarios](spec.md). Run the retained checks using the configured profile and fixture.

- [test-setup-broken-sdk.ps1](tests/test-setup-broken-sdk.ps1)
- [test-setup-happy.ps1](tests/test-setup-happy.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.

An unattended setup check cannot confirm that the desktop client loads its registration or that its first interactive call reaches SCOM. Verify that manually under the target Windows user.
