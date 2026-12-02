# Quickstart: the story 003 lab runs

**Reader**: whoever runs this story's proof, by hand or as the agent running the build. This is the run procedure only. Keep run results local. See [verification guidance](proof.md) for the retained checks.

## Before you start

- The test machine from stories 001 and 002: allowed to run the built exe, with the SCOM SDK, PowerShell 7, Claude Code signed in, and network access to the lab.
- The two profiles from story 002: `.claude/scom-test-lab-mcp.json` (lab account B; not `.claude/scom-lab.json`, which is a `--settings` file) and `.claude/scom-lab-wrong-password.json`.
- Select a custom resolution state in the lab catalogue and record it in `tests/fixtures/local/expected-resolution-state.json`. [Fixture setup and migration](../../tests/fixtures/README.md#custom-resolution-state)
- Write down how many states the console lists, for SC-004.
- Note the start time for the time record.

## Step 1: build and regression check after the code move

Once the folder and namespace move is in, and before the new tool is added:

```powershell
dotnet build -c Release
```

```powershell
pwsh specs/001-mcp-studio-base/tests/test-connection-happy.ps1 -Profile test-lab-mcp
```

```powershell
pwsh specs/001-mcp-studio-base/tests/test-connection-wrong-password.ps1 -Profile lab-wrong-password
```

**Pass**: both exit 0 (SC-003). This is the regression check, not one of this story's two tests. Passing runs refresh story 001's local results, which is expected.

## Step 2: happy path

With the tool added and the server rebuilt:

```powershell
pwsh specs/003-resolution-states/tests/test-resolution-states-happy.ps1 -Profile test-lab-mcp
```

**Pass**: exit 0, every assertion line `PASS`, and `specs/003-resolution-states/tests/results/test-resolution-states-happy.json` is written with custom names as returned by SCOM. Compare `notes.rowCount` with the console's count.

## Step 3: wrong password

```powershell
pwsh specs/003-resolution-states/tests/test-resolution-states-wrong-password.ps1 -Profile lab-wrong-password
```

**Pass**: exit 0, the summary shows `toolCalls: 2` and `mcpErrors: 0`, and `specs/003-resolution-states/tests/results/test-resolution-states-wrong-password.json` is written. This makes two failed logons for account B.

## Record

In `specs/003-resolution-states/proof.md`:

- the verdict;
- the scripts used;
- the row count against the console's count (SC-004), and whether the custom code fell where a code-range rule would call it built-in (otherwise that secondary trap is unverified);
- the exact model and the Claude Code version, and the effective identity from step 1's happy-path run (sanitised), since this tool does not report it;
- the spec's edge cases, listed as unverified;
- wall-clock, active and lab waiting time.

Then search the committed tree for the real server, group and account names, the password and the custom state's name, and confirm none is found (SC-005).
