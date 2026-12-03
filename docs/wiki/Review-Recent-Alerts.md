# Review recently raised alerts

At handover, find out what arrived during the shift, including alerts a teammate has already closed. Start with the time your shift began. Use the source and alert name in your follow-up.

**Read-only** · [`scom_list_recent_alerts`](List-Recent-Alerts.md)

[Read the full chat](Review-Recent-Alerts.md#full-conversations)

## Morning handover in our SCOM lab

29 November 2026, 12:06 UTC. Several alerts raised in the last day were already closed. The operator wanted both the shift history and the work still outstanding.

**Operator**

> I'm picking up the morning shift. What alerts were raised in the last 24 hours, and which ones are still open?

**Sol 6 · excerpt**

> In **our SCOM lab**, 14 alerts were raised in the 24 hours beginning **28 November 2026 at 12:06:36 UTC**. **Two are still open** (both in “New” state):

| Open alert from that 24-hour window | Raised (UTC) | Source |
| --- | --- | --- |
| Health Service Heartbeat Failure | 28 Nov 12:21:40 | SCOM01.scomlab.test |
| APM Data Transfer Health | 29 Nov 11:29:12 | Operations Manager APM Data Transfer Service |

The recent-alert call returned all 14 rows with `truncated: false`. The 12 closed rows included an earlier APM Data Transfer Health alert, so the raised time matters when selecting the current occurrence.

**Operator**

> What should I pass on about the latest one? Check its source and current state. If nothing was raised in that window, look back seven days and tell me when the last alert arrived.

**Sol 6 · excerpt**

> Pass on **APM Data Transfer Health** for the **Operations Manager APM Data Transfer Service**. It was raised on **29 November 2026 at 11:29:12 UTC** and remains open in the **New** state, with Warning severity and Normal priority.

The captured event reported **22 hours** between data warehouse synchronizations and named **SCOM01.scomlab.test** as the logging computer. The source object returned no host. Its health was **Warning**, it was available, and it was outside maintenance. Those are three separate checks the next shift can repeat.

<details>
<summary>Inspect the MCP response</summary>

Selected fields from `scom_list_recent_alerts` · the open APM row in `alerts`.

```json
{
  "name": "APM Data Transfer Health",
  "source": "Operations Manager APM Data Transfer Service",
  "severity": "Warning",
  "priority": "Normal",
  "resolutionState": {
    "code": 0,
    "name": "New"
  },
  "timeRaised": "2026-11-29T11:29:12.55Z"
}
```

</details>

## Try this in your management group

> I took over at 07:00 UTC today. What alerts have come in since then? Include ones the last shift already closed. Show me when they arrived, where they came from and which are still open.

Use your own shift start and time zone. After the first answer, pick a source it actually returned. If several rows have the same title, distinguish them by source and raised time.

## Read the result

Results are newest first. The raised time anchors the shift. An alert edited this morning can have been raised days earlier. If `truncated` is true, ask for up to 200 rows from the same start time. If that still truncates, 200 is the number displayed and additional alerts qualified. A complete empty result means your account saw no alerts raised in that window.

Continue in the same chat to investigate one source or to pick up older open work. [Investigate an alert](Investigate-an-Alert.md) · [Triage active alerts](Triage-Active-Alerts.md)

## Check in the console

1. In **Monitoring → Active Alerts**, find **APM Data Transfer Health** created at **29/11/2026 11:29:12**. Double-click it. On **General**, match the service name, **Warning** severity and **New** state. The console calls its priority **Medium**. The MCP returned **Normal** for this same record.

   ![General tab of APM Data Transfer Health showing the Operations Manager APM Data Transfer Service, Warning severity, Medium priority and New state](images/operations/apm-alert-properties.jpeg)

2. Open **Alert Context**. The trigger shows event **34505** on **SCOM01.scomlab.test**, and its description gives the synchronization interval as **22 hours**. This identifies the evidence behind the handover.

   ![APM Alert Context showing event 34505, the logging computer SCOM01.scomlab.test and 22 hours in the description and event data](images/operations/apm-alert-context.jpeg)

Active Alerts shows the items that are open now. To account for the other 12 rows in the MCP response, use an alert view whose resolution-state criteria include Closed, and compare the same raised-time window.

## Full conversations

Expand a conversation to read the original operator prompts and Sol 6 replies. Times are UTC on 29 November 2026.

<details>
<summary>Which alerts arrived during the shift? · 12:06:30 UTC · 2 replies</summary>

**Operator · 12:06:30 UTC**

> I'm picking up the morning shift. What alerts were raised in the last 24 hours, and which ones are still open?

**Sol 6 · 12:06:45 UTC**

In **our SCOM lab**, 14 alerts were raised in the 24 hours beginning **28 November 2026 at 12:06:36 UTC**. **Two are still open** (both in “New” state):

- **Health Service Heartbeat Failure** — SCOM01.scomlab.test; Error, High priority; raised **28 November at 12:21:40 UTC**.
- **APM Data Transfer Health** — Operations Manager APM Data Transfer Service; Warning; raised **29 November at 11:29:12 UTC**. Its alert context reports that the data warehouse synchronization interval reached **22 hours**.

The other **12 are closed**: six health service heartbeat alerts (SQL01, DB01, UTIL01, APP01, AGENT02 and WEB01), two resource pool heartbeat alerts, Data Access Service Stopped on SCOM02, Unable to Verify Run As Account on SCOM02, an earlier APM Data Transfer Health alert, and an SSRS memory alert on SQL01.

These are alert resolution states; closure alone does not confirm that every underlying condition is healthy.

**MCP calls** · `scom_get_overview` · `scom_list_recent_alerts` · `scom_get_alert` × 2

---

**Operator · 12:06:45 UTC**

> What should I pass on about the latest one? Check its source and current state. If nothing was raised in that window, look back seven days and tell me when the last alert arrived.

**Sol 6 · 12:06:56 UTC**

Pass on **APM Data Transfer Health** for the **Operations Manager APM Data Transfer Service**. It was raised on **29 November 2026 at 11:29:12 UTC** and remains open in the **New** state, with Warning severity and Normal priority.

The alert reports that the specified interval between APM data warehouse synchronizations was exceeded; its captured event gives **22 hours**. The event was logged on **SCOM01.scomlab.test**, but SCOM’s source record does not identify a host for this service, so that logging computer should not be treated as its confirmed host.

At the latest health read (**12:06:51 UTC**), the source was available, outside maintenance, and still in **Warning**. Its **APM Data Transfer Health** monitor is the Warning branch. The source briefly returned to Healthy at **11:29:08 UTC** before entering Warning again four seconds later.

**MCP calls** · `scom_get_alert` · `scom_get_object` · `scom_get_object_health_tree`

</details>

[Back to operations](Operations.md)
