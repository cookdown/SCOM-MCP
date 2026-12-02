# Contract: `scom_list_performance_counters`

**Reader**: the implementer and the test-script author. Requirements are in the [spec](../spec.md), and the reasons behind each rule are in [research](../research.md). This page fixes the listing, the inputs, the shapes, the texts and the Adapter members.

## Listing

| Field | Value |
|---|---|
| Name | `scom_list_performance_counters` |
| Title | `List performance counters` |
| Annotations | `ReadOnly = true`, `Idempotent = true`, `OpenWorld = false`, `UseStructuredContent = true` |

**Description** (fixed text; no SCOM text appears in it). This is the selection description as shipped in `PerformanceTools.cs` since story 014 shortened it ([014 FR-006](../../014-offline-tool-help/spec.md)), followed by `HelpTools.DetailHint`:

> Discover collected performance series, owners and recent sample counts for an object or its computer. Pass a series ID and its owner object ID to scom_get_performance_data for its history. For usage and examples, call scom_get_help with this tool's name.

The last sentence is `HelpTools.DetailHint`, which the code appends; the detail the description once carried (scopes, the 24-hour freshness, the limits, `unavailable`) is in the tool's bundled help entry in `src/CookdownCommunity.Scom.Mcp.Host/Tools/ToolHelp.json`, the one source for it ([014 FR-006](../../014-offline-tool-help/spec.md)). The help entry's `limitations` and `nextStep` also point to `scom_get_performance_data` for a series' history (story 013, 2026-11-21 integration).

