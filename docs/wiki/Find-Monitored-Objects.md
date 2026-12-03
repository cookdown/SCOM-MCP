# Find monitored objects on a server

A disk ticket names the server and drive letter. Use those two pieces of information to select the right C: drive and see what SCOM knows about it.

**Read-only** · [`scom_find_monitoring_inventory`](Find-Monitoring-Inventory.md) · [`scom_get_object`](Get-Object.md)

[Read the full chat](Find-Monitored-Objects.md#full-conversations)

## Search across the management group

Use `scom_find_objects` for estate-wide searches. It accepts name and path substrings, class and derived-class selection, health states and maintenance mode. For example, search for monitored objects whose names contain `WEB01`.

```json
{"name":"scom_find_objects","arguments":{"nameContains":"WEB01","limit":10}}
```

Use the returned object ID with `scom_get_object` or the local and dependency health tools. A name can match several classes on the same server. Use the class and path to pick the intended instance. If the search is truncated, narrow it. For discovered objects below a known computer, use [scoped monitoring inventory](Find-Monitoring-Inventory.md).

## Find the server and its drives

*Our SCOM lab · 29 November 2026, 12:05 UTC · Sol 6 with Cookdown SCOM MCP*

**Operator**

> I've got a disk ticket for WEB01. Which logical drives has SCOM actually discovered on that server?

**Sol 6 · excerpt**

> SCOM has discovered **one logical drive** on **WEB01.scomlab.test: C:**. It reports the drive as Healthy.

> I checked the server’s discovered disk inventory at **2026-11-29 12:05:26 UTC**. SCOM marked that inventory search complete, so it showed no other logical drives for WEB01 at that time.

The first inventory call returned one server for WEB01. The second searched below that server and returned one disk. Both searches reported `coverage.complete: true`. If two servers match a short name in your group, choose the fully qualified name before continuing.

## Check the disk from the ticket

**Operator**

> Check the C: drive you found. What object and class am I looking at, who hosts it, and what health is SCOM reporting now?

**Sol 6 · excerpt**

> You’re looking at the monitored **C:** object on **WEB01.scomlab.test**. Its class is **Windows Server 2016 and above Logical Disk** (`Microsoft.Windows.Server.10.0.LogicalDisk`), and SCOM identifies **WEB01.scomlab.test** as its host.

> On the current SCOM read, the drive is **Healthy** and **available**.

The object response reported **Healthy** for Availability and Performance, **Not monitored** for Configuration and Security, and `maintenance.inMaintenance: false`. That gives the ticket a specific host, drive and state. If the ticket concerns capacity, ask for the drive’s collected free-space counter and read the samples across the incident window. [Read a performance trend](Read-a-Performance-Trend.md)

<details>
<summary>Inspect the MCP response</summary>

Selected fields from `scom_get_object` · the selected logical disk’s `object`.

```json
{
  "displayName": "C:",
  "path": "WEB01.scomlab.test",
  "isAvailable": true,
  "maintenance": {
    "inMaintenance": false
  },
  "health": {
    "state": "Healthy",
    "stateLastModified": "2026-11-21T00:47:01.227Z"
  }
}
```

</details>

## Check in the Operations console

1. Open **Monitoring → Windows Computers** and select **WEB01**. Read **Full Path Name** in the details pane to confirm the domain.

![WEB01 selected in Windows Computers with green computer, agent and operating system states](images/operations/web01-windows-inventory.png)

*Confirm the computer before following its hosted objects.*

2. Under **Microsoft Windows Server → Health Monitoring → Disk Health**, enter **WEB01** in **Look for**, choose **Find Now** and select the disk. The details pane identifies the volume as **System**, the file system as **NTFS** and the full path as `WEB01.scomlab.test\C:`.

![Logical Disk properties show C:, full path WEB01.scomlab.test\C:, volume System and file system NTFS](images/operations/web01-disk-dashboard.png)

*This is the C: drive from the ticket. The selected object’s properties distinguish it from C: drives on other hosts.*

3. To see the hosting relationship, open **Diagram View** from the computer and expand its descendants. Select **C:** and compare the logical disk class with the chat.

![Diagram View of WEB01 with its healthy C drive selected and logical disk properties below](images/operations/web01-logical-disk.png)

*The disk has a separate state and properties from its host.*

For an IIS or SQL ticket, start with the server name and ask which IIS sites or databases SCOM discovered underneath it. If the search reports incomplete coverage, inspect the affected branch before treating a missing name as an absent role.

## Full conversations

Expand a conversation to read the original operator prompts and Sol 6 replies. Times are UTC on 29 November 2026.

<details>
<summary>Which C: drive belongs to WEB01? · 12:05:17 UTC · 2 replies</summary>

**Operator · 12:05:17 UTC**

> I've got a disk ticket for WEB01. Which logical drives has SCOM actually discovered on that server?

**Sol 6 · 12:05:28 UTC**

SCOM has discovered **one logical drive** on **WEB01.scomlab.test: C:**. It reports the drive as Healthy.

I checked the server’s discovered disk inventory at **2026-11-29 12:05:26 UTC**. SCOM marked that inventory search complete, so it showed no other logical drives for WEB01 at that time. This describes what SCOM has discovered; it does not establish whether the server has other drives outside SCOM’s inventory.

**MCP calls** · `scom_find_monitoring_inventory` × 2

---

**Operator · 12:05:28 UTC**

> Check the C: drive you found. What object and class am I looking at, who hosts it, and what health is SCOM reporting now?

**Sol 6 · 12:05:34 UTC**

You’re looking at the monitored **C:** object on **WEB01.scomlab.test**. Its class is **Windows Server 2016 and above Logical Disk** (`Microsoft.Windows.Server.10.0.LogicalDisk`), and SCOM identifies **WEB01.scomlab.test** as its host.

On the current SCOM read, the drive is **Healthy** and **available**. Its Availability and Performance health branches are Healthy; Configuration and Security are **Not monitored**. It is not in maintenance mode. SCOM records the drive’s health state as last modified at **2026-11-21 00:47:01 UTC**.

**MCP calls** · `scom_get_object`

</details>

[Back to operations](Operations.md)
