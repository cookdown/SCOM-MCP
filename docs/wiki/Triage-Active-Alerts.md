# Triage active alerts

At handover, find alerts that are still open, including those carried over from earlier shifts.

**Read-only** · [`scom_get_overview`](Get-Overview.md), [`scom_find_alerts`](Find-Alerts.md), [`scom_list_resolution_states`](List-Resolution-States.md)

[Read the full chat](Triage-Active-Alerts.md#full-conversations)

## Choosing the next alert in our SCOM lab

29 November 2026, 12:06 UTC. The operator started with the whole open queue, including work raised before the shift.

**Operator**

> What's still open in our alert queue? Sort out the critical items from the warnings, including anything left over from previous shifts.

**Sol 6 · excerpt**

> As of **29 November 2026, 12:06 UTC**, our SCOM lab has **12 open alerts: four Critical and eight Warning**. All are marked **New**. Ten were raised more than 24 hours ago, so they are carryovers by age; SCOM does not identify shift handovers.

**Operator**

> Which open alert would you pick up first, and why? Check how long it's been open, whether anyone owns it and what SCOM says about its source now.

**Sol 6 · excerpt**

> I’d pick up **“Partitioning and grooming has not completed recently”** first. It is a **Critical, High-priority** alert about the OperationsManager database on **SQL01**, and its latest alert context, recorded **29 November at 11:33 UTC**, says **0 of 9 grooming jobs succeeded**.

The alert was nearly 48 hours old, with no owner shown in the detail read. The monitored source was **All Management Servers Resource Pool DB Watcher**. Its Availability branch was Healthy and its Configuration branch was Warning. SQL01 was the database server named in the alert details. The latest failed-job count gave the operator a reason to investigate that alert before the open heartbeat alert, whose watcher had returned to Healthy.

<details>
<summary>Inspect the MCP response</summary>

Selected fields from `scom_get_overview` · the group’s `scomOverview`.

```json
{
  "managementGroup": "ScomLabFast",
  "hours": 24,
  "since": "2026-11-28T12:06:17.83Z",
  "counts": {
    "open": 12,
    "openRaisedSince": 2,
    "openError": 4
  }
}
```

</details>

## Try this in your management group

> I’m taking over on call. What’s open now? Give me the Critical alerts first, tell me how many alerts arrived in the last 12 hours and are still open, and flag anything carried over from before then.

> Which of those Critical alerts share a title? Put their sources, raised times and owners side by side so I can decide whether to hand them to the same team.

## Read the result

Open includes every resolution state except Closed (255). Critical in the console corresponds to Error severity. The lookback affects only the count of open alerts raised within that period.

For a complete handover, ask the assistant to read every page of open alerts. `complete: true` on the final page means it reached the end of the captured list. Overview counts and detail pages are separate reads and may differ when the queue changes. Identify the next alert in chat by its title and source. [Investigate a single alert](Investigate-an-Alert.md)

## Check in the console

Open **Monitoring → Active Alerts**. Compare the Critical and Warning group counts with the chat, then use **Created** and **Age** to find the carryovers. Check the **Source** column when two rows have the same alert name.

![Active Alerts in our SCOM lab, grouped into four Critical and eight Warning alerts, with the Created and Age columns visible](images/operations/active-alerts.jpeg)

The two Critical **SSH daemon is not running** rows were raised five seconds apart on 22 November. The Warning on DC01 at the bottom of the list dates from 16 November.

Double-click **Partitioning and grooming has not completed recently**. **General** shows an empty Owner field and identifies the OperationsManager database on **SQL01,1433** in the description. Open **Alert Context** and compare its timestamp with the original raised time. The context updated on 29 November at **11:33:21**, nearly two days after the alert opened.

![Alert Context for the grooming alert, showing nine jobs, zero succeeded and a two-day threshold](images/operations/grooming-alert-context.jpeg)

## Full conversations

Expand a conversation to read the original operator prompts and Sol 6 replies. Times are UTC on 29 November 2026.

<details>
<summary>Which open alert needs attention first? · 12:06:10 UTC · 2 replies</summary>

**Operator · 12:06:10 UTC**

> What's still open in our alert queue? Sort out the critical items from the warnings, including anything left over from previous shifts.

**Sol 6 · 12:06:35 UTC**

As of **29 November 2026, 12:06 UTC**, our SCOM lab has **12 open alerts: four Critical and eight Warning**. All are marked **New**. Ten were raised more than 24 hours ago, so they are carryovers by age; SCOM does not identify shift handovers.

**Critical:** SSH is reported down on **linux01** and **linux02** (both raised 22 November, 18:29 UTC). Their monitored operating-system health is still Critical. The operational database grooming alert, raised **27 November, 12:25 UTC**, remains open; its latest context reports **0 of 9 jobs succeeded**. The **SCOM01 heartbeat** alert was raised **28 November, 12:21 UTC**, but its watcher is now Healthy, so that alert needs review against the recovered state.

**Warnings:** Today’s APM data-transfer alert reports **22 hours since warehouse synchronization**. Carryovers include two SCOM01 PowerShell failures, DC01’s DNS-server threshold warning, and an expired alert-suspension event. Three older Cookdown lab fixture alerts also remain open.

**MCP calls** · `scom_list_resolution_states` · `scom_get_overview` · `scom_find_alerts` · `scom_get_alert` × 12 · `scom_get_object` × 6 · `scom_get_management_group_status`

---

**Operator · 12:06:35 UTC**

> Which open alert would you pick up first, and why? Check how long it's been open, whether anyone owns it and what SCOM says about its source now.

**Sol 6 · 12:06:48 UTC**

I’d pick up **“Partitioning and grooming has not completed recently”** first. It is a **Critical, High-priority** alert about the OperationsManager database on **SQL01**, and its latest alert context, recorded **29 November at 11:33 UTC**, says **0 of 9 grooming jobs succeeded**. That makes it the clearest current database issue in the queue.

The alert was raised **27 November at 12:25 UTC** and had been open for about **47 hours 41 minutes** when I rechecked the queue at **29 November, 12:06 UTC**. It is still **New**, with **no owner shown** in SCOM.

Its source, **All Management Servers Resource Pool DB Watcher**, is currently **available but in Warning health**, specifically on configuration; it is not in maintenance. The source’s current health is Warning even though the open alert’s severity is Critical.

**MCP calls** · `scom_get_alert` · `scom_find_alerts` · `scom_get_object`

</details>

[Back to operations](Operations.md)