It names one other tool, `scom_get_performance_data`, which story 013 added ([story 013 research R14](../../013-get-performance-data/research.md#r14-story-012s-description-fr-009)). Corrected 2026-11-21 (story 013's integration): this contract quoted the pre-014 long description, which no longer matched the shipped code.

## Inputs

| Input | Type | Parameter description (fixed text) |
|---|---|---|
| `objectId` | string, required | Required. The monitored object's GUID, for example an alert's source.id. The alert's own id is not an object ID. |
| `scope` | string | Optional. object (this object alone) or computer (its computer and every object on it). Default: object. |
| `nameFilter` | string | Optional. Keeps the counters whose object, counter or instance name contains this text, ignoring case, for example memory. 1 to 256 characters. |
| `limit` | integer | Optional. The most counters to return, 1 to 200. Default: 50. |

- `scope` is matched ignoring case, and the result gives it in lower case.
- `nameFilter` is never sent to SCOM.
- The numbers in these texts and in the description repeat `PerformanceCounterLimits` ([plan, Complexity Tracking](../plan.md#complexity-tracking)).

## Result

Exactly one of `counters` or `error` is present, and null members are left out. This is the fixture call `{ "objectId": "74c4f1e5-…", "scope": "computer", "nameFilter": "memory" }`, with values from the 2026-11-20 probe and some rows elided:

```jsonc
{
  "counters": {
    "objectId": "74c4f1e5-b78f-f62a-c4c5-86e06d817335",
    "scope": "computer",
    "nameFilter": "memory",                          // left out when not given
    "computer": {                                    // scope: computer only
      "id": "682a12dc-9736-8765-4ae1-e58c8ad20749",
      "displayName": "SQL01.scomlab.test",
      "foundBy": "hosting"                           // or "containment"
    },
    "objects": [                                     // owners with at least one returned counter, in order
      {
        "id": "74c4f1e5-b78f-f62a-c4c5-86e06d817335",
        "displayName": "SQL01\\SSRS",
        "class": { "id": "c513f593-f57f-b8f0-c54e-39ee3f482057",
                   "name": "Microsoft.SQLServer.ReportingServices.Windows.Instance",
                   "displayName": "MSSQL Reporting Services: Instance (Native Mode)" },
        "relation": "requested",                     // requested | computer | onComputer
        "counters": [
          {
            "seriesId": "2a9b86b4-49ab-48f3-aba4-6c67495fb29c",
            "objectName": "SQL RS Instance",
            "counterName": "Memory Used By Other Processes (%)",
            "rule": { "id": "3301793a-ff48-250f-d0ee-5079dba124a6",
                      "displayName": "MSSQL Reporting Services: Memory consumed by other processes (%)" },
            "lastSample": "2026-11-20T00:43:22.577Z",
            "samples24h": 96
          }
          // … three more SSRS rows
        ]
      },
      // … the default resource pool, 11 rows
      {
        "id": "f77de687-091a-3470-d9b0-858d5f505c23",
        "displayName": "Microsoft Windows Server 2022 Datacenter Evaluation",
        "class": { "id": "66dd9b43-3dc1-3831-95d4-1b03b0a6ea13", "name": "Microsoft.Windows.OperatingSystem",
                   "displayName": "Windows Operating System" },
        "relation": "onComputer",
        "counters": [
          {
            "seriesId": "d853af01-1a17-4301-ad45-bca056456458",
            "objectName": "Memory",
            "counterName": "Available MBytes",
            "rule": { "id": "64305076-6333-f5ca-b581-caccf8e55584",
                      "displayName": "Memory Available Megabytes Windows Server 2016 and above" },
            "lastSample": "2026-11-19T23:57:15Z",
            "samples24h": 46
          }
          // … five more Memory rows
        ]
      }
      // … SQL01\MSSQLSERVER, 1 row
    ],
    "totals": { "objectsRead": 32, "seriesRead": 308, "seriesMatched": 22, "returned": 22 },
    "truncated": false,
    "unavailable": [ { "part": "freshness", "objectId": "<owner guid>", "reason": "<SCOM's message>" } ]   // left out when every read succeeded
  }
}
```

- **`relation`**: `requested` for the requested object, also when it is the computer; `computer` for the computer otherwise; `onComputer` for every other object in the set. A `scope: object` result has only `requested`.
- **`objects`** is always present, and empty when no counter was returned. The order of owners and rows is in [research R5](../research.md#r5-filter-order-and-limit).
- **A row**: `instanceName` and `rule.displayName` are left out when empty. `objectName` and `counterName` are SCOM's labels as they are.
- **Freshness** ([research R6](../research.md#r6-freshness)):
  - `samples24h` counts the samples in the last 24 hours, nulls included.
  - `lastSample` is the newest of them, and is left out when there were none.
  - When the read stopped at 9,999 samples, `samples24h` is 9,999, `samplesCut` is `true` and `lastSample` is left out. `samplesCut` is left out otherwise.
  - When the read failed, both members are left out and `unavailable` lists it.
- **`totals`**:
  - `objectsRead` is the number of objects in the set.
  - `seriesRead` is the rows read.
  - `seriesMatched` is the rows that passed `nameFilter`.
  - `returned` is the rows returned.
- **The flags**:
  - `truncated` is true exactly when `seriesMatched` exceeds `returned`.
  - `objectsCut` is `true` when the walk reached more than 200 objects.
  - `seriesCut` is `true` when the series read stopped at 9,999 rows.

  `objectsCut` and `seriesCut` are left out otherwise.
- **`class`** is left out when its lookup failed.
- **Times** are UTC, ending in `Z`.

### The computer block

For `scope: computer` only ([research R2](../research.md#r2-the-object-and-its-computer)):

| Case | `computer` |
|---|---|
| The top-level host is a computer | `{ "id", "displayName", "foundBy": "hosting" }` |
| It isn't, and exactly one of its containment parents is a computer | `{ "id", "displayName", "foundBy": "containment" }` |
| Two or more hosting parents on the way up | `{ "reason": "<severalHosts>" }` |
| The top-level host isn't a computer, and none of its containment parents is one | `{ "reason": "<noComputer>" }` |
| The top-level host isn't a computer, and two or more of its containment parents are | `{ "reason": "<severalComputers>" }` |
| A read failed | left out; `unavailable` lists `computer` |

In each case without a computer, the set is the requested object alone. The reasons are fixed texts, each one constant in the Adapter:

| Reason | Text |
|---|---|
| `severalHosts` | The object has more than one hosting parent, so no single computer was found. The object is read alone. |
| `noComputer` | The object's top-level host is not a computer, and none of that host's containment parents is a computer. The object is read alone. |
| `severalComputers` | The object's top-level host is not a computer, and more than one of that host's containment parents is a computer, as for a clustered instance. The object is read alone. |

### The empty block

Only for a `scope: object` result whose series read succeeded with no rows ([research R7](../research.md#r7-the-empty-explanation)):

```jsonc
{
  "counters": {
    "objectId": "682a12dc-9736-8765-4ae1-e58c8ad20749",
    "scope": "object",
    "objects": [],
    "totals": { "objectsRead": 1, "seriesRead": 0, "seriesMatched": 0, "returned": 0 },
    "truncated": false,
    "empty": {
      "performanceRulesTargeting": 0,                // left out when the rule read failed
      "note": "<the computer note>"
    }
  }
}
```

The note is a fixed text, one constant each in the Adapter:

| Object | `note` |
|---|---|
| Not a computer | SCOM holds no performance data for this object. performanceRulesTargeting counts the performance-collection rules that target its classes; such a rule may still be disabled, overridden or not yet run. |
| A `System.Computer` | SCOM holds no performance data for this computer object. performanceRulesTargeting counts the performance-collection rules that target its classes. A computer's processor, memory, disk and network counters are recorded on its operating system, logical disks and network adapters: call again with scope computer. |

## Errors

Each is `{ "error": "<text>" }`, never an MCP error. `<id>` is the GUID in lower-case `D` format.

| Condition | Text |
|---|---|
| Malformed `objectId` | `objectId must be an object GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e. An alert's source.id is an object ID; the alert's own id is not.` (story 007's text) |
| `scope` other than object or computer | `scope must be object or computer.` |
| `nameFilter` empty, longer than 256 characters, or with a control character | `nameFilter must be 1 to 256 characters, with no control characters.` |
| `limit` outside 1 to 200 | `limit must be from 1 to 200.` |
| No such object | `No object has ID <id>.` (story 007's text) |
| Connection failure, missing SDK, any other failure before the object is read | As `scom_get_object`: the resolver's message, or the exception's message |

The Host checks `objectId`, then `scope`, then `nameFilter`, then `limit`, all before reaching SCOM. A control character is any for which `char.IsControl` is true.

## Unavailable parts

Once the object is read, a failed read adds `{ "part", "objectId", "reason" }` and the rest is returned. `objectId` is left out for the series read, which covers the whole set. The parts, the object each names and what each leaves out are in [research R10](../research.md#r10-failures-and-unavailable-parts): `computer`, `subtree`, `series`, `classes`, `freshness` and `rules`.

## Types

In `src/CookdownCommunity.Scom.Mcp.Core/Performance/`, unless named otherwise. Every nullable member is a constructor parameter with a `null` default, and lists are `IReadOnlyList<T>`.

| Type | Members |
|---|---|
| `PerformanceCounterLimits` (static) | `DefaultLimit` 50, `MaximumLimit` 200, `MaximumNameFilterLength` 256, `MaximumObjects` 200, `FreshnessHours` 24, `MaximumSeriesRead` 9999, `MaximumSamplesRead` 9999. Each doc comment names the descriptions that repeat it |
| `PerformanceCounterScope` (static) | `Object` ("object"), `Computer` ("computer") |
| `PerformanceCounterList` | `ObjectId`, `Scope`, `NameFilter?`, `Computer?` (`PerformanceComputer`), `Objects` (`PerformanceCounterOwner`), `Totals` (`PerformanceCounterTotals`), `Truncated`, `ObjectsCut?`, `SeriesCut?`, `Empty?` (`PerformanceCounterEmpty`), `Unavailable?` (`UnavailablePart`) |
| `PerformanceComputer` | `Id?`, `DisplayName?`, `FoundBy?`, `Reason?`. Constants `Hosting` ("hosting") and `Containment` ("containment") |
| `PerformanceCounterOwner` | `Id`, `DisplayName`, `Class?` (Core's `ObjectClassRef`), `Relation`, `Counters` (`PerformanceCounter`). Constants `Requested` ("requested"), `Computer` ("computer") and `OnComputer` ("onComputer") |
| `PerformanceCounter` | `SeriesId`, `ObjectName`, `CounterName`, `InstanceName?`, `Rule` (`PerformanceRuleRef`), `LastSample?`, `Samples24h?`, `SamplesCut?` |
| `PerformanceRuleRef` | `Id`, `DisplayName?` |
| `PerformanceCounterTotals` | `ObjectsRead`, `SeriesRead`, `SeriesMatched`, `Returned` |
| `PerformanceCounterEmpty` | `Note`, `PerformanceRulesTargeting?` |
| `UnavailablePart` (Core `Objects/`) | gains `ObjectId?` (a constructor parameter after `reason`, `null` by default) and the parts `Computer` ("computer"), `Subtree` ("subtree"), `Series` ("series"), `Freshness` ("freshness") and `Rules` ("rules"). `Classes` is reused |

The Host's `PerformanceCountersResult` carries `Counters?` and `Error?`, as `scom_get_object`'s result does.

## Adapter

- **`IPerformanceOperations.ListPerformanceCounters(Guid objectId, string scope, string? nameFilter, int limit)`** returns `PerformanceCounterList`, or null when SCOM has no such object. The inputs have already passed the Host's checks; the area throws `ArgumentException` or `ArgumentOutOfRangeException` for any outside its ranges. Inside the `UseManagementGroup` callback, in this order:
  1. the object;
  2. for `scope: computer`, the computer and the set;
  3. the series read, then the filter, the order and the limit;
  4. each returned owner's class;
  5. the freshness of each returned row;
  6. for an empty `scope: object` result, the rule count.
- **`Operations/Performance/PerformanceOperations.cs`**: the area, the computer walk, the set, the empty explanation, and the fixed reasons and notes ([research R2, R3 and R7](../research.md#r2-the-object-and-its-computer)).
- **`Operations/Performance/PerformanceReads.cs`** (internal static): the series read, the filter, the order and the limit, and the freshness read ([R4 to R6](../research.md#r4-the-series-read)).
- **`Operations/Objects/ObjectSubtree.cs`** (internal static): the subtree walk moved from story 009's `TimelineObjectSet`, which now calls it ([R3](../research.md#r3-the-object-set)).
- **`ManagementGroupConnection.Performance`**: the area, created on first use like the others.
