# Check monitoring and overrides

An engineer wants to know why a process-monitoring rule is enabled on SCOM01 when its default is disabled. Find the Health Service instance, check the effective Enabled value and identify the pack that supplied it.

**Read-only** · [`scom_find_monitoring_inventory`](Find-Monitoring-Inventory.md) · [`scom_get_management_group_status`](Get-Management-Group-Status.md) · [`scom_get_object`](Get-Object.md) · [`scom_get_object_effective_monitoring`](Get-Object-Effective-Monitoring.md) · [`scom_find_management_packs`](Find-Management-Packs.md) · [`scom_get_workflow`](Get-Workflow.md)

[Read the full chats](Check-Monitoring-and-Overrides.md#full-conversations)

## Choose the Health Service on SCOM01

*Our SCOM lab · 29 November 2026, 12:05 UTC · Sol 6 with Cookdown SCOM MCP*

**Operator**

> I want to check how the monitoring agent on SCOM01 is configured. Can you find the Health Service on that server, as distinct from its watcher?

**Sol 6 · excerpt**

> I found the **Health Service for SCOM01.scomlab.test**. SCOM lists it as a *Root Management Server Emulator*, with the qualified name `Microsoft.SystemCenter.HealthService:SCOM01.scomlab.test`. It is hosted by the SCOM01 computer and is the Health Service object used for the monitoring configuration check.

> I also found a separate **Health Service Watcher (Collection Management Server)** for SCOM01.

## Check which override wins

**Operator**

> Which rules or monitors have an Enabled override for that Health Service? Pick a clear example and tell me the default, effective setting, and the management pack responsible. How much of the result did you check?

**Sol 6 · excerpt**

> A clear example is **Process Monitoring: Process Health State Subscription**: its default Enabled value is **false**, its effective value on this Health Service is **true**, and the responsible pack is `Microsoft.Windows.Server.2016.ProcessPortMonitoring`.

> I checked the returned **200 of 368** workflows. SCOM orders overridden workflows first, and its full-workflow count reports **eight overrides**, all eight of which were in those 200 rows.

Three rows from `scom_get_object_effective_monitoring` show how to read the result for this Health Service.

| Rule or monitor | Default value | Winning value | Effective on SCOM01 |
| --- | --- | --- | --- |
| Process Monitoring: Process Health State Subscription | `false` | `true` | Enabled |
| Agent processor utilization | `onEssentialMonitoring` | `false` | Disabled |
| Operational Data Reporting submission failed | `onEssentialMonitoring` | `onStandardMonitoring` | Unknown |

In the third row, the MCP returned `unknownReason: monitoringLevel`. Across all 368 workflows it established 290 enabled and 76 disabled, with two unresolved. The result describes configuration. To establish whether a rule collected data, check its samples or events separately.

## Identify the installed pack and the rule definition

In a second chat the operator named the rule from the first investigation and asked for the installed pack version.

*Our SCOM lab · 29 November 2026, 12:07 UTC · Sol 6 with Cookdown SCOM MCP*

**Operator**

> On SCOM01's Health Service, which management pack supplied the Enabled override for Process Monitoring: Process Health State Subscription? Can you check the installed management pack list for its full name and version?

**Sol 6 · excerpt**

> The **Enabled override** for **Process Monitoring: Process Health State Subscription** on SCOM01’s Health Service came from the sealed management pack **Windows Server 2016 and above Process and Port Monitoring**. The installed management pack list reports **version 10.1.2.2**.

**Operator**

> Open the rule definition as well. What does it target, which management pack and version actually defines the rule, and what does the available knowledge say it does? I want to distinguish the pack defining the rule from the pack overriding it.

**Sol 6 · excerpt**

> The rule **Process Monitoring: Process Health State Subscription** targets the **Health Service** class. It is defined by **Windows Server 2016 and above Process and Port Monitoring**, version **10.1.2.2**.

> The available English product knowledge says the rule saves **Process and Port Health State** information to the SCOM data warehouse.

Open **Administration → Management Packs → Installed Management Packs**. Double-click **Windows Server 2016 and above Process and Port Monitoring** and compare its internal name and installed version.

![Management Pack Properties showing Microsoft.Windows.Server.2016.ProcessPortMonitoring and installed version 10.1.2.2](images/operations/process-port-monitoring-pack.jpeg)

*The installed pack matches the pack that defines the rule and supplies the winning override.*

<details>
<summary>Inspect the MCP response</summary>

Selected fields from `scom_get_object_effective_monitoring` · the process health subscription rule in `effectiveMonitoring.workflows`.

```json
{
  "displayName": "Process Monitoring: Process Health State Subscription",
  "defaultValue": "false",
  "effectiveValue": "true",
  "effective": "enabled",
  "override": {
    "name": "ProcessHealthStateSubscriptionDwhEnabledOverride",
    "managementPack": {
      "name": "Microsoft.Windows.Server.2016.ProcessPortMonitoring",
      "sealed": true
    }
  }
}
```

</details>

## Check in the Operations console

Open **Authoring → Management Pack Objects → Rules**. Look for **Process Monitoring: Process Health State Subscription** and open its overrides. Match the Enabled parameter, the target scope and the management pack. Open the monitor under **Monitors** when investigating a monitor such as **Agent processor utilization**.

The same Health Service also had two lab rules with opposite instance overrides. In the SCOM01 overrides view, follow **Override Target** and **Scope** across each row before reading its Enabled value.

![Two SCOM01 Health Service rule overrides with object scope and opposite Enabled values](images/operations/scom01-enabled-overrides.png)

*The two rows apply to different rules on the same object. Each rule has its own effective setting.*

## Full conversations

Expand a conversation to read the original operator prompts and Sol 6 replies. Times are UTC on 29 November 2026.

<details>
<summary>Which Enabled override applies to SCOM01’s Health Service? · 12:05:56 UTC · 2 replies</summary>

**Operator · 12:05:56 UTC**

> I want to check how the monitoring agent on SCOM01 is configured. Can you find the Health Service on that server, as distinct from its watcher?

**Sol 6 · 12:06:20 UTC**

I found the **Health Service for SCOM01.scomlab.test**. SCOM lists it as a *Root Management Server Emulator*, with the qualified name `Microsoft.SystemCenter.HealthService:SCOM01.scomlab.test`. It is hosted by the SCOM01 computer and is the Health Service object used for the monitoring configuration check.

At the time of the read, it was available, healthy, and outside maintenance. SCOM reported version **10.22.12369.0**. Its effective monitoring has **368 workflows**: 290 enabled, 76 disabled, and 2 whose enabled state could not be resolved. Eight have overrides. Those counts cover the workflows; the returned detail was capped at 200 rows, and thresholds and intervals were not verified.

I also found a separate **Health Service Watcher (Collection Management Server)** for SCOM01. It belongs to a watcher group and was healthy. Its configuration is distinct from the Health Service configuration above.

**MCP calls** · `scom_find_monitoring_inventory` × 3 · `scom_get_object` × 2 · `scom_get_management_group_status` · `scom_get_object_effective_monitoring`

---

**Operator · 12:06:20 UTC**

> Which rules or monitors have an Enabled override for that Health Service? Pick a clear example and tell me the default, effective setting, and the management pack responsible. How much of the result did you check?

**Sol 6 · 12:06:29 UTC**

For **SCOM01’s Health Service**, SCOM found **eight workflows with an Enabled override**:

- **Enabled:** three Process Monitoring subscription rules (health state, network port, and performance metric). Their overrides come from `Microsoft.Windows.Server.2016.ProcessPortMonitoring`.
- **Disabled:** the *Agent processor utilization* monitor, overridden by `Microsoft.SystemCenter.2007`.
- **Lab rules:** one enabled and one disabled for the selected instance, overridden by `Cookdown.Lab.Story019.EffectiveMonitoring`.
- **Unresolved:** *Operational Data Reporting submission failed* and *Health Service Credentials Not Found*. Their overrides come from `Microsoft.SystemCenter.OperationsManager.Internal`, but SCOM returned monitoring-level values, so I cannot call their effective state enabled or disabled.

A clear example is **Process Monitoring: Process Health State Subscription**: its default Enabled value is **false**, its effective value on this Health Service is **true**, and the responsible pack is `Microsoft.Windows.Server.2016.ProcessPortMonitoring`.

I checked the returned **200 of 368** workflows. SCOM orders overridden workflows first, and its full-workflow count reports **eight overrides**, all eight of which were in those 200 rows.

**MCP calls** · `scom_get_object_effective_monitoring`

</details>

<details>
<summary>Which installed pack defines the rule and its override? · 12:07:57 UTC · 2 replies</summary>

**Operator · 12:07:57 UTC**

> On SCOM01's Health Service, which management pack supplied the Enabled override for Process Monitoring: Process Health State Subscription? Can you check the installed management pack list for its full name and version?

**Sol 6 · 12:08:20 UTC**

The **Enabled override** for **Process Monitoring: Process Health State Subscription** on SCOM01’s Health Service came from the sealed management pack **Windows Server 2016 and above Process and Port Monitoring**. The installed management pack list reports **version 10.1.2.2**.

SCOM shows the rule’s default Enabled value as **false** and its effective value on this object as **true**, with the winning override supplied by that pack. The installed pack search returned one exact match.

**MCP calls** · `scom_find_monitoring_inventory` × 3 · `scom_get_object_effective_monitoring` · `scom_find_management_packs`

---

**Operator · 12:08:20 UTC**

> Open the rule definition as well. What does it target, which management pack and version actually defines the rule, and what does the available knowledge say it does? I want to distinguish the pack defining the rule from the pack overriding it.

**Sol 6 · 12:08:27 UTC**

The rule **Process Monitoring: Process Health State Subscription** targets the **Health Service** class. It is defined by **Windows Server 2016 and above Process and Port Monitoring**, version **10.1.2.2**. That is also the pack that supplies the winning **Enabled** override on SCOM01’s Health Service: the rule and override are distinct items, but they come from the **same pack**.

The available English product knowledge says the rule saves **Process and Port Health State** information to the SCOM data warehouse. It says collection requires **“Process and Port Monitoring: Health State Collection”** to be enabled. The rule description gives a slightly different prerequisite name, **“Process Monitoring: Health State Collection.”** The knowledge entry was returned in full; I have not checked that prerequisite rule’s effective setting.

**MCP calls** · `scom_get_workflow`

</details>

[Back to operations](Operations.md)
