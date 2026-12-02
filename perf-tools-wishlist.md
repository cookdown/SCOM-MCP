# Performance Tools Wishlist

The shipped contracts are [counter discovery](specs/012-list-performance-counters/spec.md) and [performance data](specs/013-get-performance-data/spec.md). The ideas below are design background.

A wishlist from the model's side of the MCP: what would make performance data useful when triaging SCOM alerts, and what would get in the way.

## Why we want this

Health history says *when* an object changed state. It can't say *why*. The motivating case was `SQL01\SSRS` repeatedly going Warning on "Memory consumed by other processes". The alert said other processes held 5.78 GB of 8 GB, but nothing in the current tools shows which process, or whether the pressure is steady or spiky.

## Design principles

1. **Summarize, don't dump.** Raw perf data is thousands of rows per counter per day. Bucketed avg/min/max keeps trends, spikes and step changes in a few dozen rows.
2. **Discover, then query.** The model doesn't know counter names. It needs a way to find them rather than guess.
3. **One counter per call.** Small responses, easy to chase a thread. Several calls are cheaper than one giant one.
4. **Say what you did.** Always report truncation, downsampling and the bucket size actually used.
5. **Read-only.** Same as the rest of the server.

---

## Tool 1: `scom_list_performance_counters`

Find out what is collected for an object.

### Input

| Parameter | Required | Notes |
|---|---|---|
| `objectId` | yes | Monitored object GUID, e.g. an alert's `source.id`. |
| `includeHost` | no, default `true` | Also include counters collected on the host computer. Most useful memory/CPU/disk counters live there, not on the app object. |
| `nameFilter` | no | Case-insensitive substring over object, counter and instance names. e.g. `memory`. |
| `limit` | no, default 50, max 200 | |

### Output

```json
{
  "objectId": "74c4f1e5-...",
  "truncated": false,
  "counters": [
    {
      "objectName": "Memory",
      "counterName": "Available MBytes",
      "instanceName": "",
      "sourceObject": "SQL01.scomlab.test",
      "lastSample": "2026-11-19T09:40:00Z",
      "sampleIntervalSeconds": 60
    },
    {
      "objectName": "Process",
      "counterName": "Working Set",
      "instanceName": "sqlservr",
      "sourceObject": "SQL01.scomlab.test",
      "lastSample": "2026-11-19T09:40:00Z",
      "sampleIntervalSeconds": 300
    }
  ]
}
```

### Wishes

- **A `sourceObject` on each row**, so it's clear whether a counter is on the instance or the host.
- **`lastSample`**, so stale or dead collection is obvious. A counter that stopped last week is a finding in itself.
- **`sampleIntervalSeconds`**, so the model can pick a sensible bucket size without guessing.
- **Distinct instances listed.** For per-process counters, list the instance names actually present, not just "Process". If there are 200, cap the list and say so.
- **An empty result with a reason.** "No performance collection rules target this object" beats a bare empty array.

---

## Tool 2: `scom_get_performance_data`

Get one counter's history, bucketed.

### Input

| Parameter | Required | Notes |
|---|---|---|
| `objectId` | yes | Same object as the list call. |
| `objectName` | yes | From the list result, e.g. `Process`. |
| `counterName` | yes | e.g. `Working Set`. |
| `instanceName` | no | Exact name, or a wildcard. Empty for single-instance counters. |
| `since` / `until` | no, default last 24h | ISO 8601. |
| `bucket` | no, default `15m` | `1m`, `5m`, `15m`, `1h`, `1d`. |
| `topN` | no | For multi-instance counters: return only the N instances with the highest max. |

### Output

```json
{
  "counter": "Working Set",
  "objectName": "Process",
  "unit": "bytes",
  "since": "2026-11-18T09:40:00Z",
  "until": "2026-11-19T09:40:00Z",
  "bucket": "15m",
  "truncated": false,
  "series": [
    {
      "instance": "sqlservr",
      "points": [
        { "t": "2026-11-19T00:00:00Z", "avg": 4.1e9, "min": 4.0e9, "max": 4.3e9, "n": 15 }
      ]
    }
  ]
}
```

