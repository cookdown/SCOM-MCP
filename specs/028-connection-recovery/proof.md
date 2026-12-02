# Verification — 028 · Connection recovery

## Verification

Prepare the [local fixture](../../tests/fixtures/README.md#connection-recovery) and follow the [quickstart](quickstart.md). Run the retained checks using the configured profile and fixture.

- [test-recovery-disposed-group.ps1](tests/test-recovery-disposed-group.ps1)
- [test-recovery-service-restart.ps1](tests/test-recovery-service-restart.ps1)
- [test-recovery-service-stopped.ps1](tests/test-recovery-service-stopped.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.

Remaining live coverage gaps include a multi-hour idle connection, a network drop, a hung connect or reconnect, a late completion after its deadline, a read in flight across reconnect and failure to read back an uncertain alert update. These checks can stop the lab Data Access service or dispose a live SDK connection; use the dedicated lab and handback steps in the quickstart.


Before invoking the developer adapter or stdio checks in `tests/dev/`, create the parent directory of the requested output file. Use an ignored destination such as `tests/.out/` at the repository root.
