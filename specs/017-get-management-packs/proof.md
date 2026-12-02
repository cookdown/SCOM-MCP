# Verification — 017 · Find management packs

## Verification

Prepare the [local fixture](../../tests/fixtures/README.md#management-pack-catalogue) for the [acceptance scenarios](spec.md). Run the retained checks using the configured profile and fixture.

- [test-management-packs-lookup.ps1](tests/test-management-packs-lookup.ps1)
- [test-management-packs-pages.ps1](tests/test-management-packs-pages.ps1)
- [test-management-packs-wrong-cursor.ps1](tests/test-management-packs-wrong-cursor.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.

The client checks do not cover fractional or out-of-range limits, elapsed cursor expiry, reconnect, restricted roles, non-English connections or external catalogue changes.
