# Contract: story test scripts and local results

**Reader**: the implementer, and whoever writes the test scripts for a later story.

## Test script

Lives at `specs/<story>/tests/<test>.ps1`. Story 001's two:

| Script | Prompt | Assertions |
|---|---|---|
| `test-connection-happy.ps1` | Call `scom_test_connection` once and report the result. | exactly 1 call; `isConnected` is `true`; `managementGroup` is non-empty; `identity` ≠ the current Windows account; `identity` equals the profile's `SCOM_USERNAME` ignoring case; `identity` ≠ `SCOM_USERNAME` exactly (if this one fails, it is reported **unverified**, not failed) |
| `test-connection-wrong-password.ps1` | Call `scom_test_connection` twice, one after the other, and report both results. | exactly 2 calls; both have `isConnected` `false` and a non-empty `error`; `mcpErrors` is 0 |

### Invocation

```powershell
pwsh specs/001-mcp-studio-base/tests/test-connection-happy.ps1 -Profile <name>
```

`-Profile` is the only parameter, and it is required.

### Output

- stdout: the harness's run summary, then one line per assertion: `PASS <assertion>`, `FAIL <assertion>: <actual>` or `UNVERIFIED <assertion>: <why>`. Lab values are printed as they are; only passwords and secret keys are ever withheld ([constitution, Redaction](../../../.specify/memory/constitution.md#redaction)).
- Exit 0 when every assertion is `PASS` or `UNVERIFIED`. Exit 1 when any is `FAIL`, or when the harness exits non-zero (its `failure` code is printed).

## Local result

Written by `tests/Save-McpTestResult.ps1` only after a passing run, to `specs/<story>/tests/results/<test>.json`, overwriting the previous file. A failing run never writes or changes it.

```json
{
  "test": "test-connection-happy",
  "passedAt": "2026-11-18T14:30:00Z",
  "summary": {
    "profile": "test-lab",
    "tool": "scom_test_connection",
    "server": { "key": "scom", "status": "connected" },
    "model": "claude-sonnet-5-5",
    "effort": "medium",
    "claudeCodeVersion": "2.1.327",
    "toolCalls": 1,
    "results": [ { "isConnected": true, "managementServer": "LAB-MS01", "managementGroup": "LAB-MG", "identity": "LAB\\svc-scom-b" } ],
    "mcpErrors": 0,
    "durationMs": 9120,
    "claudeExitCode": 0,
    "harnessExitCode": 0,
    "failure": null,
    "rawOutput": "tests/.out/test-connection-happy.jsonl"
  },
  "assertions": [ "PASS exactly 1 call", "PASS isConnected is true", "..." ],
  "notes": { "identityCaseDiffered": true }
}
```

### Redaction rules (spec FR-018, amended by [constitution, Redaction](../../../.specify/memory/constitution.md#redaction))

Lab values are kept as they are: profile name, server, group, identity, raw output path, SCOM's error text, model id, Claude Code version, counts, durations, exit codes, and any story's own result fields. Only secrets are redacted, to `<redacted>`:

| Looks like a secret | How it is found |
|---|---|
| a property value | the property's name contains `password`, `passwd`, `pwd`, `secret`, `token`, `apikey`/`api_key`, `accesskey`, `privatekey` or `credential` (any case), regardless of its value's type |
| part of a string | a `name=value` or `name: value` pair inside any string (including assertion lines) whose name is one of those words; the value is replaced |

These rules apply to the complete saved result, including the summary, assertions and notes. The caller's input objects are preserved.

**Leak check**: before writing, the script searches the redacted text, case-insensitively and also in JSON-escaped form, for the profile's secret values: each `env` value whose variable name is one of those words (for example `SCOM_PASSWORD`), and the part after the first `=` of each `args` entry whose key is. Additional `=` characters belong to the value. Strings shorter than four characters are skipped ([research R5](../research.md)). If any is found, it writes nothing, prints which field leaked (not the value) to stderr, and the test exits 1.
