# Research — 013 Read one counter's history

**Reader**: the implementer of `scom_get_performance_data` and its fixture recorder, and whoever runs the re-runs of earlier stories. Each item gives the decision, the evidence and what was rejected.
- Items marked **lab check** (L1 to L3) are confirmed during the build, in [quickstart](quickstart.md) step 1. Their outcomes go in [R18](#r18-lab-check-outcomes).
- Scratch scripts and their output stay local. Only the outcomes are recorded here.

**Live evidence**: one read-only probe as account B with the Operations Manager Administrator role on the fixture management group, 2026-11-20 at about 12:30 UTC, through `tools/scom/Invoke-ScomPowerShell.ps1` (Windows PowerShell 5.1 over the SCOM 2022 SDK, assembly 7.0.5000.0). Nothing was written. Times are on an open connection.

| Read | Result | Time |
|---|---|---|
| Retention, `Settings.Refresh()` then `GetDefaultValue(PerformanceDataDaysToKeep)` | 7 days | 185 ms first, 39 ms after |
| SSRS series by ID, `GetMonitoringPerformanceDataById` | `SQL RS Instance` \ `Memory Used By Other Processes (%)`, empty instance, owner `74c4f1e5-…` (`SQL01\SSRS`), rule `3301793a-…` | 60 to 97 ms |
| SSRS rule, `Monitoring.GetRule(id)` | `Microsoft.SQLServer.ReportingServices.Windows.CollectionRule.Instance.MemoryUsageByOtherProcess`. Module `DS` with overrideable `IntervalSeconds` (literal `900`), `TimeoutSeconds` (`300`) and `SyncTime` (empty). No `Frequency`, `Tolerance` or `MaximumSampleSeparation`: **not optimized**. Its other configuration elements are `$Target…$` variables, none of them overrideable | 598 to 719 ms cold, the connection's first configuration read |
| SSRS resultant overrides, `Overrides.GetResultantOverrides(object, rule)` | none: 0 property, 0 configuration | 91 ms |
| SSRS samples, last 24 hours, one read | 96 samples, 0 nulls, median interval 900 s, longest gap 902 s | 56 ms |
| SSRS samples, 7 days in seven 24-hour reads | 671 samples, 0 nulls, at most 96 in a read, median 900 s, longest gap 1,800 s | 186 ms |
| OS series by ID | `Memory` \ `Available MBytes`, owner `f77de687-…` (`Microsoft Windows Server 2022 Datacenter Evaluation`), rule `64305076-…` | 16 ms |
| OS rule | `Microsoft.Windows.Server.10.0.OperatingSystem.MemoryAvailableMBytes.Collection`. Module `PerformanceDS` with overrideable `Frequency` (`600`), `Tolerance` (`10`) and `MaximumSampleSeparation` (`6`), all literal: **optimized**. `ToleranceType` is `Percentage`, a literal element that isn't overrideable | 9 ms warm |
| OS resultant overrides | none | 27 ms |
| OS samples, last 24 hours | 46 samples, 0 nulls, **median interval 3,000 s**, longest gap 3,600 s (= 600 × 6) | 20 ms |
| OS samples, 7 days in seven reads | 364 samples, **3 nulls**, at most 56 in a read, median 600 s, longest gap 3,600 s | 157 ms |
| A sample at `…12:43:22.603`: a read ending at `…12:43:22` (whole second) and one starting there | 0 and 1 | — |
| An unknown series ID | throws (the prototype's C33 names `ObjectNotFoundException`) | — |
| Sample times | `DateTimeKind.Unspecified` | — |

**Offline evidence (same session)**: `PartialMonitoringObject` derives from `EnterpriseManagementObject`, so `GetResultantOverrides(EnterpriseManagementObject, ManagementPackRule)` takes the object story 007 already reads. `ManagementPackRuleResultantOverrideSet.ResultantConfigurationOverrides` is keyed by `ManagementPackOverrideableParameter`, and each `ResultantOverride<T>` has `EffectiveValue`, `EffectiveOverride` and `LocalOverride`.

Prototype evidence used, in `prototype/validated-operations`: C06 `RuleModuleConfiguration` and A10 `RuleShippedParameterValue` (selectors are `$Config/<Name>$` on a top-level element; a `$…$` value is a variable), C07 `ResultantRuleOverrides` (SCOM computes precedence; an item exists only where an override applies), C33 `PerformanceRetentionDays` (the process-wide settings cache) and `PerformanceSeriesById`.

## R1 Shape of the change

**Decision**: a second tool on story 012's `PerformanceTools` class, and a second method on story 012's `IPerformanceOperations` area: `UseManagementGroup(c => c.Performance.GetPerformanceData(request))`.
- **Host**: validation, the default window and the error texts (R2, R12).
- **Adapter**: `PerformanceOperations.GetPerformanceData`, with the reads in a new `PerformanceDataReads.cs` (R3 to R7) and the arithmetic in a new `PerformanceRollup.cs`, which holds no SDK type (R8 to R11).
- **Core**: the result types in `src/Cookdown.Scom.Mcp.Core/Performance/` and `PerformanceDataLimits` (R13). `UnavailablePart` gains the part `collection`.
- **Shared edits**: story 012's tool description gains the pointer (R14), and the harness's `$allowedTools` gains the tool.

**Rejected**: a new `PerformanceDataTools` class and a new operation area. The two tools share the connection area, the SDK reads' home and the not-found text; a second area would duplicate the object read for no caller.

## R2 Inputs and the default window

**Decision**, in the Host, before SCOM:
- `objectId` and `seriesId` are GUIDs, checked in that order. The `objectId` text is story 007's.
- `from` and `to` parse as ISO 8601 with `DateTimeStyles.RoundtripKind` through `DateTimeOffset`. The offset must be zero, written `Z` or `+00:00`. Any other offset, or none, is refused.
- `now` is `DateTime.UtcNow`, read once in the Host and passed to the area, so the default window, the future check, the retention check and `mayStillArrive` use one clock.
- Defaults: both omitted, the last `DefaultWindowHours` (24) ending now; only `from`, `to` is now; only `to`, `from` is 24 hours before it.
- Refused: `from` after `to`; `to` after now. `from` equal to `to` is valid.
- `bucket` matches `auto`, `5m`, `15m`, `1h` or `1d`, ordinal and ignoring case, and is returned in lower case.

**Known edge**: a client whose clock runs ahead of the server's and passes its own "now" as `to` is refused. The error says `to` may not be later than now, and omitting `to` avoids it. Not lab-checked.

**Added (2026-11-21, owner decision 2)**: on the new base, story 015's dispatch filter runs before the handler, and the SDK's argument binder raises an MCP error for missing required arguments or a JSON type that doesn't bind to `string`. FR-004 says no failure is an MCP error, so `PerformanceTools.ValidateWireTypes` checks, after the unknown-key check in `ToolArguments`, that `objectId` and `seriesId` are present JSON strings and that `from`, `to` and `bucket` are strings or null, returning the same structured `{ error }` texts as the Host's own validation; and `ToolArguments`' empty-arguments arm returns the `objectId` error for `{}`. This follows `GroupHealthTools`, `EffectiveMonitoringTools` and `ScomOverviewTools`. Checked offline (quickstart step 2, item 5).

## R3 Object, series and owner

**Decision**:
1. The object: `EntityObjects.GetObject<PartialMonitoringObject>(objectId, new ObjectQueryOptions())`, as story 007 and story 012 read it. `ObjectNotFoundException` gives the object outcome `NoObject`.
2. The series: `OperationalData.GetMonitoringPerformanceDataById(seriesId)`. `ObjectNotFoundException` gives `NoSeries`.
3. The owner: when `series.MonitoringObjectId` isn't `objectId`, the outcome is `WrongOwner` with the owner's ID and its display name, read with the same `GetObject<PartialMonitoringObject>`. If that read fails, the error names the owner's ID alone.

The object is read before the series so an object ID that is wrong gives story 007's error even with a valid series, and an alert ID passed as `objectId` is caught first.

**Evidence**: the probe read both fixture series by ID in 16 to 97 ms. The series row carries its owner's ID and the rule's ID and display name.

**Rejected**: reading the series first and skipping the object read. The object read costs about 80 ms and keeps story 007's not-found behaviour and text.

## R4 Retention and the settings cache

**Decision** (013-Q2, owner):
- `Administration.Settings.Refresh()`, then `GetDefaultValue(PartitioningAndGroomingSettings.PerformanceDataDaysToKeep)`, on every call. The tool keeps no copy of the value.
- **Not readable**: any exception from either call gives `retentionDays` `AssumedRetentionDays` (7) with `retentionSource` `assumed`. The call continues.
- **Over retention**: when `to − from` exceeds the retention in days, the outcome is `OverRetention` and no sample is read (013-Q4).
- **Groomed note**: when `from` is before `now − retention`, `window.note` holds the fixed text in the [contract](contracts/scom_get_performance_data.md#fixed-texts) (013-Q5).
- **The cache**: the SDK's settings cache is process-wide, outlives a dropped connection and is shared by every connection. `Refresh()` reloads it and discards settings staged in this process; this server stages none and runs one identity. The owner accepted this for now. When the server serves more than one management group, the read must become per management group. The plan's Complexity Tracking records it, and the proof states it (spec SC-004).

**Evidence**: 7 days, 39 to 185 ms. The prototype's C33 record names the cache rule and the not-readable outcome.

## R5 Samples and chunks

**Decision**:
- The window is read in consecutive chunks of at most `ReadChunkHours` (24) from `from`. The last chunk is shorter. A 7-day window is seven reads.
- Each chunk asks SCOM from its start cut down to the whole second, to its end cut down to the whole second plus one second, and keeps only samples whose `AsScomUtc(TimeSampled)` falls in the chunk's exact span: half-open `[start, end)` for every chunk but the last, and closed `[start, end]` for the last. So each sample is counted once and the window is inclusive at both ends, as the spec says. This is story 012's freshness rule, extended to chunks.
- `BufferSize` is `MaximumSamplesRead + 1` (story 012's 9,999 + 1). A chunk that keeps more than 9,999 samples stops at 9,999. `truncated` is true and `truncatedChunk` gives that chunk's `from` and `to`; the first such chunk is named, and the remaining chunks are still read. The summary, points and gaps then cover only the samples read. Because the read order isn't assumed, which of a capped chunk's time was read is unknown, so gaps are clipped to the time outside every capped chunk (R11); the time after a capped chunk was read in full, so a stretch running past its end is still listed from that end.
- A sample is a time and a nullable value. Order isn't assumed: samples are sorted by time after reading.
- A failed read is the call's `error`, never an empty result (spec FR-004).

**Evidence**: the probe's seven-chunk reads returned 671 and 364 samples, at most 96 a chunk, in 157 to 186 ms. A sample 0.6 s after a whole second was absent from a read ending at that second and present in one starting there, so the whole-second widening plus the exact filter is needed at both ends.

**Rejected**: one read for the whole window, which the prototype's adapter capped at 7 days and which puts every sample in one 9,999 cap; and `GetValues`, which has no cap (story 012 R6).

## R6 Collection

**Decision**:
1. The rule: `Monitoring.GetRule(series.RuleId)`, through the SDK's configuration cache.
2. Its overrideable parameters: `rule.GetOverrideableParametersByModule()`. The tool looks for parameters named `IntervalSeconds` or `Frequency` (the interval), `MaximumSampleSeparation` and `Tolerance`, in that order across modules, ordinal. The first module holding the interval is the collecting module; the other two are read from the same module.
3. Each pack default is the text of the element its selector names in that module's `Configuration`, when the selector is `$Config/<Name>$` and the element is a single text element. The XML is read with DTD processing prohibited, as the prototype's C06 does.
4. Overrides: `Overrides.GetResultantOverrides(object, rule)`. A parameter is overridden only when `ResultantConfigurationOverrides` holds an entry for it whose `EffectiveOverride` is set. Its value is then `EffectiveValue`. Values are never compared.
5. `toleranceType`: when the module's configuration has a literal `ToleranceType` element, its text is returned. It isn't overrideable, so it is always the pack value. In the lab it is `Percentage`, so a `tolerance` of 10 means 10 %.
6. The result: `intervalSeconds`, `optimized` (true when both `MaximumSampleSeparation` and `Tolerance` were found), `tolerance`, `toleranceType` and `maximumSampleSeparation` when optimized, and `overridden` (true when any of the three was overridden).
7. **Unavailable**: no interval parameter, a value that isn't a literal number (a `$…$` variable, an empty or repeated element), a rule or override read that throws. Each puts a `collection` part in `unavailable` with a fixed reason, or with SCOM's message for an exception, and leaves `collection` out.

**Evidence**: the SSRS rule names its interval `IntervalSeconds` (900), with no optimized parameters; the OS rule names it `Frequency` (600) with `Tolerance` 10 and `MaximumSampleSeparation` 6. Neither has an override on its fixture object. The OS series' longest gap was exactly 600 × 6 seconds. The prototype's C06 found a literal `Frequency` 300, `Tolerance` 5 and `MaximumSampleSeparation` 12 on the Windows processor rule.

**Rejected**: comparing the effective value with the pack default to decide `overridden` (C07: SCOM computes precedence, the client reports the winner); and caching the rule's collection settings per connection, which the constitution allows but the owner's answer for this story ruled out (spec FR-007).

## R7 Lab cost

One object read, one series read, the retention read, one to seven sample reads, one rule read and one override read. On the probe: about 0.3 s warm for a 24-hour call, and about 1 s on the connection's first configuration read, which the rule read pays. A 7-day call adds about 150 ms of sample reads. The proof times the fixture call against the client's tool timeout (spec SC-004).

## R8 Buckets

**Decision**:
- **Standard sizes**: `5m`, `15m`, `1h`, `1d`, aligned to UTC: a bucket starts at a whole multiple of its size since 0001-01-01T00:00Z, so `1d` starts at 00:00 UTC and `1h` on the hour.
- **Count**: the buckets that `[from, to]` touches, `⌊to / size⌋ − ⌊from / size⌋ + 1` in ticks. 24 hours of `1h` from 10:26 is 25 buckets, the first and last partial.
- **`auto`**: the smallest standard size that is at least `AutoFactor` (3) × the reference interval and gives at most `MaximumPoints` (200) buckets. The reference interval is the rule's collection interval when `collection` was read, otherwise the median interval between non-null samples (R9). With no reference interval, the smallest size that gives at most 200.
- **An explicit size** that gives more than 200 is widened to the smallest standard size that fits. `bucket` and `bucketRequested` then differ.
- **No size fits**: a window whose `1d` count exceeds 200 needs a retention above 199 days. It is refused with the fixed text in the contract, after the retention check and before any sample is read. It can't happen at the lab's 7 days.
- **Partial buckets**: the first bucket when `from` isn't on its start, the last when `to` isn't the end of its bucket. The window's last instant belongs to the bucket it falls in, so a `to` exactly on a boundary adds a bucket holding at most that instant; it is listed as partial.

## R9 The `auto` reference interval

**Finding**: the spec's rule, at least 3 × the median interval between samples, works for the SSRS series (900 s → `1h`, about 24 points) but not for an optimized rule. Optimized collection can skip samples within tolerance until the maximum sample separation is reached, so its median interval can exceed its collection interval. On the OS `Available MBytes` series over 24 hours the median was 3,000 s; 3 × 3,000 = 9,000 s, and the smallest standard size above that is `1d`, giving **2 points for a day**. Over 7 days the same series' median was 600 s, giving `1h`. The rule's answer depends on how quiet the counter was.

**Decision** (013-Q7, owner, 2026-11-20): option A. The options were:
- **A (recommended)**: the reference interval is the rule's collection interval when `collection` was read, and the median interval between non-null samples only when it wasn't. OS over 24 hours: 3 × 600 = 1,800 s → `1h`, 25 points. SSRS is unchanged.
- **B**: keep the median, as the spec says, and accept `1d` for quiet optimized counters.
- **C**: keep the median, and also require at least a minimum number of buckets, a new owner value.

The happy path doesn't depend on it: SSRS gives `1h` either way. Development check D4 (quickstart step 4) shows it on the OS series.

## R10 Points, state and summary

**Decision**:
- **Points**: one per bucket holding at least one sample. `n` counts non-null samples; `nulls` is given when above 0. `avg`, `min` and `max` are over non-null samples and left out when `n` is 0.
- **Rounding**: every value (`avg`, `min`, `max`, `mean`, `last`) is rounded to 4 decimal places, away from zero at the midpoint. Rounding is monotonic, so `min ≤ avg ≤ max` holds after rounding even when floating-point error puts a mean of equal values a hair above them. No value is re-scaled.
- **State**: `samplesPresent` with at least one non-null sample; `onlyNullSamples` with samples, all null; `noSamplesInWindow` with none.
- **Summary**: `samples` counts every sample kept, nulls included; `nullSamples` the null ones. `min`, `minAt`, `max`, `maxAt` (the earliest time at which the extreme occurred), `mean`, `last` and `lastAt` (the newest non-null sample) are over non-null samples, left out when there are none. `medianIntervalSeconds` is the median of the intervals between consecutive non-null samples, rounded to whole seconds; with an even count, the lower middle. It is left out with fewer than two non-null samples.
- **The happy path's arithmetic**: `summary.samples` = Σ (`n` + `nulls`), because every kept sample lands in exactly one bucket.

## R11 Gaps

**Decision** (013-Q6, owner): a null sample is a gap, not a sample.
- The stretches are: `from` to the first non-null sample, between consecutive non-null samples, and the last non-null sample to `to`.
- `gaps` lists up to `MaximumGaps` (5) of them, longest first, ties by earlier start, each `{ from, to, seconds }` with `seconds` rounded to whole seconds. A zero-length stretch is never listed. Each stretch is first clipped to the time outside every chunk cut at its cap (R5), so unread time is never reported as a gap; a stretch a capped chunk splits gives a piece on each side, ranked separately.
- With no non-null sample, `gaps` is empty and `state` says why.

## R12 Failures and fixed texts

**Decision**:
- **Before SCOM**, the Host checks `objectId`, `seriesId`, `from`, `to`, the window's order and future end, then `bucket`, with the contract's texts.
- **Outcomes from the area**: `NoObject`, `NoSeries`, `WrongOwner`, `OverRetention`, `NoBucketFits`, or the data. The Host maps each to its contract text. These are results, not exceptions.
- **A failure before the object is read**, such as the connection or a missing SDK, is an `error`, as `scom_get_object` does. A failed series, sample or object read after that is an `error` with SCOM's message.
- **Unavailable**: only `collection`, with the object's ID, as story 012's parts carry it.
- None is an MCP error.

## R13 Limits

**Decision**: Core's new `PerformanceDataLimits` holds the owner's values (013-Q3), each with one named definition:

| Name | Value |
|---|---|
| `DefaultWindowHours` | 24 |
| `MaximumPoints` | 200 |
| `AutoFactor` | 3 |
| `ReadChunkHours` | 24 |
| `MaximumGaps` | 5 |
| `LateDataMinutes` | 15 |
| `AssumedRetentionDays` | 7, used only when retention can't be read |

The bucket set is a Core `PerformanceBucket` list of the four sizes and `auto`. The per-chunk cap reuses story 012's `PerformanceCounterLimits.MaximumSamplesRead` (9,999), the same SDK batch rule, rather than a second definition of it.

## R14 Story 012's description (FR-009)

**Decision** (2026-11-20): story 012's description gains one sentence, just before its closing "Connects on first use.": "Pass a counter's series ID and its object's ID to `scom_get_performance_data` to read its history." Story 012's [tool contract](../012-list-performance-counters/contracts/scom_list_performance_counters.md) changes in the same commit, and its line saying story 013 will add it is replaced. Story 012's proof is a historical record and is left alone.

**Corrected (2026-11-21)**: story 014 replaced story 012's long description with a short selection description and the detail hint ([014 FR-006](../014-offline-tool-help/spec.md)), and the rebase resolved the conflict in `PerformanceTools.cs` to the 014 shape with the pointer kept. The sentence quoted above, and the long text story 012's contract quoted, no longer ship. The shipped description, which story 012's contract now quotes, is exactly:

> Discover collected performance series, owners and recent sample counts for an object or its computer. Pass a series ID and its owner object ID to scom_get_performance_data for its history.

followed by `HelpTools.DetailHint` (" For usage and examples, call scom_get_help with this tool's name."). The pointer is its second sentence, before the hint. Story 012's bundled help entry in `ToolHelp.json` changes with it: its `limitations` no longer says a series' history cannot be retrieved, and its `nextStep` points to `scom_get_performance_data` (FR-009, [014 FR-008](../014-offline-tool-help/spec.md)).

## R15 Fixture and its recorder

**Decision**:
- **The shared record** stays story 012's `expected-performance-counters.json`, made by story 012's recorder. This story reads `objectId`, `ssrsSeriesId`, `operatingSystemId` and `osSeriesId` from it, and changes neither the file's format nor its recorder.
- **This story's record**: a new read-only recorder, `specs/013-get-performance-data/tests/Get-PerformanceDataFixture.ps1`, reads `ssrsSeriesId` from the shared record, reads that series' rule and its resultant overrides on the object from SCOM, as R6 describes but in its own PowerShell, and writes `tests/fixtures/local/expected-performance-data.json`: `{ recordedAt, seriesId, objectId, collection: { intervalSeconds, optimized, overridden } }`. It stops with `FAIL` and writes nothing when the rule has no literal interval or the shared record is missing (lab check L3).
- **The fixture README** gains a "Performance data" section with the format and criteria.

**Evidence**: the probe read `IntervalSeconds` 900, not optimized, no override, for the SSRS rule.

**Rejected**: adding the keys to story 012's recorder, which would change a proved story's script for this story's need; and asserting `collection` against hand-written values, which the fixture rules forbid.

## R16 Re-running earlier stories (SC-005)

**Decision**: the shared edits are story 012's `PerformanceTools` (the description), `IPerformanceOperations` and `PerformanceOperations` (a new method beside the old), `UnavailablePart` (a new part name) and the harness allowlist. So every test script of stories 001 and 003 to 012 runs again with its fixture brought up, then `tests/Test-SaveMcpTestResult.ps1`, in story 012's quickstart order with story 012's own scripts last. This story's own runs come first, because story 006's re-run puts SQL01 into maintenance. A failing re-run, or a fixture that can't be brought up, is a blocking condition.

## R17 Evidence carried from the proposal

The proposal `perf-tool-get-performance-data.md` is deleted with this plan, as story 012's was. The spec and this research hold its domain handoff, fixture, expected result, likely mistakes, behaviour and errors. What they don't already hold:

- **Console**: the Performance view defaults to a 2-hour span, passes UTC bounds, and shows a null as a gap (EV-PERF-07).
- **Prototype**: 685 stored nulls across 409 series in 7 days; `timeAdded` lagged `timeSampled` by up to 632 seconds on SQL01's OS counters; `ScaleFactor` and `ScaleLegend` were `1` and `"1"` on all 675 lab series, so they give no unit.
- **The wishlist's `topN`**: SCOM has no per-process counters on SQL01, and disks and network adapters are separate objects with one instance each. "Who is using the memory" is answered by story 012's `scope: computer` with `nameFilter: memory` (story 012 [R14](../012-list-performance-counters/research.md#the-motivating-case)).
- **Data warehouse**: the natural next source, out of v1. The earlier `cookdown-scom-mcp` server and the SquaredUp connectors read `Perf.vPerfRaw`, `vPerfHourly` and `vPerfDaily` over SQL; hourly and daily rows carry `SampleCount`, `MinValue`, `MaxValue` and `AverageValue` over about 400 days. It stays out because reading it needs the SQL role `OpsMgrReader`, which SCOM roles don't grant; because a SQL connection with integrated security runs as the process account, not the configured identity, which needs an architecture exception; and because the prototype deferred it (2026-11-13; `GetDataWarehouseData` is unverified, lead U20). If added, `source` would say `warehouseHourly` or `warehouseDaily`, never mixed with raw points.
- **Stretch goals**: `compareTo: previous-day` fits 7-day retention for windows of 3 days or less; `previous-week` needs the warehouse. An event overlay belongs to the timeline tool, which keeps performance out (owner, 2026-11-19). Threshold hints would need monitor configuration matched to counter names (C39, C06, C07); `scom_get_alert` already returns an alert's trigger context. The Haiku triage sub-agent's job is mostly what `summary` gives.
- **Alert-relative windows**: the prototype's Q21 used 1 hour before to 15 minutes after an alert's raise time; the client passes `from` and `to` from `scom_get_alert`'s `timeRaised`.

## R18 Lab check outcomes

Use the story 012 recorder to check fresh samples and maintenance state. Use the story 013 recorder to read the collecting rule’s interval and optimization settings. The interval must be a literal number. Follow the [quickstart](quickstart.md) and keep the outputs local.
