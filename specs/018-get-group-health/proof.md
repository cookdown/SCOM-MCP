# Verification — 018 · Get group health

## Run it

Find a group GUID in SCOM and pass it as `objectId` to `scom_get_group_health`. The result counts every visible direct member and lists Warning and Error members, worst first. Set `countsOnly: true` for counts without the list, or pass `limit` from 1 to 200 to override the default 25. The group’s own health is available from `scom_get_object`. See the [fixture guide](../../tests/fixtures/README.md#group-health) for recording and rerunning the checks.

## Verification

Prepare the [local fixture](../../tests/fixtures/README.md#group-health) for the [acceptance scenarios](spec.md). Run the retained checks using the configured profile and fixture.

- [test-group-health-counts-only.ps1](tests/test-group-health-counts-only.ps1)
- [test-group-health-members.ps1](tests/test-group-health-members.ps1)
- [test-group-health-not-a-group.ps1](tests/test-group-health-not-a-group.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.

The checks do not cover restricted roles, unknown or unavailable member states, empty groups, groups above 250, malformed limits or connectivity failures.
