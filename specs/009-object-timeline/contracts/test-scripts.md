# Contract: story 009 test scripts

**Reader**: the implementer of the two test scripts.

Both scripts follow [story 002's test-script contract](../../002-mcp-test-harness/contracts/test-scripts.md), as stories 005, 007 and 008's do:
- `-Profile` is the only parameter, and it is required.
- They call `tests/Invoke-McpTest.ps1` unchanged, with the one tool `scom_get_timeline`.
- Stdout is the summary followed by one `PASS` or `FAIL` line per assertion.
- They exit 0 only when no line is `FAIL` and the harness exited 0.
- A passing run saves its result through `tests/Save-McpTestResult.ps1`, unchanged.

This page lists only what story 009 adds.

## Scripts

| Script | Prompt |
|---|---|
| `specs/009-object-timeline/tests/test-object-timeline-happy.ps1` | Call `scom_get_timeline` once with `alertId` set to `<fixture alert id>` and no other input, then report its result. |
| `specs/009-object-timeline/tests/test-object-timeline-not-found.ps1` | Call `scom_get_timeline` once with `objectId` set to `<story 005 monitor alert id>`, then report its result. |

Results go to `specs/009-object-timeline/tests/results/<script name without .ps1>.json`.

## Configuration

Both scripts read `tests/fixtures/local/expected-object-timeline.json` ([format and criteria](../../../tests/fixtures/README.md#object-timeline)). The not-found script needs only `notFoundAlertId`. If the file, a key, or a value of the right form is missing, print which and exit 1 before calling the harness. The happy-path script also exits 1 before calling the harness when the recorded `fixtureMadeAt` is more than 12 hours before the run, because then the default window no longer contains the fixture.

## Happy path

1. exactly 1 call
2. no MCP errors
3. no `error`
4. `target.alertId` equals the recorded `alertId`
5. `target.object.id` equals the recorded `targetObjectId`
6. `target.object.firstAdded` equals the recorded `firstAdded`
7. `target.children` is `hosting`, and there is no `readAsGroup`
8. `window.to` minus `window.from` is exactly 24 hours. `window.to` lies between the times the script started and finished the harness call, because the fixture alert is recent and the centred window shifts back to end at the call. The server runs on the test machine, so both use one clock.
9. `sources` has exactly five summaries, one per source name, and none has status `failed` or `timedOut`
10. `entries` are in time order, newest first
11. For each recorded entry, a line naming its `source` and `kind`: an entry with that `source` and `kind` whose `time` equals the recorded time, and whose `object.id`, or one of whose `objects[].id`, equals the recorded `objectId`. There are six recorded entries: `alertRaised` (the fixture alert, whose `alertId` must also match), `healthChange` (its `newState` must also match), `maintenanceStarted`, `maintenanceEnded`, `taskRun` and `event` (its `number` and `publisher` must also match).

Times are compared as instants, parsed from text, not as strings. GUIDs are compared case-insensitively, and names exactly.

`notes`: `{ "objectCount": <n>, "returned": { "<source>": <n>, ... }, "status": { "<source>": "<status>", ... }, "entryCount": <n> }`. The proof uses these. They are not assertions.

## Not found

1. exactly 1 call
2. no MCP errors
3. `error` is present and non-empty
4. `error` equals `No object has ID <alert ID>.` exactly, with the ID in lower-case `D` format (FR-009), so that a generic failure that happens to mention the ID does not pass
5. no `timeline`

## Redaction

Nothing beyond story 002's rules and the [constitution's Redaction section](../../../.specify/memory/constitution.md#redaction). Object, alert, task and account names, IDs, comments and event messages are kept as they are.
