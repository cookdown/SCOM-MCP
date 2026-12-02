# `scom_get_overview`

Count open alerts visible to the connected account. [Triage active alerts](Triage-Active-Alerts.md)

## Inputs

| Argument | Required or default | Meaning |
| --- | --- | --- |
| `hours` | 24 | Whole hours (1–168) to look back for `openRaisedSince`. |

## Example

```json
{"name":"scom_get_overview","arguments":{"hours":8}}
```

Under `scomOverview.counts`, `open` includes every state except Closed (255). `openRaisedSince` counts alerts still open that were raised at or after `since`. `openError` counts open Critical alerts (SCOM severity 2) of any age.

SCOM reads the counts separately, so changes during the call can make a subtotal exceed `open`. Check `unavailable` for missing counts. To see individual open alerts, use [Find alerts](Find-Alerts.md).

[Back to tools](Tools.md) · [Feature specification](https://github.com/squaredup/cookdown-mcp-for-scom/blob/31315252f38b081eaa630a91dfb7596e1a623946/specs/021-get-scom-overview/spec.md)
