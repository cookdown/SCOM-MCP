# Can I use Cookdown SCOM MCP with Microsoft Copilot?

Cookdown SCOM MCP 0.1.0 runs as a Windows executable. A local client starts it and exchanges MCP requests over standard input and output. Which Copilot product you use determines whether it can start the executable.

| Where you use Copilot | How to get started |
| --- | --- |
| GitHub Copilot in VS Code or GitHub Copilot CLI | Both offer local command registration. Follow the [GitHub Copilot guide](Getting-Started-with-GitHub-Copilot.md). |
| Microsoft 365 Copilot | Microsoft’s declarative-agent integration connects to a running remote MCP service. The Cookdown SCOM MCP ZIP supplies a local executable. An organization would need to provide an authenticated remote endpoint and establish which SCOM account each caller uses. [Microsoft 365 MCP plugin guide](https://learn.microsoft.com/en-us/plugins/build-mcp-plugins) |
| Microsoft Copilot Studio | Its MCP onboarding wizard takes a server URL using Streamable HTTP. A path to the Cookdown SCOM MCP executable cannot serve as that URL. Tenant administrators evaluating a hosted deployment can refer to [Copilot Studio’s MCP setup](https://learn.microsoft.com/en-us/microsoft-copilot-studio/mcp-add-existing-server-to-agent). |
| Personal Microsoft Copilot | Microsoft’s published connector list covers services such as Outlook, OneDrive and Google Drive. It gives no registration procedure for a local Cookdown SCOM MCP executable. [Personal Copilot connectors](https://support.microsoft.com/en-us/microsoft-copilot/connecting-microsoft-copilot-to-other-services) |

**Current status, 29 November 2026.** Microsoft 365 Copilot and Copilot Studio have no verified Cookdown SCOM MCP deployment in Fast Lab. Network-hosted access is on the project roadmap. A useful first proof for a hosted integration would be a read-only connection from two differently scoped accounts, showing the intended SCOM identity and visible scope for each caller. [Roadmap](Roadmap.md) · [Request an integration](Contributing.md)

For an installation you can try with the current package, choose a local Windows client in [Getting Started](Getting-Started.md).
