# Investigate a single alert

Identify the workflow and object that raised an alert, then compare its trigger with nearby events.

**Read-only** · [`scom_get_alert`](Get-Alert.md), [`scom_get_object`](Get-Object.md), [`scom_get_workflow`](Get-Workflow.md), [`scom_get_timeline`](Get-Timeline.md)

[Read the full chat](Investigate-an-Alert.md#full-conversations)

## A missed heartbeat in our SCOM lab

29 November 2026, 12:06 UTC. The operator took the alert title and server name from the console. Sol 6 found the matching alert in the queue and followed it to its watcher and raising monitor.

**Operator**

> I can see a Health Service Heartbeat Failure for SCOM01 in Active Alerts. Can you find that one and tell me what raised it?

**Sol 6 · excerpt**

> I found the **Health Service Heartbeat Failure** alert for **SCOM01.scomlab.test**. SCOM raised it at **2026-11-28 12:21:40.9 UTC** because its Health Service Heartbeat monitor reported that the System Center Management Health Service on SCOM01 had failed to heartbeat.

**Operator**

> What else happened to that watcher around the time the alert opened? Show me the hour before and after, then check how the watcher looks now.

**Sol 6 · excerpt**

> For the **SCOM01 Health Service Watcher**, the window was **2026-11-28 11:21:40.9–13:21:40.9 UTC**. SCOM shows two entries:
>
> - **12:21:36.677 UTC:** the watcher’s overall health changed from **Not monitored** to **Critical**.
> - **12:21:40.9 UTC:** the **Health Service Heartbeat Failure** alert opened.

The timeline reported zero events, tasks and maintenance entries in that window for this scope. The current object read showed the watcher was Healthy, available and outside maintenance, with a state last modified at **11:29:08.917 UTC on 29 November**. The alert record still showed **New**. The trigger explains what SCOM observed. Identifying the cause of the missed heartbeat would require further evidence.

<details>
<summary>Inspect the MCP response</summary>

Selected fields from `scom_get_timeline` · the window and entries returned for the watcher.

```json
{
  "window": {
    "from": "2026-11-28T11:21:40.9Z",
    "to": "2026-11-28T13:21:40.9Z"
  },
  "entries": [
    {
      "time": "2026-11-28T12:21:40.9Z",
      "source": "alerts",
      "kind": "alertRaised",
      "name": "Health Service Heartbeat Failure"
    },
    {
      "time": "2026-11-28T12:21:36.677Z",
      "source": "stateChanges",
      "kind": "healthChange",
      "oldState": "Not monitored",
      "newState": "Critical"
    }
  ]
}
```

</details>

## Try this in your management group

> I can see a heartbeat failure in Active Alerts. Which server is it on? If several match, show me the server names and raised times so I can pick the right one.

Substitute the server or wording from your incident. If you already have a queue in the chat, select an alert there by name and source. [Review recent alerts](Review-Recent-Alerts.md) · [Triage active alerts](Triage-Active-Alerts.md)

> For the alert we just picked, what did SCOM record when it fired? Which rule or monitor raised it, what object does it monitor, and what changed within an hour either side? Tell me which sources you could read.

## Read the result

Use the alert’s captured context to explain what SCOM saw at the time. The object’s health and the alert’s resolution state are current readings. A database’s immediate host can be its engine. If you need the Windows computer, ask the assistant to follow the hosting relationship one level further.

Check each timeline source for cuts or failures. Timeline health changes cover the object’s top monitor. For the raising monitor’s transitions, open its **State Change Events** in Health Explorer.

## Check in the console

1. In **Monitoring → Active Alerts**, double-click **Health Service Heartbeat Failure** for **SCOM01.scomlab.test**. Compare the description, source and alert status on the **General** tab.

   ![Health Service Heartbeat Failure alert properties showing SCOM01.scomlab.test, Critical severity, High priority and New status](images/operations/heartbeat-alert-properties.jpeg)

2. Back in the alert view, select the alert and open **Health Explorer**. Clear the monitor filter if necessary. Expand **Availability**, select **Health Service Heartbeat Failure**, and open **State Change Events**. Select the event and read its **Context**.

   ![Health Explorer shows the SCOM01 heartbeat monitor's transition to Critical and the missing-heartbeat reason at 12:21:40 on 28 November](images/operations/heartbeat-state-change.jpeg)

   The green check beside **Entity Health** and the red cross beside **Health Service Heartbeat Failure** are readings at different levels. The selected event records why the leaf monitor changed.

## Full conversations

Expand a conversation to read the original operator prompts and Sol 6 replies. Times are UTC on 29 November 2026.

<details>
<summary>What happened to SCOM01 when its heartbeat alert opened? · 12:06:06 UTC · 2 replies</summary>

**Operator · 12:06:06 UTC**

> I can see a Health Service Heartbeat Failure for SCOM01 in Active Alerts. Can you find that one and tell me what raised it?

**Sol 6 · 12:06:22 UTC**

I found the **Health Service Heartbeat Failure** alert for **SCOM01.scomlab.test**. SCOM raised it at **2026-11-28 12:21:40.9 UTC** because its Health Service Heartbeat monitor reported that the System Center Management Health Service on SCOM01 had failed to heartbeat. The watcher’s health changed to Critical about four seconds earlier.

The alert does **not** establish why the heartbeat was missed. The available timeline shows no event or task around that time that identifies a cause. SCOM currently reports SCOM01’s health service as available and healthy, while the alert remains open in **New** state.

**MCP calls** · `scom_find_alerts` · `scom_get_alert` · `scom_get_workflow` · `scom_get_object` × 2 · `scom_get_timeline` · `scom_get_management_group_status`

---

**Operator · 12:06:22 UTC**

> What else happened to that watcher around the time the alert opened? Show me the hour before and after, then check how the watcher looks now.

**Sol 6 · 12:06:29 UTC**

For the **SCOM01 Health Service Watcher**, the window was **2026-11-28 11:21:40.9–13:21:40.9 UTC**. SCOM shows two entries:

- **12:21:36.677 UTC:** the watcher’s overall health changed from **Not monitored** to **Critical**.
- **12:21:40.9 UTC:** the **Health Service Heartbeat Failure** alert opened.

The timeline returned no events, maintenance windows, or tasks for that watcher in the two-hour window. Those sources reported no entries; they do not explain why SCOM01 missed a heartbeat.

**Now:** the watcher is available, **Healthy**, and outside maintenance. Its current health was last modified at **2026-11-29 11:29:08.917 UTC**. The heartbeat alert is still open in **New** state, so its alert status has not caught up with the watcher’s current healthy state.

**MCP calls** · `scom_get_object` · `scom_get_timeline`

*Verification note.* Healthy described the watcher’s overall state. Health Explorer still showed the raising heartbeat monitor as Critical, and the alert was New. Those observations establish the three states separately. The cause of the open alert was not verified.

</details>

[Back to operations](Operations.md)
