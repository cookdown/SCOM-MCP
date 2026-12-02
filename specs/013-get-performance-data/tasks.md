# Tasks — 013 Read one counter's history

**Spec** [spec.md](spec.md) · **Plan** [plan.md](plan.md) · **Research** [research.md](research.md) · **Contracts** [tool](contracts/scom_get_performance_data.md), [test scripts](contracts/test-scripts.md) · **Quickstart** [quickstart.md](quickstart.md)

**Before implementation:** run `/speckit-align specs/013-get-performance-data`. Use the plan's readiness and ownership record; preparing this task list does not start the build. Re-align after an integration-base change and identify the affected checks to rerun.

**Where to build**: a Windows machine with:
- the SCOM 2022 Operations console, for its SDK (`SCOM_SDK_PATH`) and 64-bit Windows PowerShell 5.1;
- the .NET SDK, PowerShell 7.5 or later, and Claude Code;
- the lab reachable, and account B's profile `test-lab-mcp` in `.claude/`.

The prototype's notes on the calls this story makes are in `prototype/validated-operations` (C06 `RuleModuleConfiguration`, C07 `ResultantRuleOverrides`, C33 `PerformanceRetentionDays`, `PerformanceSeriesById` and `PerformanceSamplesInWindow`), for reference only.

**Prerequisites**:
- The build changes story 012's code (`PerformanceTools`, `IPerformanceOperations`, `PerformanceOperations`), the shared `UnavailablePart` and the harness allowlist, so T008's re-runs apply.
- `tests/fixtures/local/` is git-ignored, and a fresh checkout has none of it. T001 makes the two files this story needs. T008 makes the others.

**Time record**: write the UTC time each task starts and ends, and note lab waiting time. This story's fixture is read-only and has none. The earlier stories' fixtures in T008 do. T009 copies these into the proof.

**Order and parallel work**:
- T001 comes first. It may block the story (lab checks L1 and L3).
- T002 and T006 can run side by side [P], and alongside T001.
- T003 needs T002. T004 needs T003. T005 needs T004.
- T007 needs T001, T005 and T006. T008 needs T007, and T009 needs T008.
- This story's own tasks only read SCOM. The only lab writes are the earlier stories' fixtures in T008, run one at a time, after T007, because story 006's fixture puts SQL01 into maintenance.

## User Story 1 — Read one counter's history

**Independent test**:
- `test-performance-data-happy.ps1` and `test-performance-data-wrong-owner.ps1` each exit 0 in one unattended run (SC-001, SC-002).
- The four development checks give the outcomes quickstart step 4 names (SC-003).
- Every earlier story's scripts pass again (SC-005).

