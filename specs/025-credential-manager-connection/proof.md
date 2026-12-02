# Verification — 025 · Credential Manager connection

## Verification

Prepare the [local fixture](../../tests/fixtures/README.md#credential-manager-connection) for the [acceptance scenarios](spec.md). Run the retained checks using the configured profile and fixture.

- [test-credman-connection.ps1](tests/test-credman-connection.ps1)
- [test-credman-wrong-password.ps1](tests/test-credman-wrong-password.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.

These checks do not cover live preview-to-confirm identity binding, WinRM network logons, roaming entries, entries from other providers or restricted SCOM roles. The wrong-password check makes failed sign-in attempts.
