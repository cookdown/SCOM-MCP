# Verification — 016 · Find alerts by resolution state

## Verification

Prepare the [local fixture](../../tests/fixtures/016-active-alert-discovery.md) for the [acceptance scenarios](spec.md). Run the retained checks using the configured profile and fixture.

- [test-find-alerts-happy.ps1](tests/test-find-alerts-happy.ps1)
- [test-find-alerts-mismatched-cursor.ps1](tests/test-find-alerts-mismatched-cursor.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.

The saved observation spans a capture interval. Live alert detail can change after capture. These checks cover one changed-filter rejection and selected state pages. They leave other identities, production volumes and spontaneous tool selection open.
