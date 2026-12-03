# Working on the user wiki

Operators start at the [Cookdown SCOM MCP operator guide](https://github.com/cookdown/SCOM-MCP/wiki/Home). To improve a page, edit it in the [GitHub wiki](https://github.com/cookdown/SCOM-MCP/wiki), which is the only copy of the operator guide. We also welcome feedback about a walkthrough, a missing step or a community tool. [Share feedback](https://github.com/cookdown/SCOM-MCP/issues/new?template=feedback.md) · [Pull request template](../.github/PULL_REQUEST_TEMPLATE.md)

## Add a page

| Page | Template | Example |
| --- | --- | --- |
| Operator walkthrough | [Operation template](operations/Operation-Template.md) | [Review recently raised alerts](https://github.com/cookdown/SCOM-MCP/wiki/Review-Recent-Alerts) |
| Tool reference | [Tool template](tools/Tool-Template.md) | [List recent alerts](https://github.com/cookdown/SCOM-MCP/wiki/List-Recent-Alerts) |
| Community connection option | [Option template](scom-mcp-options/Option-Template.md) | [Other community tools](https://github.com/cookdown/SCOM-MCP/wiki/SCOM-MCP-Options#other-community-tools) |

Copy the template into a new wiki page, replace the prompts and give the page a unique, hyphenated name. Link it from [Operations](https://github.com/cookdown/SCOM-MCP/wiki/Operations), [Tools](https://github.com/cookdown/SCOM-MCP/wiki/Tools) or [SCOM MCP options](https://github.com/cookdown/SCOM-MCP/wiki/SCOM-MCP-Options). Add new sections to the [sidebar](https://github.com/cookdown/SCOM-MCP/wiki/_Sidebar).

Use relative Markdown links between pages and preserve heading fragments when linking to a specific step. For source code or specifications, use a GitHub permalink to the revision you checked.

Check tool names, arguments and effects against the [host tools and bundled help](../src/CookdownCommunity.Scom.Mcp.Host/Tools). Use portable examples and keep lab run captures local. For writes, describe what the operator approves and how to verify the outcome. For [troubleshooting](https://github.com/cookdown/SCOM-MCP/wiki/Troubleshooting), start with the symptom and give a check and a fix.

## Add screenshots

Save console screenshots under `images/operations/` in the wiki repository and check the crop for identifying details. Place each image beside the relevant step with alt text describing what the operator should see. Add the page and images in the same wiki edit. [Example walkthrough](https://github.com/cookdown/SCOM-MCP/wiki/Review-Recent-Alerts) · [Wiki publication plan](../docs/migration-plan.md#github-wiki-staging-and-public-launch)