### Wishes

- **avg, min and max per bucket.** Max is what shows spikes; avg alone hides them.
- **`n` (sample count) per bucket.** Tells the model when a bucket is thin or has a gap.
- **`unit`.** Don't make the model guess bytes vs MB vs percent.
- **Hard cap of about 200 points total**, and a clear `truncated`/`downsampled` flag. If the requested bucket would exceed the cap, widen the bucket and report the one used.
- **`topN` with wildcard instances.** This is the single most useful feature for the motivating case: "show the top 5 processes by working set" answers *who is using the memory* in one call, without guessing a process name.
- **Gaps left as gaps.** Omit empty buckets or mark them null. Don't interpolate; a gap at 23:11 matching a Not monitored transition is exactly the kind of correlation we want to see.
- **Timestamps in UTC**, matching the other tools.

---

## What would distract the model

- **Raw samples.** 5,700 rows for one counter-day bury the signal and burn context.
- **Verbose per-row metadata.** Repeating the full object path, counter ID and management pack on every point.
- **Every counter on the object in one response.** Hundreds of entries, mostly irrelevant.
- **Silent truncation or silent resampling.** The model would draw conclusions from data it doesn't know is incomplete.
- **Interpolated gaps.** Smooth lines that hide outages.
- **Unexplained units or scales.** A value of `0.58` could be GB, a fraction or a percent.
- **Localised or inconsistent number formats and timestamps.**
- **Opaque errors.** "An error occurred" cost a round trip earlier today. Error text that includes the expected schema (as `scom_get_object` did) is very helpful and worth keeping.

## What would help the model

- Discovery first, with a name filter.
- Wildcard instances plus `topN`.
- Min/max alongside avg.
- Sample counts, units and bucket size in every response.
- Explicit truncation flags.
- Short, flat JSON with stable field names.
- Clear "no data" reasons: not collected, collected but no samples in range, object not found.

## Stretch goals

- **Baseline comparison:** `compareTo: "previous-day"` or `"previous-week"` returning the delta, so "is this normal for this time of day?" is a single call.
- **Event overlay:** health state changes and alert raise times for the same window, so the model can line counters up against transitions without a second call.
- **Threshold hints:** if the counter feeds a monitor, include its configured warning/critical thresholds in the response.

---

## A Haiku sub-agent for performance triage

Perf data is the one place where a small, cheap model could do real work before the main model sees anything.

### The idea

A sub-agent running on Haiku takes the alert and runs the discovery and query loop itself:

1. Call `scom_list_performance_counters` with a filter relevant to the alert (memory, CPU, disk, etc.).
2. Call `scom_get_performance_data` for the 3 to 5 most relevant counters.
3. Return a short structured summary to the main session, not the raw series.

### What it should return

```
Object: SQL01\SSRS   Window: 2026-11-18 09:40 to 2026-11-19 09:40 UTC
- Memory\Available MBytes: avg 410, min 90 (23:12), trend flat-low
- Process\Working Set top 3: sqlservr 5.6 GB (steady), ReportingServicesService 0.6 GB, other 0.4 GB
- Notable: min availability coincides with Not monitored gap at 23:11
- Not collected: per-process Private Bytes
- Confidence: high for memory, none for disk (no counters found)
```

### Good fits for Haiku

- Counter discovery and picking from a list by keyword.
- Running a fixed sequence of calls.
- Reducing hundreds of points to min/max/trend/anomaly time.
- Reporting what was *not* found.

### Poor fits (leave to the main model)

- Deciding root cause or recommending fixes.
- Weighing conflicting signals across several objects.
- Anything that needs the wider conversation or the user's intent.

### Guardrails

- Read-only tools only.
- Return facts and observed correlations, not conclusions. "Min coincides with a Not monitored gap" is fine; "SQL Server is the cause" is not.
- Always state which counters were queried, which were missing and which windows were used, so the main model can see what the summary is built on.
- Cap at a handful of tool calls so a vague alert can't turn into a crawl.

---

## Bonus haiku

```
Counters in buckets,
spikes kept, noise left behind;
memory tells the tale.
```
