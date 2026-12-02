# Feature Specification — 013 Read one counter's history

This read-only tool takes the owner and series IDs from story 012.

## Goal

An operator, or the client following up an alert, gives an object's GUID and one of its series IDs. They get back what that counter did over a window, as a summary and at most 200 time buckets, not raw samples.

**Pass**: for the SSRS fixture series, with no window given, one call returns:
- a window covering the last 24 hours, and `state` `samplesPresent`;
- `summary.samples` equal to the sum of every point's `n` plus its nulls;
- at most 200 points, each with min ≤ avg ≤ max.

**Named failure**: SQL01's operating-system series, passed with the SSRS object's ID, returns an `error` naming the series' real owner.

**Fail**: anything else.

## Dependencies and assumptions

- **Story 012**, proved and merged. This story takes its `seriesId` and shares its fixture record, `tests/fixtures/local/expected-performance-counters.json`, written by `specs/012-list-performance-counters/tests/Get-PerformanceCountersFixture.ps1`. It also edits story 012's code and tool description (FR-009), which brings SC-005.
- **Story 007**, proved and merged: the object read (`EntityObjects.GetObject<PartialMonitoringObject>`) and the `AsScomUtc` time rule.
- **Story 014** (added at the 2026-11-21 integration), proved and merged: the short selection description ending with `HelpTools.DetailHint` and the bundled `ToolHelp.json` entry returned by `scom_get_help` (014 FR-006 and FR-008), which FR-001 now follows.
- **Story 015** (added at the 2026-11-21 integration), proved and merged: closed root input schemas and the `unknown_argument` filter in `ToolArguments`, which refuses unknown keys before FR-004's checks run.
- **Unresolved**: none that changes the outcome. The unverified items in SC-004 remain.
- **Unverified going in**, marked unverified in the proof unless the story checks them: see SC-004.

## Clarifications

Seven questions went to the owner over five exchanges. Four (013-Q1 to 013-Q4) would change the proof or a shipped limit, and each carried the outline's recommendation as its default. Q1 to Q3 were answered together, then Q4, Q5 and Q6 one at a time, all in the clarify round (`/speckit-clarify specs/013-get-performance-data`, which names the story directory under [target resolution](../../docs/spec-planning.md#select-the-story-explicitly)). Planning's probe raised Q7, answered on its own.

### Session 2026-11-20 (the owner's answers after the first draft)

- Q: How does the happy path check `collection`? (013-Q1) → A: It does check it. The fixture step records the SSRS rule's interval, optimized flag and override state from SCOM into the shared record, and the happy path asserts `collection` against them (FR-006, scenario 1). The lab probe never read that rule's settings, so the 900 seconds in the proposal is inferred from the cadence until the recorder reads it.
- Q: Is the retention read consistent with "caches belong to one connection"? (013-Q2) → A: Use the SDK's process-wide settings cache as it is now, with no cache of the story's own, and note that it must become per management group later. The retention read calls `Settings.Refresh()` and then `GetDefaultValue(PerformanceDataDaysToKeep)`. The SDK's settings cache is process-wide, so it outlives a dropped connection and is shared by every connection, against the constitution's rule that caches belong to one connection. This server runs one identity and stages no settings, so the refresh discards nothing today. The proof records the cache as SDK-owned and process-wide. **Later**: when the server serves more than one management group, this read must be per management group, and the owner's note says so. No story is queued for it.
- Q: Which values ship? (013-Q3) → A: As proposed: a 24-hour default window; a 200-point cap; buckets `auto`, `5m`, `15m`, `1h` and `1d`, dropping the wishlist's `1m` because no lab counter is collected that often; the `auto` factor of 3 (at least three times the median sample interval); 24-hour read chunks; 5 gaps; a 15-minute late-data margin.