- [X] T001 [US1] Write this story's fixture recorder, run both recorders, and run lab checks L1 to L3 ([research R15](research.md#r15-fixture-and-its-recorder), [quickstart step 1](quickstart.md#step-1-the-fixture-records-read-only-l1-to-l3)). The outputs are the rows of [research R18](research.md#r18-lab-check-outcomes).
  1. **Write `specs/013-get-performance-data/tests/Get-PerformanceDataFixture.ps1`**, modelled on story 012's `Get-PerformanceCountersFixture.ps1`:
     - **Help**: what it records and from where. Say that it only reads SCOM and runs inside `tools/scom/Invoke-ScomPowerShell.ps1`, never from a build or a test script. Its contracts are research R6 and R15 and the [Performance data](../../tests/fixtures/README.md#performance-data) section.
     - **Parameter**: `-ManagementServer`, required.
     - **Input**: read `objectId` and `ssrsSeriesId` from `tests/fixtures/local/expected-performance-counters.json`. A missing file or key is `FAIL`.
     - **Connect** as story 012's recorder does. Make the generic `GetObject<EnterpriseManagementObject>` call through reflection, passing the `ObjectQueryOptions` as its base object (`.psobject.BaseObject`) inside an `[object[]]`; Windows PowerShell 5.1 has no generic-method syntax, and the planning probe needed both.
     - **The series**: `OperationalData.GetMonitoringPerformanceDataById(ssrsSeriesId)`. Its `MonitoringObjectId` must be `objectId`.
     - **The rule**: `Monitoring.GetRule(series.RuleId)`, then `GetOverrideableParametersByModule()`. Find the interval as research R6 says: a parameter named `IntervalSeconds` or `Frequency`; its module is the collecting module; `MaximumSampleSeparation` and `Tolerance` in the same module mean optimized.
     - **Pack values**: parse the module's `Configuration`, wrapped in a root element, with `XmlReaderSettings.DtdProcessing = Prohibit`. Each value is the text of the single top-level element its `$Config/<Name>$` selector names. **L3**: the interval must parse as an integer, invariant culture.
     - **Overrides**: `Overrides.GetResultantOverrides(object, rule)`. A parameter counts as overridden when `ResultantConfigurationOverrides` holds it with `EffectiveOverride` set; its value is then `EffectiveValue`.
     - **The record**: write `tests/fixtures/local/expected-performance-data.json` with `recordedAt` (UTC ending in `Z`), `seriesId`, `objectId` and `collection` (`intervalSeconds`, `optimized`, `overridden`). Print every value it records.
     - **Failures**: a missing input, an owner mismatch or an L3 failure prints `FAIL <reason>`, exits 1 and writes nothing.
  2. **Run both recorders** as quickstart step 1 says: story 012's (L1 and L2), then this one (L3).
  3. **Record L1 to L3** in research R18.
     - If L1 or L3 fails, record `blocked` and ask the owner. These are spec blocking conditions.
     - If L2 fails, end story 006's window, then run story 012's recorder again.

  Commit the script and `research.md`. The JSON files stay local.

- [X] T002 [P] [US1] Add the Core types in `src/Cookdown.Scom.Mcp.Core/Performance/`, as in the [contract's Types table](contracts/scom_get_performance_data.md#types), and change `UnavailablePart`. Then run `dotnet build -c Release`.
  1. **Style**: as story 012's Core types. One file per type; immutable sealed classes with constructor-set get-only properties and XML doc comments; every `?` member a constructor parameter with a `= null` default; times as `DateTime` with `Kind` `Utc`; lists as `IReadOnlyList<T>`. Reuse `ObjectRef`, `PerformanceRuleRef` and `UnavailablePart`.
  2. **`PerformanceDataLimits`**, a `public static class` with `public const int` values: `DefaultWindowHours = 24`, `MaximumPoints = 200`, `AutoFactor = 3`, `ReadChunkHours = 24`, `MaximumGaps = 5`, `LateDataMinutes = 15`, `AssumedRetentionDays = 7`. Each doc comment says it is the owner's value (013-Q3), product policy and the one definition (spec FR-002, plan Limits). `DefaultWindowHours`, `MaximumPoints` and `AssumedRetentionDays` also say that the number is repeated as literal text in the description or a parameter description (plan, Complexity Tracking).
  3. **`PerformanceBucket`**: `public const string` `Auto = "auto"`, `FiveMinutes = "5m"`, `FifteenMinutes = "15m"`, `OneHour = "1h"`, `OneDay = "1d"`, and a read-only ordered list of the four sizes with their `TimeSpan`s, smallest first.
  4. **The other types**: `PerformanceData`, `PerformanceSeriesInfo`, `PerformanceWindow`, `PerformanceSummary`, `PerformancePoint`, `PerformanceGap`, `PerformanceCollection`, `PerformanceSpan`, `PerformanceDataRequest` and `PerformanceDataOutcome`, with the contract's members. Core types carry no `JsonPropertyName`; the host's camelCase policy names them, as story 012's types rely on. The constants for `State` (`samplesPresent`, `onlyNullSamples`, `noSamplesInWindow`), `RetentionSource` (`read`, `assumed`), `Source` (`operationalDatabase`) and `PerformanceDataOutcome.Kind` live on their types.
  5. **`UnavailablePart`** gains `Collection = "collection"`, its doc comment naming `scom_get_performance_data`. Its `ObjectId` doc comment, which today says only `scom_list_performance_counters` sets it, also names `scom_get_performance_data` (for `collection`). Existing callers don't change.
  6. **Build**: 0 warnings.

- [X] T003 [US1] Add `src/Cookdown.Scom.Mcp.Adapter/Operations/Performance/PerformanceRollup.cs`, an `internal static` class with no SDK type ([research R8 to R11](research.md#r8-buckets)). Then run `dotnet build -c Release`.
  1. **Input**: the window (`from`, `to`), the samples as `(DateTime Time, double? Value)` sorted by time, the requested bucket, and the collection interval in seconds when known.
  2. **Bucket choice** (R8, R9):
     - the bucket count of a size is `⌊to.Ticks / size⌋ − ⌊from.Ticks / size⌋ + 1`;
     - the reference interval is the collection interval when known, otherwise the median interval between consecutive non-null samples (the lower middle for an even count), otherwise none (013-Q7);
     - `auto`: the smallest standard size of at least `AutoFactor` × the reference interval whose count is at most `MaximumPoints`; with no reference interval, the smallest whose count fits;
     - an explicit size that doesn't fit is widened to the smallest standard size that does;
     - when even `1d` doesn't fit, return a no-bucket-fits result.
  3. **Points** (R10): one per bucket with at least one sample, `t` the bucket start. `n` counts non-null samples, `nulls` the null ones (null when 0); `avg`, `min`, `max` over non-null samples, null when `n` is 0. `partialBuckets` lists the first bucket when `from` isn't its start and the last when `to` isn't its end.
  4. **Summary** (R10): `samples`, `nullSamples`, and over non-null samples `min`/`minAt` and `max`/`maxAt` (the earliest time of the extreme), `mean`, `last`/`lastAt` (the newest), and `medianIntervalSeconds` rounded to whole seconds; value members null when there are no non-null samples, the median null with fewer than two.
  5. **State**: `samplesPresent`, `onlyNullSamples` or `noSamplesInWindow` (R10).
  6. **Gaps** (R11, 013-Q6): stretches between `from`, each non-null sample in order, and `to`; nulls don't end a gap. Longest first, ties by earlier start, at most `MaximumGaps`, zero-length stretches left out, `seconds` rounded to whole seconds; each stretch first clipped to the time outside every chunk that hit its cap (R5). Empty with no non-null sample.
  7. **Rounding**: one helper, `Math.Round(value, 4, MidpointRounding.AwayFromZero)`, applied to `avg`, `min`, `max`, `mean` and `last`.

- [X] T004 [US1] Add the reads and the area method ([research R3 to R6](research.md#r3-object-series-and-owner), [contract](contracts/scom_get_performance_data.md#adapter)). Then run `dotnet build -c Release`.
  1. **`IPerformanceOperations`** gains `PerformanceDataOutcome GetPerformanceData(PerformanceDataRequest request)`, its doc comment as the contract's Adapter section says.
  2. **`Operations/Performance/PerformanceDataReads.cs`**, an `internal static` class:
     - **`ReadSeries(ManagementGroup, Guid seriesId)`** (R3): `OperationalData.GetMonitoringPerformanceDataById(seriesId)`, returning null on `ObjectNotFoundException`.
     - **`ReadRetention(ManagementGroup)`** (R4): `Administration.Settings.Refresh()`, then `GetDefaultValue(Settings.ManagementGroup.PartitioningAndGroomingSettings.PerformanceDataDaysToKeep)`. Any exception gives `AssumedRetentionDays` with source `assumed`. A comment names the process-wide settings cache and the owner's note that it must become per management group (013-Q2).
     - **`ReadSamples(MonitoringPerformanceData series, DateTime from, DateTime to)`** (R5): consecutive chunks of at most `ReadChunkHours`; for each, `GetValueReader` from the chunk start cut to the whole second to its end cut to the whole second plus one second, `BufferSize` `PerformanceCounterLimits.MaximumSamplesRead + 1`; keep samples whose `AsScomUtc(TimeSampled)` is in `[start, end)`, or `[start, end]` for the last chunk; stop a chunk at `MaximumSamplesRead` kept samples, flag `truncated`, name the first such chunk and keep every such chunk for the gaps; dispose each reader; sort the result by time.
     - **`ReadCollection(ManagementGroup, PartialMonitoringObject, Guid ruleId)`** (R6): `Monitoring.GetRule`, `GetOverrideableParametersByModule()`, the pack values from the module's `Configuration` with DTD processing prohibited, `ToleranceType` when it is a literal element, then `Overrides.GetResultantOverrides(object, rule)` with a winner taken only where `EffectiveOverride` is set. Return the `PerformanceCollection`, or the contract's fixed reason for no interval or a non-literal value. Exceptions propagate to the caller.
  3. **`PerformanceOperations.GetPerformanceData`**, in the contract's order:
     - check its arguments again (GUIDs not empty, a known bucket, `from ≤ to ≤ NowUtc`), throwing `ArgumentException`;
     - the object, `GetObject<PartialMonitoringObject>`; `ObjectNotFoundException` gives `NoObject`;
     - the series, through `PerformanceDataReads.ReadSeries`; null gives `NoSeries`;
     - the owner check; on a mismatch, read the owner's display name with the same object read (null if that fails) and return `WrongOwner`;
     - the retention; a span over it returns `OverRetention` with the span in days and the retention, before any sample is read;
     - no bucket fits: when even `1d` gives more than `MaximumPoints` buckets, return `NoBucketFits`, before any sample is read;
     - the samples; then the collection, catching any exception into an `unavailable` `collection` part with the object's ID and SCOM's message;
     - the rollup (a null from it, not expected after the check above, also returns `NoBucketFits`);
     - `window.note` (the contract's text) when `from < NowUtc − retention`; `mayStillArrive` when `to ≥ NowUtc − LateDataMinutes`;
     - labels: `objectName`, `counterName` and `instanceName` as `string.Empty` when null; the object's display name as `string.Empty` when null, because `ObjectRef(Guid id, string displayName)` takes a non-null name; the rule's display name through `NullIfEmpty` into `PerformanceRuleRef`, as story 012 does; times through `AsScomUtc`.
     - The fixed texts are `internal const string`s on the class.
  4. **Story 012's `PerformanceReads`** is unchanged.

- [X] T005 [US1] Add `scom_get_performance_data` in `src/Cookdown.Scom.Mcp.Host/Tools/PerformanceTools.cs`, change story 012's description, and add the tool to the harness allowlist. Then run `dotnet build -c Release` with no new warnings.
  1. **`PerformanceDataResult`**: `Data` (`data`) and `Error` (`error`), each with `JsonIgnore` when null.
  2. **The method** on `PerformanceTools`: the listing, description and parameter descriptions exactly as the [contract](contracts/scom_get_performance_data.md#listing). A comment above it names the `PerformanceDataLimits` constants the texts repeat.
  3. **Validation** (R2), in this order, with the contract's texts: `objectId`, `seriesId`, `from`, `to` (ISO 8601 through `DateTimeOffset.TryParse` with `DateTimeStyles.RoundtripKind`, offset zero), then read `now = DateTime.UtcNow` once, fill in the default window, refuse `from > to` and `to > now`, then `bucket` (ignoring case, passed on in lower case; omitted is `auto`).
  4. **The outcome**: `_connection.UseManagementGroup(c => c.Performance.GetPerformanceData(request))`, mapping each `Kind` to the contract's error text (`<n>` with one decimal place, invariant culture). Handle a missing SDK and other failures as `ListPerformanceCounters` does.
  5. **Story 012's description** gains, just before its closing "Connects on first use.", the sentence in [research R14](research.md#r14-story-012s-description-fr-009). Change [story 012's tool contract](../012-list-performance-counters/contracts/scom_list_performance_counters.md) to match, replacing its line that says story 013 will add it. Leave story 012's proof as it is.
  6. **The conversation harness**: add `scom_get_performance_data` to `$allowedTools` in `tests/Invoke-McpConversation.ps1`.
  7. **Quickstart step 2's checks**: the numbers in the texts equal the constants; story 012's description has the pointer just before "Connects on first use."; the SDK calls appear only where step 2 says.

- [X] T006 [P] [US1] Write `specs/013-get-performance-data/tests/test-performance-data-happy.ps1` and `test-performance-data-wrong-owner.ps1`, as in the [test-script contract](contracts/test-scripts.md).
  - Model them on story 012's scripts.
  - Both read `tests/fixtures/local/expected-performance-counters.json`; the happy script also reads `expected-performance-data.json` and checks its `seriesId` matches.
  - The happy script records its own start and end times around the harness call for assertion 6.
  - Results go to `specs/013-get-performance-data/tests/results/`.

- [X] T007 [US1] Prove both paths, and run the four development checks ([quickstart steps 3 and 4](quickstart.md#step-3-the-two-checks)).
  1. **The two checks**: run `test-performance-data-wrong-owner.ps1`; run both recorders again; run `test-performance-data-happy.ps1`. Each with `-Profile test-lab-mcp`.
  2. **The development checks**: run quickstart step 4's four prompts, and note each outcome against its table. D4 should give `bucket` `1h` (013-Q7).
  3. **The fixture call's time**: note, from the happy run's summary, the time from the client's tool call to its result.
  4. **Stop conditions** (spec): the fixture series or objects gone, the SSRS rule's configuration unreadable, or the call longer than the client allows. On any of them, record `blocked` and ask the owner.

- [X] T008 [US1] Re-run every earlier story's scripts, bringing up their fixtures first ([quickstart step 5](quickstart.md#step-5-re-run-every-earlier-story-sc-005), spec SC-005, [research R16](research.md#r16-re-running-earlier-stories-sc-005)).
  - Follow story 012's quickstart step 5 table for stories 001 to 009, then story 012's recorder and its two scripts, then this story's two scripts last.
  - Make each story's local file first when it is missing, as `tests/fixtures/lab/README.md`'s Story fixtures table says.
  - Story 001's re-run records the effective identity.
  - End story 006's maintenance windows before story 009's fixture starts, and before story 012's recorder runs.
  - Each passing run overwrites its story's local result.
  - A failing re-run, or a fixture that can't be brought up, is a blocking condition: stop, record which one, and ask the owner.

- [X] T009 [US1] Record the verdict and the overview, in `specs/013-get-performance-data/proof.md` and `docs/013-get-performance-data.md`.
  1. **`proof.md`**, in the shape of story 012's proof: what the operator can now do, setup and how to run it; the verdict, client version and model, build and effective identity; the SDK reads, the process-wide settings cache (013-Q2) and the fixture call's time against the client's tool timeout; lab checks L1 to L3; both tests and the four development checks; each earlier story's re-run with links; the fixture and what is unverified (spec SC-004); the deviation and exceptions from the plan; the secret search and the time record.
  2. **The secret search**: before the proof commit, search the tracked and untracked tree for the profile's `SCOM_PASSWORD` value with `git grep -c -F --untracked`, git-ignored files excluded. Record the hit count, never the value.
  3. **`docs/013-get-performance-data.md`**: terse, as story 012's is.
  4. **The spec and plan**: set the spec's Status to the verdict and date, and the plan's Implementation to Closed once the lab handoff is done.

See the [quickstart](quickstart.md) for the current catalogue, help and argument checks.
