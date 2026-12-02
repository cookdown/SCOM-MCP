# Implementation plan — 015 · Reject unsupported tool arguments

[Specification](spec.md) · [Rerun instructions](proof.md)

## Approach

Keep SDK tool discovery and DI. At host startup set `additionalProperties: false` on the root input schema of every registered tool, preserving the rest of the generated schema. Discovery and offline help both read those same registered schemas. Use the MCP SDK 2.2.0 call filter to inspect raw top-level keys against the SDK-matched tool's schema properties before it invokes the binder or handler. The SDK uses ordinal argument keys. Help accepts `toolName`. A differently cased key such as `ToolName` is rejected. Keep exact matching and pass supported requests to the existing binder with their original arguments.

Reject unsupported keys in ordinal order with `isError: true` and a JSON payload containing `code: "unknown_argument"`, `tool`, `unknownArguments`, `acceptedArguments`, and `recovery`. Put the same JSON in MCP structured content and the text block for client compatibility. Recovery directs callers to the advertised schema or `scom_get_help`. Preserve the SDK's unknown-tool path and existing handling of omissions and invalid values. The SDK sets the matched primitive before executing call filters and invokes the tool at the end of that pipeline. [Host dispatch implementation](../../src/CookdownCommunity.Scom.Mcp.Host/Tools/ToolArguments.cs).

## Live proof

Use the [existing-alert fixture criteria](../../tests/fixtures/015-reject-unknown-arguments.md). Compare the catalogue and help schema to the baseline and inspect a bounded local dispatch probe with a counted downstream delegate. Also exercise representative requests via stdio, including absent arguments, missing required inputs, invalid values, multiple unsupported keys, and the no-argument/help schemas. Verify write-tool coverage via schema inspection.

Retain two unattended Claude Code/Sonnet medium checks. The supported call verifies the independently selected alert ID and successful result. The parameterized failure check sends the same supported fields plus `resolutionState` and `computer` in separate calls and matches each tool result to its request. Check the error flag, the code, exact key lists, recovery and absence of alerts. The Claude Code trace can encode the undeclared numeric zero as a string. Preserve the received JSON and replay the numeric input directly over stdio with the same supported fields to cover the original R04 wire value. Record the client/model, tested build and source, environment, timing, limitations and lab handback. Stop at the first material SDK or fixture blocker or after the two checks and bounded local verification establish a verdict.
