# Working on the user wiki

Operators start at the [Cookdown MCP for SCOM wiki](https://github.com/squaredup/cookdown-mcp-for-scom/wiki). To update an existing page, open it in the wiki, choose **Edit**, make the change and select **Save Page**. This folder holds the templates for new pages.

## Add a page

| Page | Template | Example |
| --- | --- | --- |
| Operator walkthrough | [Operation template](operations/Operation-Template.md) | [Review recently raised alerts](https://github.com/squaredup/cookdown-mcp-for-scom/wiki/Review-Recent-Alerts) |
| Tool reference | [Tool template](tools/Tool-Template.md) | [List recent alerts](https://github.com/squaredup/cookdown-mcp-for-scom/wiki/List-Recent-Alerts) |
| Connection option | [Option template](scom-mcp-options/Option-Template.md) | [Cookdown MCP for SCOM](https://github.com/squaredup/cookdown-mcp-for-scom/wiki/Cookdown-MCP-for-SCOM) |

Choose **New Page** in the wiki and copy in the template's raw Markdown. Replace the prompts and give the page a unique, hyphenated name. Link it from [Operations](https://github.com/squaredup/cookdown-mcp-for-scom/wiki/Operations), [Tools](https://github.com/squaredup/cookdown-mcp-for-scom/wiki/Tools) or [SCOM MCP options](https://github.com/squaredup/cookdown-mcp-for-scom/wiki/SCOM-MCP-Options). Add new sections to the wiki sidebar.

Use the published wiki URL for page links and preserve heading fragments when linking to a specific step. For source code or specifications, use a GitHub permalink to the revision you checked.

Check tool names, arguments and effects against the [host tools and bundled help](../src/CookdownCommunity.Scom.Mcp.Host/Tools). Use portable examples and keep lab run captures local. For writes, describe what the operator approves and how to verify the outcome. For [troubleshooting](https://github.com/squaredup/cookdown-mcp-for-scom/wiki/Troubleshooting), start with the symptom and give a check and a fix.

## Edit locally and add screenshots

Clone the wiki to edit several pages together or add screenshots.

```shell
git clone https://github.com/squaredup/cookdown-mcp-for-scom.wiki.git
```

Keep page Markdown and `_Sidebar.md` in the root of the wiki clone. Save console screenshots in `images/operations/` and check the crop for identifying details. Place each image beside the relevant step with alt text describing what the operator should see. The [recent alerts walkthrough](https://github.com/squaredup/cookdown-mcp-for-scom/wiki/Review-Recent-Alerts) shows an example.

Commit the pages and images together and push to the wiki's default branch. Follow the links from Home and the sidebar, and check that the published walkthroughs display their screenshots and give the correct console paths. [GitHub wiki editing guide](https://docs.github.com/en/communities/documenting-your-project-with-wikis/adding-or-editing-wiki-pages) · [Links and images in wikis](https://docs.github.com/en/communities/documenting-your-project-with-wikis/editing-wiki-content)
