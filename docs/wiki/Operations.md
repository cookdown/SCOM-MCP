# Operations

Each walkthrough pairs an operator’s conversation with the SCOM Operations console. Start with a name you already have from a ticket, an alert, or a shift handover. Keep the follow-up in the same chat so the assistant can use the object, alert or counter it just found. [Connect your MCP client](Getting-Started.md)

The worked examples were captured on 29 November 2026 in **our SCOM lab**, using **GPT-6 Sol** (`gpt-6-sol`) at medium reasoning effort with Cookdown SCOM MCP. Each walkthrough pairs excerpts and SCOM screenshots with the complete conversations. The **Full chat** links below open all 39 operator prompts and Sol 6 replies across 17 live chats, including the blocked previews. Each turn lists its Cookdown SCOM MCP calls. Open **Inspect the MCP response** in a walkthrough to compare the returned fields.

For your own management group, substitute a server, alert or shift window that you recognise. Use the name and source from your first answer when you ask the next question.

## Read-only investigations

| Walkthrough | What the operator checked in our SCOM lab | Full chat |
| --- | --- | --- |
| [Review recently raised alerts](Review-Recent-Alerts.md) | Fourteen alerts arrived in 24 hours. Which two were still open, and what did the latest APM alert report? | [2 replies](Review-Recent-Alerts.md#full-conversations) |
| [Triage active alerts](Triage-Active-Alerts.md) | Of twelve open alerts, which Critical alert had recent evidence that still needed an owner? | [2 replies](Triage-Active-Alerts.md#full-conversations) |
| [Investigate a single alert](Investigate-an-Alert.md) | SCOM01’s heartbeat alert was still New. What happened when it opened, and had the watcher recovered? | [2 replies](Investigate-an-Alert.md#full-conversations) |
| [Find monitored objects on a server](Find-Monitored-Objects.md) | A ticket says “WEB01, C:”. Which disk did SCOM discover and what health does it report? | [2 replies](Find-Monitored-Objects.md#full-conversations) |
| [Trace an unhealthy object or group member](Trace-Unhealthy-Objects.md) | Why is DC01 yellow, and do any other Windows computers in the group need attention? | [3 replies](Trace-Unhealthy-Objects.md#full-conversations) |
| [Check maintenance mode](Check-Maintenance-Mode.md) | A computer is in maintenance during a patch rehearsal. Are its OS and disk covered too, and when did the window actually end? | [5 replies](Check-Maintenance-Mode.md#full-conversations) |
| [Read a performance trend](Read-a-Performance-Trend.md) | How much available memory did SCOM record on SQL01 during the two-hour incident window? | [2 replies](Read-a-Performance-Trend.md#full-conversations) |
| [Check monitoring and overrides](Check-Monitoring-and-Overrides.md) | Which override enables a process-monitoring rule on SCOM01’s Health Service? | [4 replies](Check-Monitoring-and-Overrides.md#full-conversations) |
| [Check management group status](Check-Management-Group-Status.md) | Are both management servers and all eight agents reporting despite the open platform alerts? | [2 replies](Check-Management-Group-Status.md#full-conversations) |

## Operator actions

Review the proposed change or action preview before approving it.

| Walkthrough | What the operator verified in our SCOM lab | Full chat |
| --- | --- | --- |
| [Update an alert at handover](Update-an-Alert.md) | Add one agreed handover note and find the saved wording in Alert History. | [5 replies](Update-an-Alert.md#full-conversations) |
| [Preview and run an alert action](Preview-an-Alert-Action.md) | SCOM01 has an open heartbeat alert. Can the watcher’s connectivity task confirm whether the Health Service is running and the server answers ping? | [10 replies](Preview-an-Alert-Action.md#full-conversations) |

[Tool catalogue](Tools.md)
