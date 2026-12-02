# Verification — 022 · Execute SCOM action

## Verification

Prepare the [local fixture](../../tests/fixtures/README.md#execute-a-scom-action) for the [acceptance scenarios](spec.md). Run the retained checks using the configured profile and fixture.

- [test-execute-action-object-gone.ps1](tests/test-execute-action-object-gone.ps1)
- [test-execute-action-run.ps1](tests/test-execute-action-run.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.

The SDK read and submit are separate operations. These checks do not establish behaviour for restricted roles, concurrent pack changes, SDK omissions, delayed results or an unknown submission outcome. Local coordination does not extend to separate console or remote processes.
