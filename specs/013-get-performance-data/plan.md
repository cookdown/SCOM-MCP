# Implementation Plan — 013 Read one counter's history

See the [specification](spec.md) and [quickstart](quickstart.md) for inputs and verification.

## Approach

A second tool, `scom_get_performance_data`, on story 012's `PerformanceTools` class, calls a second method on story 012's area: `UseManagementGroup(c => c.Performance.GetPerformanceData(request))` ([R1](research.md#r1-shape-of-the-change)).
- **Builds on**: story 007's object read and error text; story 012's area, `PerformanceRuleRef`, its 9,999 sample cap and its whole-second window rule; `ObjectRef`, `UnavailablePart` and `AsScomUtc`.
- **New SDK calls**, all read-only and confirmed by the 2026-11-20 probe ([research](research.md)):
  - C33 `GetMonitoringPerformanceDataById`;
  - C33 `Administration.Settings.Refresh()` and `GetDefaultValue(PerformanceDataDaysToKeep)`;
  - C33 `GetValueReader` per 24-hour chunk;
  - C06 `Monitoring.GetRule` and `GetOverrideableParametersByModule()`, and the module's `Configuration`;
  - C07 `Overrides.GetResultantOverrides(object, rule)`.

The change, layer by layer:

- **Host** (`src/CookdownCommunity.Scom.Mcp.Host/Tools/PerformanceTools.cs`): the new tool and `PerformanceDataResult { Data?, Error? }`.
  - It checks `objectId`, `seriesId`, `from`, `to`, the window and `bucket`, in that order, before SCOM, reads `now` once and fills in the default window ([R2](research.md#r2-inputs-and-the-default-window)).
  - It maps each `PerformanceDataOutcome` to the [contract's](contracts/scom_get_performance_data.md#errors) text, and handles connection failures and a missing SDK as `scom_get_object` does.
  - Story 012’s listing and help direct readers to this tool for history ([R14](research.md#r14-story-012s-description-fr-009)).
- **Test harness** (`tests/Invoke-McpConversation.ps1`): `scom_get_performance_data` joins `$allowedTools`. `tests/Invoke-McpTest.ps1` is unchanged.
- **Adapter** (`src/CookdownCommunity.Scom.Mcp.Adapter/Operations/Performance/`):
  - **`IPerformanceOperations.GetPerformanceData(PerformanceDataRequest)`**, implemented in `PerformanceOperations` in the [contract's](contracts/scom_get_performance_data.md#adapter) order.
  - **`PerformanceDataReads.cs`**, new: the retention, the chunked samples and the collection reads ([R4 to R6](research.md#r4-retention-and-the-settings-cache)).
  - **`PerformanceRollup.cs`**, new, with no SDK type: buckets, `auto`, points, the summary and gaps ([R8 to R11](research.md#r8-buckets)).
- **Core** (`src/CookdownCommunity.Scom.Mcp.Core/Performance/`): the [contract's types](contracts/scom_get_performance_data.md#types), `PerformanceBucket` and `PerformanceDataLimits`. `UnavailablePart` gains `collection`.
- **Fixture** ([R15](research.md#r15-fixture-and-its-recorder)):
  - a "Performance data" section in `tests/fixtures/README.md`, added in this change;
  - the read-only recorder `specs/013-get-performance-data/tests/Get-PerformanceDataFixture.ps1`, written in the build.
- **Contracts of story 012**: its tool contract's description and its line about story 013 change with the description.

**Limits**: Core's `PerformanceDataLimits` holds the owner's values (013-Q3), each one named definition ([R13](research.md#r13-limits)).

| Limit | Value | Where it is used |
|---|---|---|
| `DefaultWindowHours` | 24 hours when `from` or `to` is omitted | the Host, the `from` parameter description (the description too, before 2026-11-21) |
| `MaximumPoints` | 200 points; a larger bucket is chosen | `PerformanceRollup`, the `bucket` parameter description, the no-bucket-fits error (the description too, before 2026-11-21) |
| `AutoFactor` | 3 × the reference interval | `PerformanceRollup` |
| `ReadChunkHours` | 24 hours per sample read | `PerformanceDataReads` |
| `MaximumGaps` | 5 gaps | `PerformanceRollup` |
| `LateDataMinutes` | 15 minutes for `mayStillArrive` | `PerformanceOperations` |
| `AssumedRetentionDays` | 7 days when retention can't be read | `PerformanceDataReads` (the description too, before 2026-11-21) |
| story 012's `MaximumSamplesRead` | 9,999 samples per chunk, with `truncated` | `PerformanceDataReads` |

The window's maximum is SCOM's retention, read per call, not a product limit. No input overrides any of these besides `from`, `to` and `bucket` within their rules.

**Order of work**
1. Write `Get-PerformanceDataFixture.ps1`, run both recorders, and check L1 to L3 (quickstart step 1).
2. The Core types and `UnavailablePart`. Then `PerformanceRollup`, `PerformanceDataReads`, the area method, the tool, story 012's description and contract, and the harness entry. Build, and run step 2's checks.
3. The two test scripts, then the runs (step 3).
4. The four development checks (step 4).
5. The re-runs of every earlier story (step 5, [R16](research.md#r16-re-running-earlier-stories-sc-005)), after this story's own runs.
6. `proof.md`, `docs/013-get-performance-data.md`, the secret search and the time record.

## Live proof

- **Fixture**: [Performance counters](../../tests/fixtures/README.md#performance-counters), story 012's, and [Performance data](../../tests/fixtures/README.md#performance-data), this story's. Read-only lab content on SQL01.
- **Happy path**: `test-performance-data-happy.ps1`, one call on the SSRS series with no window, checking the window, the state, the cap, `min ≤ avg ≤ max`, the sample arithmetic and `collection` ([assertions](contracts/test-scripts.md#happy-path)).
- **Named failure**: `test-performance-data-wrong-owner.ps1`, the OS series with the SSRS object's ID, expecting the error that names the OS object ([assertions](contracts/test-scripts.md#wrong-owner)).
- **Development checks** (spec SC-003): over retention, no samples, a widened bucket, and an optimized rule (which also shows 013-Q7's answer, `1h`). Each runs once by hand (quickstart step 4).
- **Re-runs** (spec SC-005): every earlier story's scripts, because story 012's tool, area and `UnavailablePart` change.
- **Timebox and blockers**: one working day for the story's own work; the re-runs may take longer, as the owner agreed for stories 010 to 012. The blocking conditions are the spec's: no SSRS sample in 24 hours (L1), the fixture gone, the SSRS rule's configuration unreadable (L3), or the call longer than the client allows. A failing re-run, or a fixture that can't be brought up, is one too.
