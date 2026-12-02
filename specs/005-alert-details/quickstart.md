# Quickstart: the story 005 lab runs

**Reader**: whoever runs this story's proof, by hand or as the agent running the build. This is the run procedure only. Keep run results local. See [verification guidance](proof.md) for the retained checks.

## Before you start

- The test machine from stories 001 to 004, with the SCOM Operations console installed, PowerShell 7.5 or later, Claude Code signed in, and network access to the lab.
- The lab account B profile at `.claude/scom-test-lab-mcp.json`.
- Note the UTC start time for the time record.

## Step 0: record the fixture and run the lab checks (before any code)

Pick one open monitor alert and one open rule alert that meet the [Alert details criteria](../../tests/fixtures/README.md#alert-details). Then read their values from SCOM in the console's PowerShell, not from the tool:

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1
```

Inside that session (replace the server and IDs):

```powershell
New-SCOMManagementGroupConnection -ComputerName <management server>
foreach ($id in '<monitor alert id>', '<rule alert id>') {
    $a = Get-SCOMAlert -Id $id
    $w = if ($a.IsMonitorAlert) { Get-SCOMMonitor -Id $a.MonitoringRuleId } else { Get-SCOMRule -Id $a.MonitoringRuleId }
    $p = $w.GetManagementPack()
    [pscustomobject]@{
        id = $a.Id; isMonitorAlert = $a.IsMonitorAlert
        monitoringRuleId = $a.MonitoringRuleId; ruleId = $a.RuleId; problemId = $a.ProblemId; workflowId = $w.Id
        workflowName = $w.Name; workflowDisplayName = $w.DisplayName
        managementPackName = $p.Name; managementPackSealed = $p.Sealed
        computer = $a.PrincipalName; classDisplayName = (Get-SCOMClass -Id $a.MonitoringClassId).DisplayName
        description = $a.Description; unformattedDescription = $a.UnformattedDescription
        contextLength = $a.Context.Length
    }
}
```

1. Write `tests/fixtures/local/expected-alert-details.json` from the output.
2. **Criteria check**: the monitor alert has `isMonitorAlert` true and the rule alert false; both have a `computer` and a non-zero `contextLength`; the rule alert's `unformattedDescription` contains `{0}` or similar and its `description` does not. If no lab alert qualifies, that is the first blocking condition.
3. **R2 check**: note which of `monitoringRuleId`, `ruleId` and `problemId` equal `workflowId` for each alert, and record it in [research R2](research.md#r2-which-field-holds-the-raising-workflows-id).
4. **R1 check**: with `tools/scom/Invoke-ScomSdkProbe.ps1 -ManagementServer ...`, read the rule alert through `GetPartialMonitoringAlertReader` with criteria `Id = '<rule alert id>'` and the [contract's columns](contracts/scom_get_alert.md#sdk-columns). Confirm `Description` matches the value above and `Context` has the full length. Record the outcome in [research R1](research.md#r1-the-read-the-partial-alert-reader-filtered-on-id).

Keep the scratch output local.

## Step 1: build

```powershell
dotnet build -c Release
```

**Pass**: the build succeeds with no new warnings.

## Step 2: happy path

```powershell
pwsh specs/005-alert-details/tests/test-alert-details-happy.ps1 -Profile test-lab-mcp
```

**Pass**: exit 0, every assertion line `PASS`, and `specs/005-alert-details/tests/results/test-alert-details-happy.json` is written.

**Likely mistake shows up**: a `FAIL` on `raisedBy` for one role only usually means the workflow was read as the wrong kind, or from the wrong ID field (R2).

## Step 3: not found

```powershell
pwsh specs/005-alert-details/tests/test-alert-details-not-found.ps1 -Profile test-lab-mcp
```

**Pass**: exit 0, every assertion line `PASS`, and `specs/005-alert-details/tests/results/test-alert-details-not-found.json` is written.

## Step 4: earlier alert scripts

This story adds code to `AlertOperations.cs` and `AlertTools.cs`, which stories 003 and 004 use. Re-run their scripts:

```powershell
pwsh specs/003-resolution-states/tests/test-resolution-states-happy.ps1 -Profile test-lab-mcp
```

```powershell
pwsh specs/004-recent-alerts/tests/test-recent-alerts-happy.ps1 -Profile test-lab-mcp
```

```powershell
pwsh specs/004-recent-alerts/tests/test-recent-alerts-over-limit.ps1 -Profile test-lab-mcp
```

Record each outcome. A story 004 failure caused only by its fixture being groomed is recorded, not fixed here.

## Record

In `specs/005-alert-details/proof.md`:

- the verdict, with the commands used;
- the SDK read used and the workflow ID field (R1, R2 outcomes);
- the fixture's two alerts and how their values were read;
- the exact model, the Claude Code version, and the effective identity from the latest `scom_test_connection` run;
- whether either context was cut (from `notes`), and the spec's SC-003 cases listed as unverified;
- the step 4 outcomes;
- the UTC time at each phase transition.

Then search the committed tree for the lab password and confirm it is not found.
