# Contract: story 008 test scripts

**Reader**: the implementer of the two test scripts.

Both scripts follow [story 002's test-script contract](../../002-mcp-test-harness/contracts/test-scripts.md), as stories 005 and 007's do:
- `-Profile` is the only parameter, and it is required.
- They call `tests/Invoke-McpTest.ps1` unchanged, with the one tool `scom_get_workflow`.
- Stdout is the summary followed by one `PASS` or `FAIL` line per assertion.
- They exit 0 only when no line is `FAIL` and the harness exited 0.
- A passing run saves its result through `tests/Save-McpTestResult.ps1`, unchanged.

This page lists only what story 008 adds.

## Scripts

| Script | Prompt |
|---|---|
| `specs/008-workflow-details/tests/test-workflow-details-happy.ps1` | Call `scom_get_workflow` with `workflowId` set to `<monitor id>`, then call it again with `workflowId` set to `<rule id>`, then report both results. |
| `specs/008-workflow-details/tests/test-workflow-details-not-found.ps1` | Call `scom_get_workflow` once with `workflowId` set to `<story 005 monitor alert id>`, then report its result. |

Results go to `specs/008-workflow-details/tests/results/<script name without .ps1>.json`.

## Configuration

Both scripts read `tests/fixtures/local/expected-workflow-details.json` ([format and criteria](../../../tests/fixtures/README.md#workflow-details)). The not-found script needs only `alertId`. If the file, a key, or a value of the right form is missing, print which and exit 1 before calling the harness.

## Happy path

Results are matched to roles by `workflow.id`, compared case-insensitively, not by call order.

1. exactly 2 calls
2. no MCP errors
3. no `error` in either result
4. one result's `workflow.id` is the monitor and the other's is the rule

Then, for each role (lines name the role):

5. `kind` is `monitor` for the monitor and `rule` for the rule
6. `name`, `displayName` and `category` equal the recorded values
7. `managementPack.name`, `managementPack.version` and `managementPack.sealed` equal the recorded values
8. `target.name` equals the recorded `targetName`
9. no `unavailable`
10. no `knowledge` entry's `text` contains `<maml:`

For the monitor only:

11. `monitorType` equals the recorded value
12. `parent.name` equals the recorded `parentName`
13. `knowledge` has an entry with `type` `product`, `managementPack.name` equal to the monitor's recorded pack, `language` `ENU`, `truncated` false, and `text` containing the recorded `productPhrase`
14. `knowledge` has an entry with `type` `company`, `managementPack.name` `Cookdown.Lab.Knowledge`, `managementPack.sealed` false, `language` `ENU`, `truncated` false, and `text` containing the recorded `companyPhrase`

For the rule only:

15. no `monitorType` and no `parent`
16. `knowledge` has exactly one entry, with `type` `company`, `managementPack.name` equal to the rule's recorded pack, `language` `ENU`, `truncated` false, and `text` containing the recorded `rulePhrase`

Name and text comparisons are exact and case-sensitive, except GUIDs. A phrase check is a substring check on `text`. The recorded phrases have their whitespace collapsed to single spaces, as the tool's lines do.

`notes`: `{ "knowledgeCount": { "monitor": <n>, "rule": <n> }, "textLength": { "<role> <type> <pack name>": <n>, ... }, "parentDisplayName": "<text>" }`. The proof uses these. They are not assertions.

## Not found

1. exactly 1 call
2. no MCP errors
3. `error` is present and non-empty
4. `error` equals `No monitor or rule has ID <alert ID>.` exactly, with the ID in lower-case `D` format (FR-005), so that a generic failure that happens to mention the ID does not pass
5. no `workflow`

## Redaction

Nothing beyond story 002's rules and the [constitution's Redaction section](../../../.specify/memory/constitution.md#redaction). Workflow, pack, class and monitor names, IDs and knowledge text are kept as they are.
