# `scom_get_workflow`

Read the management-pack definition and available knowledge for one rule or monitor. [Investigate an alert](Investigate-an-Alert.md)

## Inputs

| Argument | Required or default | Meaning |
| --- | --- | --- |
| `workflowId` | Required | Rule or monitor GUID, such as `alert.raisedBy.id`. |

## Example

```json
{"name":"scom_get_workflow","arguments":{"workflowId":"11111111-1111-4111-8111-111111111111"}}
```

`workflow` identifies the kind, target class, pack and version. A monitor can also identify its parent. Product and company knowledge articles are capped at 8,000 characters each. Check each article’s `truncated` flag and `workflow.unavailable` for failed reads. To check whether the workflow is enabled on a specific object, use [Get effective monitoring](Get-Object-Effective-Monitoring.md).

[Back to tools](Tools.md) · [Feature specification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/specs/008-workflow-details/spec.md)
