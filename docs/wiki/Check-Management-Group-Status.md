# Check management group status

A heartbeat alert can remain open after its watcher recovers. At handover, check which management servers and agents are reporting now, then count the alerts that still need a decision.

**Read-only** · [`scom_test_connection`](Test-Connection.md) · [`scom_get_management_group_status`](Get-Management-Group-Status.md) · [`scom_get_overview`](Get-Overview.md) · [`scom_find_alerts`](Find-Alerts.md)

[Read the full chat](Check-Management-Group-Status.md#full-conversations)

## Check who is reporting

*ScomLabFast · 29 November 2026, 12:04 UTC · Sol 6 with Cookdown SCOM MCP*

**Operator**

> I'm taking over monitoring. Which management group am I looking at, and are its management servers and agents reporting normally?

**Sol 6 · excerpt**

> You’re connected to the **ScomLabFast** management group. Its reporting status looks normal: both management servers’ health services are available and show **Success**, and all **8 of 8 agents** are available with **Success** health. No agents are unavailable or in maintenance.

The `scom_get_management_group_status` response put the alerts against their server scope. Each row includes the computer, its hosted roles and its watcher. The group-wide agent total is reported separately.

| Management server | Health service state | Available | Open Error | Open Warning |
| --- | --- | --- | ---: | ---: |
| SCOM01.scomlab.test | Success | Yes | 2 | 2 |
| SCOM02.scomlab.test | Success | Yes | 0 | 1 |

## Decide what goes in the handover

**Operator**

> Are we seeing problems with the monitoring platform itself, or open alerts that need separate investigation? Give me the figures you'd put in the shift handover.

**Sol 6 · excerpt**

> There are **12 open alerts: 4 Error and 8 Warning**. **Two** were raised since **2026-11-28 12:04:58 UTC**.

> Platform related items include a SCOM01 heartbeat failure (raised **2026-11-28 12:21:40 UTC**), a partitioning and grooming Error, an APM data transfer Warning, two PowerShell script failure Warnings, and a SCOM02 alert about temporarily suspended alert generation.

The two server rows account for five of the twelve open alerts. Two of those twelve were raised during the lookback. The separate recent-alert query also found twelve alerts raised and closed during that period. At handover, record the reporting status and the named alerts that still need investigation. [Review recently raised alerts](Review-Recent-Alerts.md)

<details>
<summary>Inspect the MCP response</summary>

Selected fields from `scom_get_management_group_status` · the `managementGroupStatus.agents` object.

```json
{
  "total": 8,
  "available": 8,
  "notAvailable": 0,
  "success": 8,
  "warning": 0,
  "error": 0,
  "uninitialized": 0,
  "inMaintenance": 0
}
```

</details>

## Check in the Operations console

1. Open **Administration → Device Management → Management Servers**. Match the two server names and their Health State. In this view SCOM labels the SDK’s `Success` state **Healthy**.

![Management Servers lists SCOM02 and SCOM01 as Healthy](images/operations/management-servers.png)

*Both management servers were green while the heartbeat alert was still open.*

2. Select **Agent Managed** under the same branch. Expand the primary management server group and count the agent rows.

![Agent Managed lists eight healthy agents under SCOM01.scomlab.test](images/operations/agent-managed.png)

*The eight rows match the MCP’s agent total. DC01’s agent is healthy even though a monitor on its domain controller role is in Warning.*

3. Under **Monitoring → Operations Manager → Management Server**, open the state view to compare the watcher with the server it watches.

![SCOM01 and SCOM02 in the watcher and management server state panes](images/operations/management-servers-state.png)

*The watcher and management server each have their own state row.*

Open **Monitoring → Active Alerts**, select **Health Service Heartbeat Failure** on **SCOM01.scomlab.test**, and compare its creation time and resolution state. At capture time, both management servers were available and the alert was still New. [Investigate this heartbeat alert](Investigate-an-Alert.md)

## Full conversations

Expand a conversation to read the original operator prompts and Sol 6 replies. Times are UTC on 29 November 2026.

<details>
<summary>Are the management servers and agents reporting? · 12:04:44 UTC · 2 replies</summary>

**Operator · 12:04:44 UTC**

> I'm taking over monitoring. Which management group am I looking at, and are its management servers and agents reporting normally?

**Sol 6 · 12:04:54 UTC**

You’re connected to the **ScomLabFast** management group. Its reporting status looks normal: both management servers’ health services are available and show **Success**, and all **8 of 8 agents** are available with **Success** health. No agents are unavailable or in maintenance.

There are open alerts to review despite that healthy status. **SCOM01.scomlab.test** has 2 Error and 2 Warning alerts; **SCOM02.scomlab.test** has 1 Warning alert. Those counts cover each server’s computer, hosted roles, and health service watcher, so they do not by themselves mean a management server has stopped reporting.

**MCP calls** · `scom_test_connection` · `scom_get_management_group_status`

---

**Operator · 12:04:54 UTC**

> Are we seeing problems with the monitoring platform itself, or open alerts that need separate investigation? Give me the figures you'd put in the shift handover.

**Sol 6 · 12:05:04 UTC**

For the **ScomLabFast** shift handover: **reporting is currently healthy, but there are platform alerts that need investigation.** SCOM01.scomlab.test and SCOM02.scomlab.test both have available health services in **Success** state. All **8 agents** are available and in **Success**; none are unavailable or in maintenance.

There are **12 open alerts: 4 Error and 8 Warning**. **Two** were raised since **2026-11-28 12:04:58 UTC**. Platform related items include a SCOM01 heartbeat failure (raised **2026-11-28 12:21:40 UTC**), a partitioning and grooming Error, an APM data transfer Warning, two PowerShell script failure Warnings, and a SCOM02 alert about temporarily suspended alert generation. Other open alerts include two SSH daemon Errors and a DC01 DNS monitor Warning.

The healthy reporting snapshot does **not** establish that those open platform alerts are resolved; hand them over for separate investigation.

**MCP calls** · `scom_get_overview` · `scom_find_alerts` · `scom_get_management_group_status`

*Verification note.* The 24-hour subtotal in this reply covers alerts still open when SCOM was queried. The recent-alert walkthrough also includes alerts that closed during the shift.

</details>

[Back to operations](Operations.md)
