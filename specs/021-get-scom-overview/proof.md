# Verification — 021 · Get SCOM overview

## Verification

Prepare the [local fixture](../../tests/fixtures/README.md#scom-overview) for the [acceptance scenarios](spec.md). Run the retained checks using the configured profile and fixture.

- [test-scom-overview-counts.ps1](tests/test-scom-overview-counts.ps1)
- [test-scom-overview-lookback.ps1](tests/test-scom-overview-lookback.ps1)
- [test-scom-overview-range.ps1](tests/test-scom-overview-range.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.

An overview reads several sources. Compare each section with its independent fixture observations and account for changes inside the observation window.

## Supplemental input and zero-count checks

From the repository root with the Release host built, set `$profile` to the configured MCP lab profile. These direct calls supplement the three scripted checks.

```powershell
foreach ($hours in 0, 1.5) {
    & ./tests/Invoke-McpStdio.ps1 -Profile $profile -Tool scom_get_overview -Arguments @{ hours = $hours }
}
& ./tests/Invoke-McpStdio.ps1 -Profile $profile -Tool scom_get_overview -Arguments @{ hours = 1 }
```

For both invalid inputs expect a structured `error` naming the allowed integer range of 1 to 168, with no `scomOverview` and no MCP error. For the one-hour call, bracket the request with independent same-identity [fixture reads](../../tests/fixtures/README.md#scom-overview). If both reads establish zero open Critical alerts or zero open alerts raised within the returned window, the corresponding `scomOverview.counts.openError` or `openRaisedSince` must be present as numeric zero and absent from `unavailable`. If neither count qualifies, leave this case unverified.
