# `scom_list_maintenance`

See which monitored objects are currently in maintenance and when their windows are due to end. [Check maintenance mode](Check-Maintenance-Mode.md)

## Inputs

| Argument | Required or default | Meaning |
| --- | --- | --- |
| `limit` | 25 | Maximum returned objects, 1–200. |
| `nameContains` | Omitted | Narrows the listed objects by a name substring. |
| `endingWithinHours` | Omitted | Includes windows with a scheduled end in the selected number of hours. Orders results by soonest scheduled end. |

## Example

```json
{"name":"scom_list_maintenance","arguments":{"endingWithinHours":2,"limit":5}}
```

`total` counts affected objects, including those covered by recursive maintenance. Several rows can share one window. Read `objects[].window.scheduledEndTime` for the planned end. `windowFound: false` can mean the window ended during the scan. `truncated` means more objects qualified. For retained windows on one object, use [Get timeline](Get-Timeline.md).

[Back to tools](Tools.md) · [Feature specification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/specs/006-maintenance-overview/spec.md)
