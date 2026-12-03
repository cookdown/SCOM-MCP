# Update an alert at handover

With permission to update the alert, record an agreed owner, resolution state or permanent history comment.

Enable writes when launching the host to use the alert update tool. The account still needs SCOM permission to change the alert. [Host options](Getting-Started.md#choose-host-options)

**Operator action** · [`scom_get_alert`](Get-Alert.md), [`scom_list_resolution_states`](List-Resolution-States.md), [`scom_update_alert`](Update-Alert.md)

[Read the full chats](Update-an-Alert.md#full-conversations)

## A handover in our SCOM lab

29 November 2026, 12:06–12:07 UTC. The operator wanted to leave an instruction for the next shift on a specific alert.

**Operator**

> There's an open alert on our lab alert-actions object. Find it in the queue and check the source, owner and current state so I can leave a handover.

**Sol 6 · excerpt**

> I found **“Cookdown Lab Alert Actions fixture alert”** in the open SCOM queue. It was raised on **21 November 2026 at 02:25:29 UTC**.

**Operator**

> Draft this exact history note on that alert: “Lab documentation handover: next shift to review the diagnostic task result for this source.” Show me the target and the wording before you save it. Leave the owner and state alone.

**Sol 6 · excerpt**

> **Exact history note to add:**
>
> > Lab documentation handover: next shift to review the diagnostic task result for this source.

**Operator**

> Save that exact handover note once on the alert you found. Keep the current owner and state. Then check what was recorded and what I can verify in the console. Do not repeat the write.

**Sol 6 · excerpt**

> I saved the approved note **once** on “Cookdown Lab Alert Actions fixture alert” for `Cookdown.Lab.011.AlertActions`.

SCOM returned `changed: []` and a separate history entry. The entry contained the approved text, recorded at **12:07:05.743 UTC** by **scomlab\LabAdmin**. The reread showed resolution state **New** (code 0) and no owner value. See the console History tab below to verify the entry independently.

<details>
<summary>Inspect the MCP response</summary>

Selected fields from `scom_update_alert` · the comment-only update result.

```json
{
  "changed": [],
  "historyEntry": {
    "timeModified": "2026-11-29T12:07:05.743Z",
    "modifiedBy": "scomlab\\LabAdmin",
    "comments": "Lab documentation handover: next shift to review the diagnostic task result for this source."
  }
}
```

</details>

## Try this in your management group

> I’m handing over the open alert on the server we just investigated. Show me the management group, alert title, source, raised time, owner and state so I can check I have the right one.

In a fresh chat, start with the [active queue](Triage-Active-Alerts.md) and give the server name or alert wording. Select the row before asking for a change.

> Draft one history comment with the checks we completed and the next step for the incoming shift. Show me the exact wording and wait for me to approve it.

## Review and approve an update

1. Match the alert ID and source. For an owner change, supply the exact owner text. For a state change, choose a configured resolution state. Approve the fields and exact comment together.
2. Closing a monitor-generated alert requires separate confirmation. Check the group’s alert closure setting under **Administration → Settings**. SCOM can refuse closure while the monitor is unhealthy or reset the raising monitor when the alert closes, including programmatic closure. [Microsoft’s alert closure settings](https://learn.microsoft.com/en-us/system-center/scom/manage-alert-created-by-monitor?view=sc-om-2025#changes-in-alert-closure-experience)
3. After approving a comment, check the returned history entry for the exact text. A comment-only update can have an empty list of changed fields. If submission is uncertain, check History before retrying to avoid a duplicate entry.

## Check in the console

1. In **Monitoring → Active Alerts**, double-click **Cookdown Lab Alert Actions fixture alert**. On **General**, match the source **Cookdown.Lab.011.AlertActions**. After the comment was saved, the console showed a blank owner and a **New** resolution state.

   ![General tab for the alert-actions fixture showing the matching source, blank Owner field and New resolution state](images/operations/handover-alert-properties.jpeg)

2. Open **History**. The entry at **29/11/2026 12:07** shows the same author and wording as the MCP response. The older **22/11/2026** entry is a different handover note.

   ![Alert History showing the lab handover note at 12:07 on 29 November, recorded by scomlab\LabAdmin](images/operations/handover-alert-history.jpeg)

For an approved owner or resolution-state update, compare the alert’s current fields on **General**. After an approved monitor close, check the raising monitor’s **State Change Events** in Health Explorer.

## Full conversations

Expand a conversation to read the original operator prompts and Sol 6 replies. Times are UTC on 29 November 2026.

<details>
<summary>Find the alert and draft a handover note · 12:05:17 UTC · 2 replies</summary>

**Operator · 12:05:17 UTC**

> There's an open alert on our lab alert-actions object. Find it in the queue and check the source, owner and current state so I can leave a handover.

**Sol 6 · 12:05:30 UTC**

**Handover:** The open queue contains one matching alert, **“Cookdown Lab Alert Actions fixture alert,”** on **Cookdown.Lab.011.AlertActions**. It was raised on **2026-11-21 at 02:25:29 UTC** by the **Cookdown Lab Alert Actions SDK event health** monitor.

The alert is a **Warning**, low priority, and remains **New**. SCOM returned no owner value, so no assigned owner is visible in this read. The source object is currently **Critical**, available, and outside maintenance. Its recorded health change to Critical occurred when the alert was raised.

The captured trigger was Application event **9601** from **Cookdown.Lab.AlertActions** on **LADBROKEDESKTOP** at **02:25:02 UTC**. That is the event’s logging computer; SCOM did not return a host relationship for the source object.

**MCP calls** · `scom_find_alerts` · `scom_get_alert` · `scom_get_object`

---

**Operator · 12:05:30 UTC**

> Draft this exact history note on that alert: “Lab documentation handover: next shift to review the diagnostic task result for this source.” Show me the target and the wording before you save it. Leave the owner and state alone.

**Sol 6 · 12:05:36 UTC**

**Target:** “Cookdown Lab Alert Actions fixture alert” on **Cookdown.Lab.011.AlertActions**. I confirmed the alert is still **New**; SCOM returned no owner value.

**History note to add, exactly as supplied:**

> Lab documentation handover: next shift to review the diagnostic task result for this source.

I have **not saved** the note. The update will add only this history comment; it will leave the owner and resolution state alone. Reply **“Save this note”** to approve that exact update.

**MCP calls** · `scom_get_alert`

</details>

<details>
<summary>Approve the wording and verify the saved comment · 12:06:43 UTC · 3 replies</summary>

**Operator · 12:06:43 UTC**

> There's an open alert on our lab alert-actions object. Find it in the queue and check the source, owner and current state so I can leave a handover.

**Sol 6 · 12:06:57 UTC**

I found **“Cookdown Lab Alert Actions fixture alert”** in the open SCOM queue. It was raised on **21 November 2026 at 02:25:29 UTC**.

- **Source:** `Cookdown.Lab.011.AlertActions`, raised by the *Cookdown Lab Alert Actions SDK event health* monitor. The captured trigger is Application event **9601** from `LADBROKEDESKTOP` and describes the lab monitor becoming unhealthy.
- **Owner:** No owner is recorded in the alert details.
- **Current state:** The alert is **New** (open), with **Warning** severity and **Low** priority. The source object is available, has **Critical** stored health, and is not in maintenance.

The alert description identifies it as a lab fixture kept open between runs. Its last recorded alert edit was **22 November 2026 at 20:00:36 UTC**; that edit time does not establish a new health change.

**MCP calls** · `scom_find_alerts` · `scom_get_alert` · `scom_get_object`

*Verification note.* The MCP alert detail omitted the owner field. The General tab in the console independently showed a blank Owner.

---

**Operator · 12:06:57 UTC**

> Draft this exact history note on that alert: “Lab documentation handover: next shift to review the diagnostic task result for this source.” Show me the target and the wording before you save it. Leave the owner and state alone.

**Sol 6 · 12:07:02 UTC**

**Target:** “Cookdown Lab Alert Actions fixture alert” on `Cookdown.Lab.011.AlertActions`. I verified that it is still **New** (open), with no owner recorded.

**Exact history note to add:**

> Lab documentation handover: next shift to review the diagnostic task result for this source.

I have **not saved it**. Adding the note creates a permanent alert history entry; the owner and resolution state will be left alone. Please confirm if you want me to save this exact note to this alert.

**MCP calls** · `scom_get_alert`

---

**Operator · 12:07:02 UTC**

> Save that exact handover note once on the alert you found. Keep the current owner and state. Then check what was recorded and what I can verify in the console. Do not repeat the write.

**Sol 6 · 12:07:17 UTC**

I saved the approved note **once** on “Cookdown Lab Alert Actions fixture alert” for `Cookdown.Lab.011.AlertActions`.

SCOM returned a history entry at **29 November 2026, 12:07:05 UTC**, recorded by `scomlab\LabAdmin`, with this exact text:

> Lab documentation handover: next shift to review the diagnostic task result for this source.

I then reread the alert. Its resolution state is still **New** (open). The update submitted only the comment, so no owner or state change was requested; the reread does not expose an owner value.

In the **Operations console**, open that alert and check its full history for the entry, time, author, and wording above. You can also check that the alert remains New and inspect its Owner field there. I did not repeat the write.

**MCP calls** · `scom_update_alert` · `scom_get_alert` · `scom_get_help`

</details>

[Back to operations](Operations.md)
