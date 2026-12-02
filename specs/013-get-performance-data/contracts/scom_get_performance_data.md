# Contract: `scom_get_performance_data`

**Reader**: the implementer and the test-script author. Requirements are in the [spec](../spec.md), and the reasons behind each rule are in [research](../research.md). This page fixes the listing, the inputs, the shapes, the texts and the Adapter members.

## Listing

| Field | Value |
|---|---|
| Name | `scom_get_performance_data` |
| Title | `Get performance data` |
| Annotations | `ReadOnly = true`, `Idempotent = true`, `OpenWorld = false`, `UseStructuredContent = true` |

**Description** (fixed text; no SCOM text appears in it). Since the owner's decision of 2026-11-21 ([spec FR-001](../spec.md#functional-requirements), [014 FR-006 and FR-008](../../014-offline-tool-help/spec.md)), the description is a short selection description followed by `HelpTools.DetailHint`, as every installed tool's is. Its shape:
- two sentences: it reads one performance series' history for its owning object, as a summary, time buckets and gaps, and the owner object ID and series ID come from `scom_list_performance_counters`;
- then `HelpTools.DetailHint`: " For usage and examples, call scom_get_help with this tool's name.";
- no number from `PerformanceDataLimits`, so no literal repeats a constant in it;
- `HelpTools.Purpose` strips only a trailing hint, so the hint is last and the catalogue's `purpose` is the selection sentences alone.

The text, as written in `PerformanceTools.cs` at the 2026-11-21 integration (quickstart step 2 checks the two agree; if either changes, both change):

> Read one performance series' history for its owning object as a summary, time buckets and gaps. Pass the owner object ID and series ID that scom_list_performance_counters lists. For usage and examples, call scom_get_help with this tool's name.

