# Verification — 024 · Find monitoring inventory

## Rerun the retained checks

Compare the [fixture recorder](tests/Get-InventoryFixture.ps1) with the assigned lab's console role views and save its JSON under `tests/fixtures/local/`. Run the three scripts below with `-Profile` and `-FixturePath` for that verified fixture. Use `-ResultPath` to direct a run's summary to an ignored local path.

1. [WEB01 to disk](tests/test-inventory-web01-disk.ps1) checks both turns and the selected row ID.
2. [Invalid root](tests/test-inventory-invalid-root.ps1) checks the real failed root lookup.
3. [Default server pages](tests/test-inventory-server-pages.ps1) checks the cursor sequence and full visible server set.

## Verification

- [test-inventory-invalid-root.ps1](tests/test-inventory-invalid-root.ps1)
- [test-inventory-server-pages.ps1](tests/test-inventory-server-pages.ps1)
- [test-inventory-web01-disk.ps1](tests/test-inventory-web01-disk.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.

Coverage depends on installed management packs and visible role classes. Non-Linux UNIX, large estates, restricted roles and other pack variants require independent verification.
