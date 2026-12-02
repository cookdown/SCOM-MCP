# SCOM MCP options

Choose a connection by asking whose SCOM permissions apply, when the data was read and which operations can change SCOM. Cookdown has [operator walkthroughs](Operations.md). The other entries summarise the linked source revisions and vendor documentation reviewed on 24 November 2026.

## Direct connections and SCOM-specific servers

| Option | Data and identity | Workflows and changes |
| --- | --- | --- |
| [Cookdown MCP for SCOM](Cookdown-MCP-for-SCOM.md) | A local Windows stdio host reads SCOM through the SDK using the launching Windows identity or a configured domain account. SQL applies independent warehouse permissions. | Investigate alerts, health, maintenance and performance by default. A write-enabled host can update one alert or run an approved action. [Tools](Tools.md) |
| Silect MCP Server | Silect describes live SCOM access, OAuth and SCOM role enforcement. Verify how a caller maps to a SCOM identity in your deployment. | The vendor lists alert investigation, maintenance changes, agent installation and removal, and override edits. [Vendor tool listing](https://silect.com/silect-mcp-server/) |
| Ahmed Elshawa's SCOM MCP server | A read-only collector publishes snapshots to an IIS-hosted SQLite store. Entra grants control who can publish and read. | Inventory, capacity and health as of the last collection, with a separate worker path for a current-state check on one known object. [Pinned source](https://github.com/AhmedElshawa/scom-mcp-server/tree/247f80e2ca8e5bdf0f3c9a3780f0e73606f8b861) |
| AIOps MCP Server | Stdio or HTTP. SCOM tools use WinRM and a restricted PowerShell endpoint. The deployment guide assigns the service account the SCOM Read-Only Operator role. | Alert details, inventory, health and performance. The default alert query selects state 0 (New). [Pinned tools](https://github.com/myilmazbm/aiops-mcp-server/blob/0012975ad3afad1d6791cc511089243c5e40294e/src/AiOps.Mcp/Tools/Scom/ScomTools.cs) · [Deployment](https://github.com/myilmazbm/aiops-mcp-server/blob/0012975ad3afad1d6791cc511089243c5e40294e/deploy/README.md) |
| Operations Manager REST sample | A Python stdio server holds a SCOM Web Console REST session for the supplied account. | Queries alerts and monitors and can create a dashboard. [Pinned source](https://github.com/vyomnagrani/mcpserver-opsmanager/blob/913d375353d03ae7d306e7714bbaaf1d8e6de067/server.py) · [Matching fork](https://github.com/sayeedmaster/mcpserver-opsmanager/tree/913d375353d03ae7d306e7714bbaaf1d8e6de067) |
| NOC MCP chatbot | A stdio process queries either configured SCOM site using PowerShell over WinRM and a shared account. | Reads alerts, inventory, health and management packs. [Pinned SCOM tools](https://github.com/elibarkate-cmd/noc-mcp-chatbot/blob/86f55c538d7b7c3b55edc007f6de9cd4d642aecf/mcp-scom-server.py) |
| OpsLogix SCOM-MCP-Server | Deployment and effective identity are undocumented in the cited revision. | The announcement names alerts, events and metrics. Tool behaviour and write access are unspecified. [Pinned announcement](https://github.com/opslogix/SCOM-MCP-Server/tree/941defbaeac1b4681ee1475db8b1ced4a330770f) |
| Beacon service desk example | Python example using a short-lived credential and the SCOM Web Console REST API. | Demonstrates one alert query that defaults to state 0 (New). [Integration guide, section 14](https://www.beaconwake.com/service-desk-integration-guide.html) |

## Access through a platform

These routes combine the platform's MCP interface with its SCOM integration. Confirm the workflows available in your tenant.

| Platform | Route and permissions |
| --- | --- |
| SquaredUp Cloud | MCP uses the caller's SquaredUp permissions. The SCOM plugin reads alerts, health and metrics through a Windows relay using its computer or service account. MCP can also edit SquaredUp dashboards. [MCP documentation](https://docs.squaredup.com/ai-features/squaredup-mcp) · [SCOM plugin](https://docs.squaredup.com/data-sources/scom-plugin) |
| BigPanda Biggy | MCP exposes Biggy under the caller's platform permissions. Its SCOM integration reads alerts, health and counters through Web Console REST using a dedicated SCOM Read-Only Operator account. [AI clients](https://docs.bigpanda.io/en/ai-clients) · [SCOM integration](https://docs.bigpanda.io/en/observability-integrations) |

## Compare in a trial

- **Alert scope.** Include an older open alert in a custom state and a recent closed alert. Compare “all active alerts” with “alerts raised this shift” in the console. [Alert triage walkthrough](Triage-Active-Alerts.md)
- **Identity and freshness.** Try two differently scoped accounts. Check which alerts each can see and when a newly raised alert first appears.
- **Writes.** In a lab, preview the target and inputs, check what approval the tool requires, and verify the outcome in SCOM. [Action walkthrough](Preview-an-Alert-Action.md)
