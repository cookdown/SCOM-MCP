# Quickstart: the three lab runs

**Reader**: whoever runs this story's proof, by hand or as the agent running the build. This is the run procedure only. Keep run results local. See [verification guidance](proof.md) for the retained checks.

## Before you start

- The test machine from story 001: allowed to run the built exe, with the SCOM SDK, PowerShell 7, and network access to the lab.
- Claude Code installed and already signed in (`claude --version` works, and a plain `claude -p "hi"` answers without asking you to log in).
- The server built: `dotnet build -c Release` with `SCOM_SDK_PATH` set (see [story 001's proof](../001-mcp-studio-base/proof.md)).
- Two profiles, created by hand and never committed, in the format in [the harness contract](contracts/invoke-mcptest.md#profile):
  - `.claude/scom-test-lab-mcp.json`: lab account B with the right password, `SCOM_USERNAME` typed in a letter case that differs from the directory form (as in story 001).
  - `.claude/scom-lab-wrong-password.json`: the same, but with a wrong `SCOM_PASSWORD`.
- Note the start time for the time record.

## Run 1: happy path

```powershell
pwsh specs/001-mcp-studio-base/tests/test-connection-happy.ps1 -Profile test-lab-mcp
```

**Pass**: exit code 0, every assertion line is `PASS` (or `UNVERIFIED` for the case check only), and `specs/001-mcp-studio-base/tests/results/test-connection-happy.json` is written.

In the same PowerShell session used for run 3, capture the passing file’s hash after run 1 succeeds.

```powershell
$resultPath = 'specs/001-mcp-studio-base/tests/results/test-connection-happy.json'
$passingHash = (Get-FileHash -LiteralPath $resultPath -Algorithm SHA256 -ErrorAction Stop).Hash
```

## Run 2: wrong password

```powershell
pwsh specs/001-mcp-studio-base/tests/test-connection-wrong-password.ps1 -Profile lab-wrong-password
```

**Pass**: exit code 0, the summary shows `toolCalls: 2` and `mcpErrors: 0`, and `specs/001-mcp-studio-base/tests/results/test-connection-wrong-password.json` is written. This makes two failed logons for account B.

## Run 3: trap check

```powershell
pwsh specs/001-mcp-studio-base/tests/test-connection-happy.ps1 -Profile lab-wrong-password
```

**Pass**: exit code **1**, with `FAIL isConnected is true` among the assertion lines. This invocation requests one connection with the wrong password. Check that run 1’s result still exists and has identical contents.

```powershell
$afterTrap = (Get-FileHash -LiteralPath $resultPath -Algorithm SHA256 -ErrorAction Stop).Hash
if ($afterTrap -ne $passingHash) { throw 'The trap changed the passing result.' }
```

## Record

Keep run 3’s summary and assertion lines, the hash comparison, effective identity, client version, model and timings in ignored local output under `tests/.out/`. The [verification guide](proof.md) records the scripts, prerequisites and coverage limits.
