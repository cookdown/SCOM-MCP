# Read a performance trend

A SQL01 ticket mentions memory pressure. Identify the Windows memory series, then check how much available memory SCOM actually recorded during the two hours under investigation.

**Read-only** · [`scom_find_monitoring_inventory`](Find-Monitoring-Inventory.md) · [`scom_list_performance_counters`](List-Performance-Counters.md) · [`scom_get_performance_data`](Get-Performance-Data.md)

[Read the full chat](Read-a-Performance-Trend.md#full-conversations)

## Identify the series

*Our SCOM lab · 29 November 2026, 12:05 UTC · Sol 6 with Cookdown SCOM MCP*

**Operator**

> I'm looking at a possible memory issue on SQL01. Which available-memory counter is SCOM actually collecting for its operating system?

**Sol 6 · excerpt**

> For **SQL01.scomlab.test**, SCOM is collecting the Windows operating system counter **`\Memory\Available MBytes`**. The collection rule is **“Memory Available Megabytes Windows Server 2016 and above.”**

The server lookup scoped the counter search to SQL01. The returned owner was **Microsoft Windows Server 2022 Datacenter Evaluation** on that server. In your group, confirm the counter owner and instance before reading its values, particularly if a Windows host runs several SQL instances.

## Read the incident window

**Operator**

> Use that series. Over the last two hours what were the lowest and latest readings, when did they happen, and are there gaps in what we can see?

**Sol 6 · excerpt**

> For SQL01’s operating system **`\Memory\Available MBytes`** series, the lowest reading in the two-hour window ending **2026-11-29 12:05:56 UTC** was **935 MB at 11:37:30 UTC**. The latest reading was **1,094 MB at 11:47:30 UTC**.

> There are only **two numeric readings** in that window, plus one null sample.

The MCP read the operational database from **10:05:56 to 12:05:56 UTC on 29 November** and returned these numeric samples. The timestamps come from the sample summary. In the MCP response the five-minute buckets containing the readings begin at 11:35 and 11:45.

| Sample time (UTC) | Available MBytes | Meaning in this window |
| --- | ---: | --- |
| 11:37:30 | 935 | Lowest stored reading |
| 11:47:30 | 1,094 | Latest stored reading |

This collection rule uses a 600-second interval and optimized collection with 10% tolerance. The read was complete (`truncated: false`), with `mayStillArrive: true`. The available samples show a rise of 159 MB. They leave the start and end of the window unobserved. A conclusion about sustained pressure would need more evidence, such as a longer series or a paging counter over the same period.

<details>
<summary>Inspect the MCP response</summary>

Selected fields from `scom_get_performance_data` · the two-hour series in `data.summary`.

```json
{
  "samples": 3,
  "nullSamples": 1,
  "min": 935,
  "minAt": "2026-11-29T11:37:30Z",
  "max": 1094,
  "maxAt": "2026-11-29T11:47:30Z",
  "mean": 1014.5,
  "last": 1094,
  "lastAt": "2026-11-29T11:47:30Z",
  "medianIntervalSeconds": 600
}
```

</details>

## Check in the Operations console

Open **Monitoring → Microsoft Windows Server → Performance → Memory Utilization (Physical)**. Select the **Memory\Available MBytes Performance** graph and check **SQL01.scomlab.test** in the legend. The chart below spans 24 hours. The two-hour sample table above comes from the narrower MCP query.

![The Memory Utilization (Physical) dashboard showing SQL01 selected for the Available MBytes series on 29 November](images/operations/sql01-available-memory.png)

*The red series is SQL01. The other computer rows show why identifying the counter by name alone is insufficient.*

## Full conversations

Expand a conversation to read the original operator prompts and Sol 6 replies. Times are UTC on 29 November 2026.

<details>
<summary>What did SCOM record about available memory on SQL01? · 12:05:39 UTC · 2 replies</summary>

**Operator · 12:05:39 UTC**

> I'm looking at a possible memory issue on SQL01. Which available-memory counter is SCOM actually collecting for its operating system?

**Sol 6 · 12:05:52 UTC**

For **SQL01.scomlab.test**, SCOM is collecting the Windows operating system counter **`\Memory\Available MBytes`**. The collection rule is **“Memory Available Megabytes Windows Server 2016 and above.”** It belongs to SQL01’s *Windows Operating System* object, rather than a SQL database object.

The most recent sample listed was at **2026-11-29 11:47:30 UTC**. SCOM showed **five samples in the preceding 24 hours**, so this confirms the counter is being collected, but the counter listing alone does not show the available-memory value or establish a trend.

**MCP calls** · `scom_find_monitoring_inventory` · `scom_list_performance_counters`

---

**Operator · 12:05:52 UTC**

> Use that series. Over the last two hours what were the lowest and latest readings, when did they happen, and are there gaps in what we can see?

**Sol 6 · 12:06:05 UTC**

For SQL01’s operating system **`\Memory\Available MBytes`** series, the lowest reading in the two-hour window ending **2026-11-29 12:05:56 UTC** was **935 MB at 11:37:30 UTC**. The latest reading was **1,094 MB at 11:47:30 UTC**.

Visibility is limited. There are only **two numeric readings** in that window, plus one null sample. No reading is visible from **10:05:56 to 11:37:30 UTC**, or after **11:47:30 UTC** through the window’s end. The ten minutes between the two readings matches the configured collection interval; it does not by itself indicate a missed collection. SCOM says samples may still arrive, so the recent end of the window is provisional.

**MCP calls** · `scom_get_performance_data` × 2

</details>

[Back to operations](Operations.md)
