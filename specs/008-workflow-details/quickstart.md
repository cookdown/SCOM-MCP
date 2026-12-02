# Quickstart: the story 008 lab runs

**Reader**: whoever runs this story's proof, by hand or as the agent running the build. This is the run procedure only. Keep run results local. See [verification guidance](proof.md) for the retained checks.

## Before you start

- The test machine from stories 001 to 007, with the SCOM Operations console installed, PowerShell 7.5 or later, Claude Code signed in, and network access to the lab.
- Prepare `tests/fixtures/local/expected-alert-details.json` from current SCOM alerts using the [alert details fixture guide](../../tests/fixtures/README.md#alert-details). The workflow fixture uses both `monitorAlert.id` and `ruleAlert.id`.
- The lab account B profile at `.claude/scom-test-lab-mcp.json`, and `SCOM_USERNAME` and `SCOM_PASSWORD` set for account B in the shell that runs the probe and the fixture script.
- The fixture workflows for the knowledge test: the monitor `Microsoft.Windows.Server.2016.AD.Configuration.NetworkAdapters.DNS.Monitor` in the sealed `Microsoft.Windows.Server.AD.2016.Monitoring`, and the rule `Cookdown.Lab.Party.Checkout.Rule.Event` in the unsealed `Cookdown.Lab.Party.Checkout`.
- Note the UTC start time for the time record.

## Step 0: lab checks before any write (L1, L2, L4)

Run this probe from the repository root in 64-bit Windows PowerShell 5.1, with `SCOM_SDK_PATH` set or inside `.\tools\scom\Invoke-ScomPowerShell.ps1`. It reads configuration only, through the same SDK members the tool will use ([research](research.md)), and times them. Replace the server name.

```powershell
.\tools\scom\Invoke-ScomSdkProbe.ps1 -ManagementServer <management server> -Probe {
    param($group)
    $alerts = Get-Content -Raw 'tests\fixtures\local\expected-alert-details.json' | ConvertFrom-Json
    # ManagementGroup.Monitoring hides a base-class property of the same name, so take the declared one.
    $monitoring = [Microsoft.EnterpriseManagement.ManagementGroup].GetProperty('Monitoring', [Reflection.BindingFlags]'Public, Instance, DeclaredOnly').GetValue($group)
    $time = [ordered]@{}
    $sw = [Diagnostics.Stopwatch]::new()
    foreach ($role in 'monitorAlert', 'ruleAlert') {
        $alert = $group.OperationalData.GetMonitoringAlert([guid]$alerts.$role.id)
        $id = $alert.MonitoringRuleId
        $sw.Restart()
        $w = if ($alert.IsMonitorAlert) { $monitoring.GetMonitor($id) } else { $monitoring.GetRule($id) }
        $pack = $w.GetManagementPack()
        $time["$role workflow"] = $sw.ElapsedMilliseconds
        $sw.Restart(); $target = $group.EntityTypes.GetClass($w.Target.Id); $time["$role target"] = $sw.ElapsedMilliseconds
        $parent = $null
        if ($alert.IsMonitorAlert -and $w.ParentMonitorID) {
            $sw.Restart(); $parent = $monitoring.GetMonitor($w.ParentMonitorID.Id); $time["$role parent"] = $sw.ElapsedMilliseconds
        }
        $criteria = [Microsoft.EnterpriseManagement.Configuration.ManagementPackKnowledgeArticleCriteria]::new("KnowledgeReferenceId = '$($id.ToString('D'))'")
        $sw.Restart(); $articles = @($group.Knowledge.GetKnowledgeArticles($criteria)); $time["$role knowledge"] = $sw.ElapsedMilliseconds
        [pscustomobject]@{
            role = $role; workflowId = $id; type = $w.GetType().Name; name = $w.Name
            category = $w.Category.ToString()
            pack = '{0} {1} sealed={2}' -f $pack.Name, $pack.Version, $pack.Sealed
            target = $target.Name
            parent = $(if ($parent) { '{0} ({1})' -f $parent.Name, $parent.DisplayName } else { '(none)' })
            articles = @($articles | ForEach-Object {
                $p = $_.GetManagementPack()
                $maml = $null -ne $_.MamlContent
                $content = if ($maml) { $_.MamlContent } else { $_.HtmlContent }
                '{0} visible={1} {2} sealed={3} {4} {5} chars{6}' -f $_.LanguageCode, $_.Visible, $p.Name, $p.Sealed,
                    $(if ($maml) { 'MAML' } else { 'HTML' }), "$content".Length,
                    $(if ("$content" -match 'navigationLink') { ' navigationLink' } else { '' })
            })
        } | Format-List
    }
    'timingMs: ' + (($time.GetEnumerator() | ForEach-Object { '{0}={1}' -f $_.Key, $_.Value }) -join ', ')
}
```

1. **Criteria check**: the monitor has a row that is `ENU`, `visible=True` and `MAML`, in the monitor's own pack with `sealed=True`. If not, that is the first blocking condition. Another monitor is picked only by owner decision.
2. **L1**: note each workflow's `type`, `category` and `target`, and the monitor's `parent`. Record them in [research R14](research.md#r14-lab-check-outcomes).
3. **L2**: note each workflow's article rows, and whether the product article holds a `navigationLink`. Record them in R14.
4. **L4**: note `timingMs`. Record it in R14; the proof repeats it.

Keep the scratch output local.

## Step 1: the knowledge fixture (lab write, L3)

This writes to the lab. Run it once, then again only when the fixture is lost (for example after `Cookdown.Lab.Party.Checkout` is rebuilt from its source).

```powershell
.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\008-workflow-details\tests\Set-KnowledgeFixture.ps1 -ManagementServer <management server> -AllowLabWrite }
```

The script ([research R13](research.md#r13-fixture-and-lab-write)) does three things:

- creates the unsealed pack `Cookdown.Lab.Knowledge` if it is missing;
- adds the monitor's company article and the rule's article if they are missing;
- writes `tests/fixtures/local/expected-workflow-details.json` in the [Workflow details format](../../tests/fixtures/README.md#workflow-details).

**L3**: run step 0's probe again. The monitor now also lists an `ENU`, `visible=True`, `MAML` row in `Cookdown.Lab.Knowledge` with `sealed=False`, and the rule lists one in `Cookdown.Lab.Party.Checkout` with `sealed=False`. Record it in R14. A failure here is a blocking condition.

## Step 2: build

```powershell
dotnet build -c Release
```

**Pass**: the build succeeds with no new warnings, and the number in `scom_get_workflow`'s description equals `WorkflowKnowledgeArticle.MaximumTextLength` (8000).

## Step 3: happy path

```powershell
pwsh specs/008-workflow-details/tests/test-workflow-details-happy.ps1 -Profile test-lab-mcp
```

**Pass**: exit 0, every line `PASS`, and `specs/008-workflow-details/tests/results/test-workflow-details-happy.json` rewritten.

## Step 4: not found

```powershell
pwsh specs/008-workflow-details/tests/test-workflow-details-not-found.ps1 -Profile test-lab-mcp
```

**Pass**: exit 0, every line `PASS`, and `specs/008-workflow-details/tests/results/test-workflow-details-not-found.json` rewritten.

## Step 5: effective identity

```powershell
pwsh specs/001-mcp-studio-base/tests/test-connection-happy.ps1 -Profile test-lab-mcp
```

Run it after the lab runs. Keep its result locally under this story's `tests/results/` as `test-connection-happy.json`, as story 007 did, and leave story 001's local result as it was.

## Record

In `specs/008-workflow-details/proof.md`:

- the verdict, with the commands used;
- the SDK reads used, and the L1 to L4 outcomes;
- the fixture workflows and articles, and how their values were read (the fixture script, from SCOM);
- the timings from L4, and the knowledge counts and text lengths from the happy path's `notes`;
- the exact model, the Claude Code version, and the effective identity from step 5;
- the spec's SC-003 cases listed as unverified;
- the UTC time at each phase transition, the wall-clock elapsed time, active time where known, and lab waiting time.

Then search the committed tree for the lab password and confirm it is not found.
