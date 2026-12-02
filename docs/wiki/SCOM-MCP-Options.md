# SCOM MCP options

Cookdown SCOM MCP connects a local Windows client to SCOM through the SDK. It uses the launching Windows identity or a configured SCOM account. SQL warehouse history uses a separate permission check. Start with the [setup guide](Cookdown-MCP-for-SCOM.md) or try an [operator walkthrough](Operations.md).

## Other community tools

These community projects publish their SCOM implementations. The links point to the revisions described here. If you maintain or use another project, tell us which SCOM task it handles and share a link to its source. [Suggest a community tool](https://github.com/cookdown/SCOM-MCP/issues/new?template=feedback.md)

| Option | Data and identity | Workflows and changes |
| --- | --- | --- |
| Ahmed Elshawa's SCOM MCP server | A read-only collector publishes snapshots to an IIS-hosted SQLite store. Entra grants control who can publish and read. | Inventory, capacity and health as of the last collection, with a separate worker path for a current-state check on one known object. [Pinned source](https://github.com/AhmedElshawa/scom-mcp-server/tree/247f80e2ca8e5bdf0f3c9a3780f0e73606f8b861) |
| AIOps MCP Server | Stdio or HTTP. SCOM tools use WinRM and a restricted PowerShell endpoint. The deployment guide assigns the service account the SCOM Read-Only Operator role. | Alert details, inventory, health and performance. The default alert query selects state 0 (New). [Pinned tools](https://github.com/myilmazbm/aiops-mcp-server/blob/0012975ad3afad1d6791cc511089243c5e40294e/src/AiOps.Mcp/Tools/Scom/ScomTools.cs) · [Deployment](https://github.com/myilmazbm/aiops-mcp-server/blob/0012975ad3afad1d6791cc511089243c5e40294e/deploy/README.md) |
| Operations Manager REST sample | A Python stdio server holds a SCOM Web Console REST session for the supplied account. | Queries alerts and monitors and can create a dashboard. [Pinned source](https://github.com/vyomnagrani/mcpserver-opsmanager/blob/913d375353d03ae7d306e7714bbaaf1d8e6de067/server.py) · [Matching fork](https://github.com/sayeedmaster/mcpserver-opsmanager/tree/913d375353d03ae7d306e7714bbaaf1d8e6de067) |
| NOC MCP chatbot | A stdio process queries either configured SCOM site using PowerShell over WinRM and a shared account. | Reads alerts, inventory, health and management packs. [Pinned SCOM tools](https://github.com/elibarkate-cmd/noc-mcp-chatbot/blob/86f55c538d7b7c3b55edc007f6de9cd4d642aecf/mcp-scom-server.py) |

## What to check in your management group

- **Alert scope.** Include an older open alert in a custom state and a recent closed alert. Compare “all active alerts” with “alerts raised this shift” in the console. [Alert triage walkthrough](Triage-Active-Alerts.md)
- **Identity and freshness.** Try two differently scoped accounts. Check which alerts each can see and when a newly raised alert first appears.
- **Writes.** In a lab, preview the target and inputs, check what approval the tool requires, and verify the outcome in SCOM. [Action walkthrough](Preview-an-Alert-Action.md)
