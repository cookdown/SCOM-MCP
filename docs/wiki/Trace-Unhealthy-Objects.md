# Trace an unhealthy object or group member

DC01 has a yellow icon in Windows Computers. Find out which monitor turned yellow and whether another member of the Windows computer group needs the same investigation.

**Read-only** · [`scom_find_monitoring_inventory`](Find-Monitoring-Inventory.md) · [`scom_get_object`](Get-Object.md) · [`scom_get_object_health_tree`](Get-Object-Health-Tree.md) · [`scom_get_workflow`](Get-Workflow.md) · [`scom_get_timeline`](Get-Timeline.md) · [`scom_get_group_health`](Get-Group-Health.md)

[Read the full chat](Trace-Unhealthy-Objects.md#full-conversations)

## Start with the yellow computer

*Our SCOM lab · 29 November 2026, 12:05 UTC · Sol 6 with Cookdown SCOM MCP*

**Operator**

> DC01 is showing a warning in Windows Computers. Can you find that computer and check its current health?

**Sol 6 · excerpt**

> I found **DC01.scomlab.test** in Windows Computers. At the SCOM read on **29 November 2026 at 12:05:45 UTC**, its stored health was **Warning**. The computer was available and was not in maintenance.

> The computer’s Availability, Performance, and Security health categories were healthy. Its overall health last changed to Warning on **16 November 2026 at 22:55:57 UTC**.

![DC01.scomlab.test is Warning while the Agent and Windows Operating System columns are Healthy](images/operations/dc01-windows-computers.png)

*In Windows Computers the overall state is yellow. The separate agent and OS columns narrow down where to look next.*

## Find the monitor to open

**Operator**

> Follow its unhealthy monitors down to the leaf. Which monitor would you open in Health Explorer, and did SCOM give you the whole path?

**Sol 6 · excerpt**

> In Health Explorer, I would open **Network Adapters DNS Servers Monitor** on DC01’s **Active Directory domain controller role**. It is the deepest unhealthy monitor SCOM reported, and its state is Warning.

> The path is: **DC01.scomlab.test Entity Health → Configuration → Windows Computer Role Health Rollup → DC01 role Configuration → Network Adapters DNS Servers Monitor**.

The returned `objectHealthTree` contained one five-node path with `end: deepest` and `complete: true`. The Windows Computer Role Health Rollup led from the computer to its domain controller role. The final node on that role was a unit monitor. Its knowledge describes a DNS-server reachability check. Open the state-change context before assigning a cause.

<details>
<summary>Inspect the MCP response</summary>

Selected fields from `scom_get_object_health_tree` · the final node in `objectHealthTree.nodes`.

```json
{
  "monitor": {
    "name": "Microsoft.Windows.Server.2016.AD.Configuration.NetworkAdapters.DNS.Monitor",
    "displayName": "Network Adapters DNS Servers Monitor",
    "kind": "unit"
  },
  "state": "Warning"
}
```

</details>

## Check in the Operations console

In **Monitoring → Windows Computers**, select **DC01.scomlab.test**, then open **Health Explorer**. Expand **Configuration → Windows Computer Role Health Rollup**, then the domain controller role’s **Configuration**. Select **Network Adapters DNS Servers Monitor**. Read **Knowledge** for the test it runs and **State Change Events** for the evidence recorded at the transition.

![DC01 Health Explorer expanded to Network Adapters DNS Servers Monitor below the domain controller role, with its Knowledge tab open](images/operations/dc01-health-explorer.jpeg)

*Follow the warning across the role rollup to the monitor that contributed it.*

Select the Warning transition at **16 November, 22:55**. Its recorded context named one adapter and a configured threshold of two available DNS servers. It listed **127.0.0.1** under **Responding to pings**. The directory team can now compare the DNS servers configured on DC01’s adapter with the expected redundancy.

![Warning transition for the DNS monitor with one adapter, a threshold of two, and 127.0.0.1 responding](images/operations/dc01-dns-state-change.jpeg)

*The recorded threshold explains how the monitor could warn while a DNS server was responding.*

## Check the rest of the Windows computer group

For this extra comparison we copied the group row from an **Operations Manager Shell** connected to our SCOM lab. The group-health tool takes the group’s ID. Looking up its display name supplies the value without having to remember it. Paste the returned row into the existing chat along with your follow-up.

```powershell
Get-SCOMGroup -DisplayName 'All Windows Computers' | Select-Object DisplayName, Id
```

**Operator · follow-up excerpt**

> Which direct members should I check first, and does DC01 show the same warning there?

**Sol 6 · excerpt**

> **Check DC01.scomlab.test first.** It is the only unhealthy direct member of **All Windows Computers**: 1 of 10 members is Warning, 9 are healthy, and none are Error or unavailable. No direct member is in maintenance. The member list was not truncated.

A nested group counts as one direct member. When another group has nested members or a different rollup policy, open the member’s own health tree to see which monitored object contributes its state.

## Full conversations

Expand a conversation to read the original operator prompts and Sol 6 replies. Times are UTC on 29 November 2026.

<details>
<summary>Which monitor turned DC01 yellow, and is another Windows computer affected? · 12:05:34 UTC · 3 replies</summary>

**Operator · 12:05:34 UTC**

> DC01 is showing a warning in Windows Computers. Can you find that computer and check its current health?

**Sol 6 · 12:05:56 UTC**

I found **DC01.scomlab.test** in Windows Computers. At the SCOM read on **29 November 2026 at 12:05:45 UTC**, its stored health was **Warning**. The computer was available and was not in maintenance.

The warning comes from **Configuration** health on DC01’s Active Directory domain controller role. The deepest warning in the health tree is **Network Adapters DNS Servers Monitor**. That monitor checks whether the DNS servers configured on the network adapters respond to ping requests. SCOM shows the monitor’s warning state; it does not establish whether a DNS server, an adapter, or connectivity caused it.

The computer’s Availability, Performance, and Security health categories were healthy. Its overall health last changed to Warning on **16 November 2026 at 22:55:57 UTC**.

**MCP calls** · `scom_find_monitoring_inventory` · `scom_get_object` × 2 · `scom_get_object_health_tree` · `scom_get_timeline` · `scom_get_workflow`

---

**Operator · 12:05:56 UTC**

> Follow its unhealthy monitors down to the leaf. Which monitor would you open in Health Explorer, and did SCOM give you the whole path?

**Sol 6 · 12:06:02 UTC**

In Health Explorer, I would open **Network Adapters DNS Servers Monitor** on DC01’s **Active Directory domain controller role**. It is the deepest unhealthy monitor SCOM reported, and its state is Warning.

The path is: **DC01.scomlab.test Entity Health → Configuration → Windows Computer Role Health Rollup → DC01 role Configuration → Network Adapters DNS Servers Monitor**. SCOM marked the health tree **complete** at **29 November 2026, 12:06:00 UTC**. It reported one unhealthy path ending at that unit monitor, with no cut or missing branch in the result. That confirms the full *unhealthy monitor path* was returned; it does not by itself identify the underlying DNS or network fault.

**MCP calls** · `scom_get_object_health_tree`

---

**Operator · 12:06:02 UTC**

> I copied this group from Operations Manager Shell: All Windows Computers (6f7e3306-beeb-2996-3795-7c1eafb925b8). Which direct members should I check first, and does DC01 show the same warning there?

**Sol 6 · 12:06:09 UTC**

**Check DC01.scomlab.test first.** It is the only unhealthy direct member of **All Windows Computers**: 1 of 10 members is Warning, 9 are healthy, and none are Error or unavailable. No direct member is in maintenance. The member list was not truncated.

Yes, DC01 shows the **same Warning state** in the group that we saw on the computer object. Its listed state last changed on **16 November 2026 at 22:55:57 UTC**. The group’s own health is also Warning, but the member view alone does not prove how the group’s health is calculated. DC01’s warning path leads to the **Network Adapters DNS Servers Monitor** on its domain controller role.

**MCP calls** · `scom_get_group_health` · `scom_get_object`

</details>

[Back to operations](Operations.md)
