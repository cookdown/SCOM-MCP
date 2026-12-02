# Verification — 027 · Package script

## Verification

Prepare the [local fixture](../../tests/fixtures/README.md#package-script) for the [acceptance scenarios](spec.md). Run the retained checks using the configured profile and fixture.

- [test-package-happy.ps1](tests/test-package-happy.ps1)
- [test-package-sdk-guard.ps1](tests/test-package-sdk-guard.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.

A local packaging run does not verify installation on a second machine. For that check, unpack a fresh ZIP on another Windows machine, point setup at its installed SDK and verify the client can connect.
