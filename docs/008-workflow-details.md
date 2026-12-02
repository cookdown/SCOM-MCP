# 008 · Explain one workflow

**What it does**: `scom_get_workflow` takes one monitor's or rule's GUID, for example an alert's `raisedBy.id`. It returns what the console's monitor and rule properties show:
- its kind, and for a monitor its type;
- its names, description and category;
- its management pack, with the pack's version and whether it is sealed;
- its target class, and for a monitor its parent monitor;
- its product and company knowledge as plain text, in English when there is any, at most 8,000 characters per article with `truncated` when cut. An article in a sealed pack is product knowledge, one in an unsealed pack is company knowledge.

A part SCOM could not read is listed in `unavailable`. A GUID that is no monitor or rule, such as an alert's own `id`, returns an `error` naming it.

The checks didn't cover:
- aggregate or dependency monitors;
- HTML, hidden, linked, over-length or unreadable articles;
- non-English knowledge;
- a part failing into `unavailable`, or a malformed `workflowId`.

The fixture's articles live in the lab, and rebuilding the lab rule's pack removes one of them. [Rerun guidance](../specs/008-workflow-details/proof.md)

## Run it

1. Set `SCOM_SDK_PATH` to the SCOM SDK folder, then run `dotnet build -c Release`.
2. Register the server as in [001](001-scom-connection-test.md#run-it), then call `scom_get_workflow` with `workflowId` set to a monitor or rule GUID.

To run the tests in PowerShell 7.5 or later:
1. Run the knowledge fixture once, a lab write ([quickstart step 1](../specs/008-workflow-details/quickstart.md#step-1-the-knowledge-fixture-lab-write-l3)). It writes `tests/fixtures/local/expected-workflow-details.json`. [Fixture criteria](../tests/fixtures/README.md#workflow-details)
2. Run the two scripts:

```powershell
pwsh specs/008-workflow-details/tests/test-workflow-details-happy.ps1 -Profile test-lab-mcp
pwsh specs/008-workflow-details/tests/test-workflow-details-not-found.ps1 -Profile test-lab-mcp
```

## Details

- [Rerun the checks](../specs/008-workflow-details/proof.md)
- [Spec](../specs/008-workflow-details/spec.md): the domain handoff and what's out of scope
- [Tool contract](../specs/008-workflow-details/contracts/scom_get_workflow.md)
- [Test-script contract](../specs/008-workflow-details/contracts/test-scripts.md)