**Bundled help entry**: `scom_get_performance_data` in `src/CookdownCommunity.Scom.Mcp.Host/Tools/ToolHelp.json`, the one source for the detail ([014 FR-006](../../014-offline-tool-help/spec.md)), with the six fields: `whenToUse`, `limitations`, `result`, `errorsAndRecovery`, `exampleArguments` (an `objectId` and a `seriesId`, valid against the tool's input schema) and `nextStep`. A missing entry is a release defect ([014 FR-008](../../014-offline-tool-help/spec.md)).

A short gap in optimized collection can include changes within the tolerance. The help entry describes this limitation.

## Inputs

| Input | Type | Parameter description (fixed text) |
|---|---|---|
| `objectId` | string, required | Required. The GUID of the object that owns the series, as scom_list_performance_counters lists it. |
| `seriesId` | string, required | Required. The counter's series ID from scom_list_performance_counters. |
| `from` | string | Optional. The window's start, ISO 8601 UTC with Z or +00:00, for example 2026-11-19T10:00:00Z. Default: 24 hours before to. |
| `to` | string | Optional. The window's end, ISO 8601 UTC with Z or +00:00, no later than now. Default: now. |
| `bucket` | string | Optional. auto, 5m, 15m, 1h or 1d. Default: auto, which picks the bucket from the collection interval. A bucket that would give more than 200 points is widened. |

The `bucket` text follows 013-Q7: `auto` uses the rule's collection interval when it was read, otherwise the interval between samples ([research R9](../research.md#r9-the-auto-reference-interval)).

## Result

Exactly one of `data` or `error` is present, and null members are left out. The fixture call with no window, with values from the 2026-11-20 probe where it read them and illustrative values elsewhere:

```jsonc
{
  "data": {
    "series": {
      "seriesId": "2a9b86b4-49ab-48f3-aba4-6c67495fb29c",
      "object": { "id": "74c4f1e5-b78f-f62a-c4c5-86e06d817335", "displayName": "SQL01\\SSRS" },
      "objectName": "SQL RS Instance",
      "counterName": "Memory Used By Other Processes (%)",
      "instanceName": "",
      "rule": { "id": "3301793a-ff48-250f-d0ee-5079dba124a6",
                "displayName": "MSSQL Reporting Services: Memory consumed by other processes (%)" }
    },
    "source": "operationalDatabase",
    "window": {
      "from": "2026-11-19T12:30:00Z",
      "to": "2026-11-20T12:30:00Z",
      "retentionDays": 7,
      "retentionSource": "read"                       // or "assumed"
      // "note": present only when from is before now − retention
    },
    "state": "samplesPresent",                        // or "onlyNullSamples", "noSamplesInWindow"
    "summary": {
      "samples": 96, "nullSamples": 0,
      "min": 71.1277, "minAt": "…Z", "max": 73.0935, "maxAt": "…Z",
      "mean": 71.96, "last": 72.01, "lastAt": "2026-11-20T12:28:22.687Z",
      "medianIntervalSeconds": 900
    },
    "bucket": "1h",
    "bucketRequested": "auto",
    "points": [
      { "t": "2026-11-19T12:00:00Z", "avg": 71.8, "min": 71.8, "max": 71.8, "n": 1 },
      { "t": "2026-11-19T13:00:00Z", "avg": 71.9, "min": 71.7, "max": 72.1, "n": 4 }
      // … 25 in all; a bucket of only nulls is { "t", "n": 0, "nulls": k }
    ],
    "partialBuckets": ["2026-11-19T12:00:00Z", "2026-11-20T12:00:00Z"],
    "gaps": [ { "from": "…Z", "to": "…Z", "seconds": 902 } ],
    "collection": { "intervalSeconds": 900, "optimized": false, "overridden": false },
    "mayStillArrive": true,
    "truncated": false
    // "truncatedChunk": { "from", "to" } only when truncated
    // when truncated: summary, points and gaps cover only the samples read; gaps leave out capped chunks' time
    // "unavailable": [ { "part": "collection", "objectId", "reason" } ] only when collection couldn't be read
  }
}
```

When `truncated` is true, `summary`, `points` and `gaps` cover only the samples read, and each gap is clipped to the time outside every chunk cut at its cap, since which of that chunk's time was read is unknown; a gap that a capped chunk splits is listed as its pieces on each side ([research R5](../research.md#r5-samples-and-chunks)).

For the OS series on its own object, `collection` is `{ "intervalSeconds": 600, "optimized": true, "tolerance": 10, "toleranceType": "Percentage", "maximumSampleSeparation": 6, "overridden": false }` (probe).

## Errors

Each is `{ "error": "<text>" }`. None is an MCP error. `<id>` is lower-case `D` format.

**Missing and wrong-typed arguments** (owner decision, 2026-11-21,): after story 015's unknown-key check, `ToolArguments` calls `PerformanceTools.ValidateWireTypes`, and its empty-arguments arm handles `{}`, as for `scom_get_group_health`, `scom_get_object_effective_monitoring` and `scom_get_overview`. These return a structured `{ "error" }` before SCOM is reached, never the SDK binder's MCP error:

| When | Text |
|---|---|
| `{}`, or `objectId` missing or not a JSON string (for example `{ "objectId": 1 }`) | the `objectId` malformed text below |
| `seriesId` missing or not a JSON string | the `seriesId` malformed text below |
| `from` or `to` neither a JSON string nor null | the `from` or `to` malformed text below |
| `bucket` neither a JSON string nor null | the `bucket` unknown text below |

An unknown key is still story 015's `unknown_argument` result, naming the accepted keys `[bucket, from, objectId, seriesId, to]`.

| When | Text |
|---|---|
| `objectId` malformed | `objectId must be an object GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e. An alert's source.id is an object ID; the alert's own id is not.` (story 007's) |
| `seriesId` malformed | `seriesId must be a series GUID from scom_list_performance_counters.` |
| `from` or `to` malformed, including any string not in the ISO 8601 form `yyyy-MM-ddTHH:mm[:ss[.f…]]` followed by `Z` or a zero offset such as `+00:00`, in ASCII digits with nothing after it (not even a newline) (a culture-shaped value such as `11/01/2026 01:00:00 GMT` is refused) | `<from or to> must be an ISO 8601 time in UTC ending in Z, for example 2026-11-19T10:00:00Z.` |
| `from` after `to` | `from must not be later than to.` |
| `to` after now | `to must not be later than now. Leave it out to end the window now.` |
| `bucket` unknown | `bucket must be auto, 5m, 15m, 1h or 1d.` |
| No object | `No object has ID <id>.` (story 007's) |
| No series | `No performance series has ID <id>, or it is not visible to this account.` |
| Wrong owner | `Series <seriesId> belongs to object <ownerId> (<ownerDisplayName>), not <objectId>. Call again with that objectId.` When the owner's name can't be read: `Series <seriesId> belongs to object <ownerId>, not <objectId>. Call again with that objectId.` |
| Over retention | `The window is <n> days; SCOM keeps <m> days of performance data. Ask for <m> days or less.` `<n>` has one decimal place, invariant culture; `<m>` is whole. |
| No bucket fits | `The window is <n> days, which touches more than 200 daily buckets. Ask for a window of 199 days or less, or pass to <the window's to> with a from of <the start of the UTC day 199 days before to's day> or later.` The to is named because, when the caller omitted it, the end was the call's now. A closed window touches one daily bucket per UTC day it covers, so an exact 200-day window touches 201. |
| `from` omitted and `to` less than 24 hours after `0001-01-01T00:00:00Z` | `With from omitted, to must be at least 24 hours after 0001-01-01T00:00:00Z. Pass from as well.` The default start would not be representable. |
| Connection, missing SDK, a read that throws | as `scom_get_object` |

`<ownerDisplayName>` is SCOM data placed in an error string, as story 007's errors carry IDs; it is never in the description.

## Fixed texts

| Member | Text |
|---|---|
| `window.note` | `The window starts more than the retention period ago, so SCOM may already have groomed the older samples.` |
| `unavailable` reason, no interval | `The rule has no IntervalSeconds or Frequency parameter, so its collection interval is unknown.` |
| `unavailable` reason, not literal | `The rule's <name> is not a literal number in its management pack, so its collection settings are unknown.` |
| `unavailable` reason, a read threw | SCOM's message, as data |

## Types

In `src/CookdownCommunity.Scom.Mcp.Core/Performance/`. JSON names are camelCase; null members are left out.

| Type | Members |
|---|---|
| `PerformanceData` | `Series`, `Source`, `Window`, `State`, `Summary`, `Bucket`, `BucketRequested`, `Points`, `PartialBuckets`, `Gaps`, `Collection?`, `MayStillArrive`, `Truncated`, `TruncatedChunk?`, `Unavailable?` |
| `PerformanceSeriesInfo` | `SeriesId`, `Object` (`ObjectRef`: `Id`, `DisplayName`), `ObjectName`, `CounterName`, `InstanceName`, `Rule` (story 012's `PerformanceRuleRef`) |
| `PerformanceWindow` | `From`, `To`, `RetentionDays`, `RetentionSource`, `Note?` |
| `PerformanceSummary` | `Samples`, `NullSamples`, `Min?`, `MinAt?`, `Max?`, `MaxAt?`, `Mean?`, `Last?`, `LastAt?`, `MedianIntervalSeconds?` |
| `PerformancePoint` | `T`, `Avg?`, `Min?`, `Max?`, `N`, `Nulls?` |
| `PerformanceGap` | `From`, `To`, `Seconds` |
| `PerformanceCollection` | `IntervalSeconds`, `Optimized`, `Tolerance?`, `ToleranceType?`, `MaximumSampleSeparation?`, `Overridden` |
| `PerformanceSpan` | `From`, `To` (for `TruncatedChunk`) |
| `PerformanceDataOutcome` | `Kind` (`Data`, `NoObject`, `NoSeries`, `WrongOwner`, `OverRetention`, `NoBucketFits`), `Data?`, `OwnerId?`, `OwnerDisplayName?`, `WindowDays?`, `RetentionDays?` |
| `PerformanceDataRequest` | `ObjectId`, `SeriesId`, `From`, `To`, `Bucket`, `NowUtc` |
| `PerformanceBucket` | the constants `Auto`, `FiveMinutes` (`5m`), `FifteenMinutes` (`15m`), `OneHour` (`1h`), `OneDay` (`1d`), and the ordered sizes |
| `PerformanceDataLimits` | [research R13](../research.md#r13-limits) |

`UnavailablePart` gains `Collection = "collection"`.

## Adapter

- `IPerformanceOperations.GetPerformanceData(PerformanceDataRequest request)` returns a `PerformanceDataOutcome`. It checks its arguments again as story 012's method does, then reads in this order: the object, the series, the owner check (and the owner's name on a mismatch), the retention, the window checks (over retention, then no bucket fits, both before any sample is read), the samples in chunks, the rule and its overrides, then the rollup.
- `PerformanceDataReads.cs`: `ReadSeries`, `ReadRetention`, `ReadSamples` (the chunks), `ReadCollection`. The only new SDK calls are here.
- `PerformanceRollup.cs`: buckets, points, summary, gaps and the `auto` choice. No SDK type.
- Story 012's `PerformanceReads` is unchanged.
