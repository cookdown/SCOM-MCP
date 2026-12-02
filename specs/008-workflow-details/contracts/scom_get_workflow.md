# Contract: `scom_get_workflow`

**Reader**: the implementer and the test-script author. Requirements are in the [spec](../spec.md). This page fixes the listing, the shapes and the reads.

## Listing

| Field | Value |
|---|---|
| Name | `scom_get_workflow` |
| Title | `Get one workflow` |
| Annotations | read-only, idempotent, not open-world, structured content |
| Description | Read a rule or monitor definition and pack knowledge by workflow GUID. Use scom_get_object_effective_monitoring for effective Enabled on one object. Other overridden settings are outside these reads. For usage and examples, call scom_get_help with this tool's name. |
| Input | `workflowId` (string, required): the monitor's or rule's GUID, for example an alert's `raisedBy.id`. |

The number 8,000 in the description is literal text that must equal `WorkflowKnowledgeArticle.MaximumTextLength` ([plan, Complexity Tracking](../plan.md#complexity-tracking)).

## Result

Exactly one of `workflow` or `error` is present. Null members are left out.

```jsonc
{
  "workflow": {
    "id": "<guid>",
    "kind": "monitor",                    // monitor | rule
    "monitorType": "unit",                // unit | aggregate | dependency; left out for a rule
    "name": "<workflow Name>",
    "displayName": "<workflow DisplayName>",   // left out when empty
    "description": "<workflow Description>",   // left out when empty
    "category": "ConfigurationHealth",    // Category.ToString()
    "managementPack": { "name": "<pack Name>", "displayName": "<pack DisplayName>", "version": "<pack Version>", "sealed": true },   // displayName left out when empty
    "target": { "id": "<guid>", "name": "<class Name>", "displayName": "<class DisplayName>" },   // left out when unavailable; displayName left out when empty
    "parent": { "id": "<guid>", "name": "<parent monitor Name>", "displayName": "<parent DisplayName>" },   // monitors only; left out at the top of a tree or when unavailable
    "knowledge": [                        // left out when unavailable; empty when no visible article
      {
        "type": "product",                // product: stored in a sealed pack | company: stored in an unsealed pack
        "managementPack": { "name": "<pack Name>", "displayName": "<pack DisplayName>", "version": "<pack Version>", "sealed": true },
        "language": "ENU",
        "text": "Summary\n<paragraph>\n- <list item>\n<link text> (https://example.com/article)",
        "truncated": false
      },
      {
        "type": "company",
        "managementPack": { "name": "Cookdown.Lab.Knowledge", "displayName": "Cookdown.Lab.Knowledge", "version": "1.0.0.0", "sealed": false },
        "language": "ENU",
        "text": "<title>\n<fixed phrase>",
        "truncated": false
      }
    ],
    "unavailable": [                      // left out when every read succeeded
      { "part": "parent", "reason": "<failure message>" }
    ]
  }
}
```

```json
{ "error": "No monitor or rule has ID <alert GUID>." }
```

Other `error` texts are in [research R11](../research.md#r11-input-and-errors). Which articles are kept, and in what order, is [research R6](../research.md#r6-choosing-articles). How `text` is made is [R7](../research.md#r7-maml-text) for MAML and [R8](../research.md#r8-html-text) for HTML.

## Types

New types are in Core under `Workflows/`, immutable, with no SDK types. Every member that may be null is a constructor parameter with a `null` default, so the MCP SDK's output schema does not mark it required.

| Type | Members |
|---|---|
| `WorkflowDetail` | `Id`, `Kind`, `MonitorType?`, `Name`, `DisplayName?`, `Description?`, `Category`, `ManagementPack` (`WorkflowPackRef`), `Target?` (story 007's `ObjectClassRef`), `Parent?` (`ParentMonitorRef`), `Knowledge?` (list of `WorkflowKnowledgeArticle`), `Unavailable?` (list of story 007's `UnavailablePart`); constants `UnitMonitorType = "unit"`, `AggregateMonitorType = "aggregate"`, `DependencyMonitorType = "dependency"`. `Kind` uses story 005's `AlertWorkflow.MonitorKind` and `RuleKind`. |
| `WorkflowPackRef` | `Name`, `DisplayName?`, `Version`, `Sealed` |
| `ParentMonitorRef` | `Id`, `Name`, `DisplayName?` |
| `WorkflowKnowledgeArticle` | `Type`, `ManagementPack` (`WorkflowPackRef`), `Language`, `Text`, `Truncated`; constants `ProductType = "product"`, `CompanyType = "company"`, `const int MaximumTextLength = 8000` (its one definition) |

Changed in story 007's `Core/Objects`, with no change to `scom_get_object`'s result:

| Type | Change |
|---|---|
| `UnavailablePart` | Adds the constants `Target = "target"`, `Parent = "parent"` and `Knowledge = "knowledge"`. Its summary says "a part of a detail result" instead of "a part of an object's detail". |
| `ObjectClassRef` | Its summary says "a class" instead of "one of an object's most-derived classes". The members are unchanged. |

The Host wraps the result in `WorkflowDetailResult { Workflow?, Error? }` in `Tools/WorkflowTools.cs`, as `ObjectDetailResult` does, with JSON names `workflow` and `error`.

## Adapter

`IWorkflowOperations.GetWorkflow(Guid id)` returns `WorkflowDetail?`, null when no monitor or rule has the ID. Nothing is cached. `ManagementGroupConnection.Workflows` exposes the area. Text extraction and the cap are the internal static `KnowledgeText`, in the same folder.

### SDK reads

All inside the `UseManagementGroup` callback, in this order ([research](../research.md)):

| Part | Read | Expected outcome that is not a failure |
|---|---|---|
| workflow | `Monitoring.GetMonitor(id)`, then `Monitoring.GetRule(id)`; `GetManagementPack()` on the one found | `ObjectNotFoundException` from both → null (not found) |
| `target` | `EntityTypes.GetClass(Target.Id)` | — |
| `parent` | monitors with a `ParentMonitorID` only: `Monitoring.GetMonitor(ParentMonitorID.Id)` | no `ParentMonitorID` → no `parent` and no read |
| `knowledge` | `Knowledge.GetKnowledgeArticles(new ManagementPackKnowledgeArticleCriteria("KnowledgeReferenceId = '<id>'"))`; then `GetManagementPack()` on each kept article | no rows, or none visible → empty list |

An exception in a part other than the workflow read puts that part in `unavailable`. An article that cannot be read is left out and listed under `knowledge`, and the other articles are still returned ([research R10](../research.md#r10-partial-failure-and-unreadable-articles)).
