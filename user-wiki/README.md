# Working on the user wiki

Operators start at the [Cookdown SCOM MCP operator guide](../docs/wiki/Home.md). To improve a page, edit it under `docs/wiki/` and open a pull request. We also welcome feedback about a walkthrough, a missing step or a community tool. [Share feedback](https://github.com/cookdown/SCOM-MCP/issues/new?template=feedback.md) · [Pull request template](../.github/PULL_REQUEST_TEMPLATE.md)

## Add a page

| Page | Template | Example |
| --- | --- | --- |
| Operator walkthrough | [Operation template](operations/Operation-Template.md) | [Review recently raised alerts](../docs/wiki/Review-Recent-Alerts.md) |
| Tool reference | [Tool template](tools/Tool-Template.md) | [List recent alerts](../docs/wiki/List-Recent-Alerts.md) |
| Community connection option | [Option template](scom-mcp-options/Option-Template.md) | [Other community tools](../docs/wiki/SCOM-MCP-Options.md#other-community-tools) |

Copy the template into `docs/wiki/`, replace the prompts and give the page a unique, hyphenated name. Link it from [Operations](../docs/wiki/Operations.md), [Tools](../docs/wiki/Tools.md) or [SCOM MCP options](../docs/wiki/SCOM-MCP-Options.md). Add new sections to the [sidebar](../docs/wiki/_Sidebar.md).

Use relative Markdown links between pages and preserve heading fragments when linking to a specific step. For source code or specifications, use a GitHub permalink to the revision you checked.

Check tool names, arguments and effects against the [host tools and bundled help](../src/CookdownCommunity.Scom.Mcp.Host/Tools). Use portable examples and keep lab run captures local. For writes, describe what the operator approves and how to verify the outcome. For [troubleshooting](../docs/wiki/Troubleshooting.md), start with the symptom and give a check and a fix.

## Add screenshots

Save console screenshots in `docs/wiki/images/operations/` and check the crop for identifying details. Place each image beside the relevant step with alt text describing what the operator should see. Include the page and images in the same pull request. [Example walkthrough](../docs/wiki/Review-Recent-Alerts.md) · [Wiki publication plan](../docs/migration-plan.md#github-wiki-staging-and-public-launch)