- Q: What happens to a window longer than retention? (013-Q4) → A: "Defaults", so the recommendation holds: it is refused, with the limit stated, as the prototype decided (Q21-1). It is never clipped or silently shortened.
- Q: Where in the result does the "older samples may already be groomed" note go? (013-Q5) → A: `window.note`, a fixed sentence written by this server, present only when the window starts before now − retention and left out otherwise, as story 012's `empty.note` is.
- Q: Do null samples count as samples when working out gaps and the median interval? (013-Q6) → A: No. A null is a gap, as in the console. Gaps run between consecutive non-null samples, and the median interval is over non-null samples. `summary.samples` and each point's `nulls` still count nulls.
- Q: What interval does `auto` multiply by 3? (013-Q7, raised by planning's probe) → A: The rule's collection interval when `collection` was read, and the median interval between non-null samples only when it wasn't. The probe showed the median misleads for an optimized rule: SQL01's `Available MBytes` (collected every 600 s, sent only on a change) had a 24-hour median of 3,000 s, so 3 × the median would pick `1d` and return 2 points for a day; the rule's interval gives `1h`.


## Domain handoff

- **Expert's starting reference** — The Operations console's Performance view chart for one counter on one object. The console passes UTC bounds to the sample reader, shows a null sample as a gap rather than a zero, and defaults to a 2-hour span (prototype console decompile, EV-PERF-07).

  Prototype operations validated against SCOM 2022 (10.22.10118.0) as an administrator, in `prototype/validated-operations`:
  - **C08**: the object, as in story 007. `ObjectNotFoundException` means there is no such object.
  - **C33, the series**: `OperationalData.GetMonitoringPerformanceDataById(seriesId)`. An unknown ID throws `ObjectNotFoundException`. A series whose `MonitoringObjectId` is not `objectId` is refused, so a hosted child's series is never shown as its host's.
  - **C33, retention**: `Administration.Settings.GetDefaultValue(PartitioningAndGroomingSettings.PerformanceDataDaysToKeep)` after `Settings.Refresh()`. It read 7 days in the lab. If the caller lacks rights the read comes back not readable, and the tool assumes 7 and discloses it.
  - **C33, samples**: `MonitoringPerformanceData.GetValueReader(startUtc, endUtc)` on the series already loaded.
    - SCOM drops fractions of a second from the bounds. The adapter asks for whole seconds and filters to the exact window, inclusive at both ends, as story 012's freshness read does.
    - Samples came back oldest first in the lab, but the order is not documented. Null values stay null.
    - A read returns at most 9,999 rows, by the adapter's design.
    - `timeAdded` lagged `timeSampled` by up to 632 seconds on SQL01's OS counters, so the newest samples can still be arriving.
  - **C06 and C07, collection**: `RuleModuleConfiguration` for the series' rule gives the pack defaults. For the Windows Server processor collection rule these were `Frequency` 300, `MaximumSampleSeparation` 12 and `Tolerance` 5, all literal (lab-asserted). `ResultantRuleOverrides` for that rule on the object gives any override in force. A setting counts as overridden only when C07 names a winning override; values are never compared.

  The builder may investigate these calls, and leaner ones, with `tools/scom/Invoke-ScomPowerShell.ps1`, and record a better call in the plan with the evidence.
- **Fixture** — [Performance counters](../../tests/fixtures/README.md#performance-counters), shared with story 012. Read-only, on existing lab content, so the story writes nothing to the lab.
  - **The object and series**: SQL01\SSRS, `74c4f1e5-b78f-f62a-c4c5-86e06d817335` (`objectId` in the record), with `Memory Used By Other Processes (%)`, `2a9b86b4-49ab-48f3-aba4-6c67495fb29c` (`ssrsSeriesId`). It is the counter behind the wishlist's motivating alert. It arrives every 15 minutes, and on 2026-11-19 had 95 samples in 24 hours and no nulls.
  - **The named failure**: SQL01's operating system series `Memory\Available MBytes`, `d853af01-1a17-4301-ad45-bca056456458` (`osSeriesId`), owned by `f77de687-091a-3470-d9b0-858d5f505c23` (`operatingSystemId`).
  - **The records**: story 012's recorder writes both series IDs and both objects, and stops with `FAIL` if either series has no sample in 24 hours or the computer is in maintenance. This story's own read-only recorder writes the SSRS rule's collection settings, read from SCOM, to `expected-performance-data.json` (013-Q1, [Performance data](../../tests/fixtures/README.md#performance-data)). The planning probe read `IntervalSeconds` 900, not optimized, not overridden.
  - **Values drift daily**, so the checks test structure and arithmetic, never numbers.
  - **No maintenance on SQL01 during the runs**: an open window would stop its collection.
- **Expected result** — For the fixture call with no window:
  - `state` `samplesPresent`, and a window of the last 24 hours;
  - `bucket` `1h` and `bucketRequested` `auto`: the median interval is 900 seconds, three times that is 2,700, and `1h` is the smallest standard bucket above it. That gives about 24 points with `n` of about 4;
  - `summary.samples` equal to the sum of `n` plus nulls over the points;
  - `collection` showing the recorded interval, not optimized, not overridden;
  - for the named failure, `{ "error": "Series d853af01-… belongs to object f77de687-… (<its display name>), not 74c4f1e5-…. Call again with that objectId." }`.
- **Likely mistake**:
  - *The host's series with the child's ID.* The model lists with `scope: computer`, then reads the operating system's `Available MBytes` while passing the SSRS object's ID. The tool refuses and names the owner, and the model calls again with that ID. This is the named failure.
  - *A gap means an outage.* On an optimized rule, a stretch without samples up to interval × `MaximumSampleSeparation` (an hour for the Windows processor rule) is consistent with optimized collection: the value may have stayed within the tolerance, which is not proof it stayed constant (amended 2026-11-21 after the review of review). Only longer gaps suggest missing data, and even then the cause belongs to prototype Q28.
  - *The average is a time average.* A bucket's mean is the plain mean of its stored samples. An optimized rule can skip samples within tolerance until the maximum sample separation is reached, so periods of change can contribute more samples to the mean.
  - *No samples means zero.* `noSamplesInWindow` means nothing was stored. A null sample is a gap, not a zero.
  - *Older than retention.* A window starting before now − retention returns nothing from the operational database even when the data warehouse still has it.

## User Scenarios & Testing

1. **Happy path** — Given the fixture, when the happy-path script calls `scom_get_performance_data` once with `objectId` the recorded SSRS object, `seriesId` the recorded `ssrsSeriesId` and no window, then the result has no `error`, and:
   - `series.seriesId` and `series.object.id` are the recorded ones;
   - `state` is `samplesPresent`;
   - `window.to` minus `window.from` is 24 hours, and `window.to` is within a minute of the script's clock;
   - `points` holds at most 200 entries, and every point has `min` ≤ `avg` ≤ `max`;
   - `summary.samples` equals the sum over `points` of `n` plus its `nulls` (zero when absent), with `truncated` false;
   - `collection` matches the recorded settings of the SSRS rule (013-Q1).
2. **Named failure path** — Given the fixture, when the not-found script calls `scom_get_performance_data` with `objectId` the recorded SSRS object and `seriesId` the recorded `osSeriesId`, which belongs to the operating system (the likely mistake), then:
   - the result has an `error` that names the recorded `operatingSystemId`;
   - it holds no `data`;
   - it is not an MCP error.

## Functional Requirements

- **FR-001** — The server exposes `scom_get_performance_data`, titled "Get performance data": read-only, idempotent and not open-world, returning structured content. Its description is a short selection description, fixed text with no SCOM text in it, that says it reads one counter's history for one object and that `objectId` and `seriesId` come from `scom_list_performance_counters`, and ends with `HelpTools.DetailHint` ([contract](contracts/scom_get_performance_data.md#listing)). The detail below is in the tool's bundled help entry in `ToolHelp.json`, with the six fields every entry has (`whenToUse`, `limitations`, `result`, `errorsAndRecovery`, `exampleArguments`, `nextStep`), and `scom_get_help` with this tool's name returns it ([014 FR-006 and FR-008](../014-offline-tool-help/spec.md)). Amended 2026-11-21 by the owner's decision at integration (Decisions); until then the description carried all of the detail. Between them, the description, the parameter descriptions and the help entry say (since 2026-11-21 no number appears in the description or the help entry; 24 and 200 are in the parameter descriptions):
  - it reads one counter's history for one object from SCOM's operational database, given the object ID and series ID from `scom_list_performance_counters`;
  - the window defaults to the last 24 hours and is at most the retention SCOM reports (7 days by default; the old description said so, the help entry now says only that a longer window is refused);
  - the result holds a summary (sample count, min and max with their times, mean, last value), up to 200 time buckets with avg, min, max and sample count, the longest stretches with no samples, and the collecting rule's interval and optimized-collection settings;
  - buckets with no samples are left out, never filled;
  - with optimized collection, a gap shorter than interval × maximum separation is consistent with optimized collection (the value may have moved by less than the tolerance), not proof that it stayed constant (amended 2026-11-21 after the review of review);
  - SCOM stores no units, so the counter name is the only clue;
  - a series that belongs to another object is refused, and the error names its owner;
  - times are UTC.
- **FR-002** — Inputs:

  | Input | Required | Rule |
  |---|---|---|
  | `objectId` | yes | The GUID of the object that owns the series. |
  | `seriesId` | yes | The series ID from `scom_list_performance_counters`. There is no lookup by label (owner, 2026-11-19). |
  | `from`, `to` | no | An ISO 8601 window ending in `Z` or a zero offset. Both omitted: the last 24 hours ending now. Only `from`: `to` is now. Only `to`: `from` is 24 hours before it. The span is at most the retention (013-Q4). |
  | `bucket` | no | `auto`, the default, `5m`, `15m`, `1h` or `1d`. |

  The 24-hour window, the 200-point cap and the bucket set are the owner's values (013-Q3) and product policy, not verified technical limits. Each has one named definition in the owning code, used wherever it is enforced or described (Principle V).
- **FR-003** — The result holds exactly one of `data` or `error`. Null members are left out. `data` holds:
  - `series`: `seriesId`, `object` (`id`, `displayName`), `objectName`, `counterName`, `instanceName` and `rule` (`id`, `displayName`);
  - `source`: `operationalDatabase`;
  - `window`: `from`, `to`, `retentionDays`, `retentionSource` (`read` or `assumed`), and `note` only when the window starts before now − retention (FR-005);
  - `state`: `samplesPresent`, `onlyNullSamples` or `noSamplesInWindow` (FR-005);
  - `summary`: `samples` (every stored sample in the window, nulls included), `nullSamples`, then `min`, `minAt`, `max`, `maxAt`, `mean`, `last`, `lastAt` and `medianIntervalSeconds`, all over the non-null samples, and left out when there are none;
  - `bucket` (the size used) and `bucketRequested`;
  - `points`: `{ "t", "avg", "min", "max", "n" }`, with `nulls` only when above zero, and `t` the bucket start;
  - `partialBuckets`: the starts of edge buckets that cover part of their span;
  - `gaps`: up to 5 of the longest stretches with no sample, longest first, each `{ "from", "to", "seconds" }`, clipped to the time outside any chunk that hit its cap;
  - `collection`: `intervalSeconds`, `optimized`, `overridden`, and `tolerance`, `toleranceType` and `maximumSampleSeparation` when optimized; or an `unavailable` entry with the reason (FR-006);
  - `mayStillArrive` and `truncated`, with `truncatedChunk` (`from`, `to`) naming the first chunk that hit its cap;
  - `unavailable`, only when `collection` couldn't be read.
- **FR-004** — Failures. None is an MCP error. Each says what is allowed or what to do:
  - **Before SCOM is reached**: a malformed GUID, an unknown `bucket`, a `from` or `to` without `Z` or a zero offset, `from` after `to`, or a `to` in the future. The `objectId` text is story 007's.
  - **Missing or wrong-typed arguments**, also before SCOM: `{}` (no arguments), a missing `objectId` or `seriesId`, or an argument whose JSON type is not a string (`from`, `to` and `bucket` may also be null), such as `{ "objectId": 1 }`, return a structured `{ "error" }` with the text for that argument, never the SDK binder's MCP error. Unknown keys are refused first by story 015's filter. Added 2026-11-21 by the owner's decision at integration (Decisions), following `scom_get_group_health`, `scom_get_object_effective_monitoring` and `scom_get_overview` ([contract](contracts/scom_get_performance_data.md#errors)).
  - `No object has ID <id>.`, as in story 007.
  - `No performance series has ID <id>, or it is not visible to this account.`
  - **A wrong owner**: `Series <seriesId> belongs to object <ownerId> (<ownerDisplayName>), not <objectId>. Call again with that objectId.` This is the named failure.
  - **A window over retention**: `The window is <n> days; SCOM keeps <m> days of performance data. Ask for <m> days or less.` (013-Q4).
  - **No bucket fits**: a window longer than 200 daily buckets, possible only with a retention above 199 days, is refused ([contract](contracts/scom_get_performance_data.md#errors)).
  - A failure before the object is read, such as the connection or a missing SDK, returns an `error` as `scom_get_object` does.
  - Once the object and series are read, a failed read of the rule's configuration puts `collection` in `unavailable` with SCOM's message as data, and the rest is still returned. A failed sample read is an `error`, never an empty result.
- **FR-005** — Rules, in order:
  - **Validate first**, without reaching SCOM (FR-004).
  - **Object, then series**: read the object, then the series by ID, then check its owner against `objectId`.
  - **Window**: read the retention (013-Q2). A span over it is refused (013-Q4). A window that starts before now − retention, with a span within it, runs as asked, with `window.note` saying that older samples may already be groomed (013-Q5). If the retention can't be read, 7 days is assumed and `retentionSource` is `assumed`.
  - **Samples**: read in chunks of at most 24 hours, each capped at 9,999 rows, with whole-second bounds and the exact filter. Each chunk keeps a half-open span and the last a closed one, so a sample on a chunk boundary is counted once and the window is inclusive at both ends. `truncated` is set only when a chunk hits its cap, which would need a sample more often than every 9 seconds.
  - **Bucket**:
    - `auto` picks the smallest of `5m`, `15m`, `1h` and `1d` that is at least 3 × the reference interval and gives at most 200 buckets in the window. The reference interval is the rule's collection interval when `collection` was read, otherwise the median interval between non-null samples (013-Q7).
    - An explicit bucket that would give more than 200 is widened to the smallest that fits, and `bucket` and `bucketRequested` differ.
    - Buckets align to UTC, `1d` at 00:00 UTC, and edge buckets are listed in `partialBuckets`.
    - With no reference interval (no `collection`, and fewer than two non-null samples), `auto` picks the smallest bucket that gives at most 200.
  - **Points**: each bucket with at least one sample is a point. `avg` is the plain mean of its non-null samples. A bucket of only nulls has `n: 0` and `nulls`, and no avg, min or max. Empty buckets are left out. Every value is rounded to 4 decimal places the same way, so `min ≤ avg ≤ max` holds after rounding, and is never re-scaled.
  - **State**: `samplesPresent` when at least one non-null sample is in the window, `onlyNullSamples` when there are samples and all are null, `noSamplesInWindow` otherwise. With the last two, `points` holds only null-only buckets (or none) and the summary's value members are left out.
  - **Summary and gaps** are computed over the window's samples, not the buckets. Nulls are not samples for gaps or the median interval (013-Q6); they count only in `summary.samples`, `nullSamples` and each point's `nulls`. `gaps` includes the stretch from the window start to the first sample and from the last sample to the window end. With no non-null sample it is empty. When `truncated` is true, the summary, points and gaps cover only the samples read, and each gap is clipped to the time outside every chunk that hit its cap, whose unread time is unknown.
  - **Late data**: `mayStillArrive` is true when `to` is within 15 minutes of now (013-Q3).
  - **Window bounds**: both ends are inclusive. `from` equal to `to` is a valid window. A `to` within the sample lag of now is allowed and sets `mayStillArrive`.
- **FR-006** — Collection. From the rule's overrideable parameters the tool reads the interval (`IntervalSeconds`, as on the SSRS rule, or `Frequency`, as on the OS rule), and `MaximumSampleSeparation` and `Tolerance` when present; their presence means the rule is optimized. A literal `ToleranceType` in the same module, which isn't overrideable, is returned as `toleranceType`, so a `tolerance` of 10 reads as 10 % when it is `Percentage`. Each value is the C07 effective value when an override wins, otherwise the literal pack default. A value that is not literal (a `$Target…$` variable) or can't be read puts `collection` in `unavailable` with the reason. The happy path asserts it against the recorded settings (013-Q1).
- **FR-007** — What one call reads: the object; the series by ID; the retention; the samples in 1 to 7 chunks; and the rule's configuration and its overrides on the object. It changes nothing. The story caches nothing of its own, and a call has no time limit inside it (default, from story 012's answer on the same question). Class and rule lookups go through the SDK's own configuration cache, as in stories 007, 009 and 012. The retention read uses the SDK's process-wide settings cache, refreshed on each call (013-Q2); it must become per management group when the server serves more than one. With no cache of its own, the story has nowhere to set the cache-dirty flag (story 010, FR-010). Samples are never cached.
- **FR-008** — Names and labels are SCOM data, returned only as values, never in the tool's title or description. The tool reaches SCOM only through `UseManagementGroup` and materialises the result inside the callback. Times are UTC, ending in `Z`, through `AsScomUtc`: sample times come back without a zone and are treated as UTC, as the console does. No unit is derived from the counter name (default, as the prototype decided).
- **FR-009** — This story adds the pointer to `scom_get_performance_data` to story 012's tool description when it ships (owner, 2026-11-20): the fixed text in `PerformanceTools.cs` and in [story 012's tool contract](../012-list-performance-counters/contracts/scom_list_performance_counters.md). Story 012 shows the series ID and says nothing else about where to use it. The edit changes story 012's code, and SC-005 covers it.
- **FR-010** — The two scripts are committed as `specs/013-get-performance-data/tests/test-performance-data-happy.ps1` and `test-performance-data-wrong-owner.ps1`. They run through `tests/Invoke-McpTest.ps1` unchanged, decide from structured results only, and read fixture values from story 012's `tests/fixtures/local/expected-performance-counters.json`. The happy path also reads this story's `expected-performance-data.json`, written by its read-only recorder `Get-PerformanceDataFixture.ps1` ([contract](contracts/test-scripts.md#the-recorder)). A passing run writes its redacted summary under `specs/013-get-performance-data/tests/results/`.

## Success Criteria

- **SC-001** — The happy-path script (scenario 1) exits 0 in one unattended run against the lab.
- **SC-002** — The wrong-owner script (scenario 2) exits 0 in one unattended run against the lab.
- **SC-003** — Development checks, run once each, with results in the proof. They cover behaviour this story introduces that the happy path doesn't reach, and are chosen at planning, as in story 012. The spec recommends:
  - **A window over retention** returns the FR-004 error with the limit stated.
  - **A window with no samples**: a window a few seconds wide, placed between two samples of the 15-minute fixture series, returns `noSamplesInWindow`.
  - **An explicit narrow bucket** on the fixture series (`5m` over 24 hours is 289 buckets, widened to `15m`) returns `bucket` differing from `bucketRequested`.
  - **An optimized rule**: the OS series on its own object returns `collection` with `optimized` true and its `maximumSampleSeparation`, and `bucket` `1h` (013-Q7).
- **SC-004** — The proof identifies the scripts to regenerate results and the development-check outcomes. It states the model, the Claude Code version, the effective identity, the SDK reads chosen and how long the fixture call took against the client's tool timeout. It records the process-wide settings cache (013-Q2). It marks these as unverified:
  - restricted roles;
  - a management server not at UTC+0;
  - grooming at the retention boundary, and whether retention is configured or the default;
  - rule parameter names beyond the Windows CPU rule;
  - instance-scoped overrides, since the lab has only class-context ones;
  - 1-minute counters and the 9,999-row chunk cap;
  - why stored nulls occur;
  - a failing configuration read going into `unavailable`;
  - malformed inputs in the lab; `{}` and a wrong JSON type are checked offline at the 2026-11-21 integration (FR-004);
  - the connection and missing-SDK failures, which story 003's verified result covers.
- **SC-005** — The edit to story 012's description (FR-009) and any shared code the plan changes bring a re-run of every earlier story's scripts, with their fixtures brought up first, as story 012's SC-005 did. The owner prefers the full re-run whenever shared code changes. This full re-run ran on the old base on 2026-11-20 ([proof](proof.md)).
  - **At the 2026-11-21 integration** (owner decision 3, Decisions), the set is the affected one: this story's own checks; story 012's two scripts; stories 014 and 015's retained checks; and the help and catalogue checks for all 20 tools. Unchanged paths reuse their earlier evidence (Principle VI). The 22 local results of stories 001 to 012 stay at their `origin/main` bytes; the new-base evidence is recorded only in this story's proof.

## Stop condition

The verdict (`proved`, `disproved` or `blocked`) is recorded once both scripts, the development checks and the SC-005 re-runs have run. Timebox: one working day. The first blocking condition stops the work for a scope decision. Likely ones:
- the fixture series has no sample in the last 24 hours, so the lab isn't collecting it (the recorder's L1 check);
- the fixture objects or series no longer exist;
- the SSRS rule's configuration can't be read at all, which stops 013-Q1's check and needs a scope decision, not a workaround;
- the call takes longer than the client's tool timeout.

## Out of scope

- More than one series per call, wildcard instances and `topN`.
- Lookup by object, counter or instance label.
- Ranking across objects (prototype Q36).
- Data warehouse history and anything older than the operational retention.
- Alert-relative default windows. The client passes `from` and `to` from `scom_get_alert`'s `timeRaised`.
- Comparisons (`compareTo`), event overlays and threshold hints.
- Deriving a unit from the counter name.
- Diagnosing missing data (prototype Q28).
- Writes, restricted-role identities, and clients other than Claude Code.

## Decisions

- 2026-11-19 (owner, before the outline pass):
  - the window is `from` and `to`, not story 009's `hours`;
  - a series is identified by `seriesId` only;
  - the `collection` block is in v1.
- 2026-11-20 (owner, story 012's clarify round): story 013 adds the pointer to `scom_get_performance_data` to story 012's description (FR-009), which brings SC-005.
- 2026-11-20 (builder, this draft): the outline's "open at the full spec" items are settled as follows.
  - Four were clarification questions with the outline's recommendation as default: 013-Q1 to 013-Q4. The owner answered all four on 2026-11-20 (below).
  - Recorded as decisions with the outline's recommendation: no unit derived from the counter name (FR-008); no cache of the story's own and no time limit in the call (FR-007); the stop condition above.
  - The edge cases (zero samples, one sample, only nulls, the bounds, a `to` near now) are specified in FR-005 from the proposal's behaviour and the builder's reading of it. Two are builder choices: `onlyNullSamples` is its own state, and `summary.samples` counts nulls, with `nullSamples` the part of it that is null, so the happy path's arithmetic is Σ(`n` + `nulls`) = `samples`. The proposal's example leaves that open.
- 2026-11-20 (owner, clarify round):
  - the happy path checks `collection` against settings the fixture step records from SCOM (013-Q1);
  - the retention read uses the SDK's process-wide settings cache for now, with a note that it must become per management group later (013-Q2);
  - the seven shipped values are as proposed (013-Q3);
  - a window longer than retention is refused with the limit stated (013-Q4, the owner's "defaults");
  - the groomed-samples note is `window.note`, a fixed server-written sentence (013-Q5, option A);
  - nulls are gaps, not samples, for `gaps` and the median interval (013-Q6, option A).

  The owner gave Q1 to Q3 together, then Q4, Q5 and Q6 one per message: six questions over four exchanges.
- 2026-11-20 (builder, planning, [research](research.md)):
  - the tool sits on story 012's `PerformanceTools` and `IPerformanceOperations`, beside the list tool (R1);
  - each 24-hour chunk keeps a half-open span, so a boundary sample is counted once (R5);
  - `collection` gains `toleranceType`, which the probe found on the OS rule (R6);
  - every value is rounded the same way, so `min ≤ avg ≤ max` holds after rounding (R10);
  - a window longer than 200 daily buckets is refused (R8), and `truncatedChunk` names a capped chunk (R5);
  - the happy path's `collection` check reads this story's own record, not a change to story 012's recorder (R15);
  - a fourth development check covers an optimized rule;
  - the proposal is deleted, its remaining evidence in R17;
  - 013-Q7 is raised for the owner (R9), and answered: the rule's interval (option A).
