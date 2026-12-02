# Proof: explain one workflow (story 008)

**Reader**: the developer, or the agent running the build, who needs to use `scom_get_workflow` or re-run its tests. The [spec](spec.md) holds the domain handoff and the out-of-scope list.

## What you can now do

From an MCP client, call `scom_get_workflow` with one monitor's or rule's GUID, for example an alert's `raisedBy.id`. The result says what the console's monitor and rule properties show:

- what the workflow is: its kind (`monitor` or `rule`), for a monitor its type (`unit`, `aggregate` or `dependency`), its name, display name, description and category;
- its management pack, with the pack's version and whether it is sealed;
- the class it targets and, for a monitor, its parent monitor;
- its product and company knowledge as plain text, in English when there is any. Each article is at most 8,000 characters, with `truncated` true when cut. An article in a sealed pack is `product`, one in an unsealed pack is `company`.

A part SCOM could not read is left out and listed in `unavailable` with the reason. A GUID that is no monitor or rule returns `error: "No monitor or rule has ID <id>."`. See [the tool contract](contracts/scom_get_workflow.md).

## Setup

1. Have story 005's `tests/fixtures/local/expected-alert-details.json` in place.
2. Run the knowledge fixture once, a lab write ([quickstart step 1](quickstart.md#step-1-the-knowledge-fixture-lab-write-l3)). It writes `tests/fixtures/local/expected-workflow-details.json` ([criteria and format](../../tests/fixtures/README.md#workflow-details)).
3. Use the MCP test profile `test-lab-mcp` from story 002.

## Run it

Follow the [quickstart](quickstart.md):

```powershell
dotnet build -c Release
pwsh specs/008-workflow-details/tests/test-workflow-details-happy.ps1 -Profile test-lab-mcp
pwsh specs/008-workflow-details/tests/test-workflow-details-not-found.ps1 -Profile test-lab-mcp
```

The scripts need PowerShell 7.5 or later.

## Coverage limits

These were not exercised by the two checks:

- an aggregate or dependency monitor, and a monitor with no parent;
- a workflow with no visible knowledge, and one whose articles are all in a language other than English;
- an article in an English variant other than `ENU`, and a hidden article;
- an HTML article, and an article longer than the 8,000-character cap;
- an article that cannot be read, including stored MAML over the reader's 100,000-character limit, which counts as unreadable rather than cut;
- a link in an article (the product article has no `navigationLink`);
- several company articles, and an article in a sealed pack other than the workflow's;
- whether the console's knowledge tabs label the company article, and the rule's own-pack article, as the tool does;
- a later read listed in `unavailable`;
- a malformed `workflowId`;

## Verification

- [test-workflow-details-happy.ps1](tests/test-workflow-details-happy.ps1)
- [test-workflow-details-not-found.ps1](tests/test-workflow-details-not-found.ps1)

Passing summaries and raw transcripts stay in ignored local output. Use the assertions and exit code from the current run.
