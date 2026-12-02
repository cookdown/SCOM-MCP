# Tasks — 008 Explain one workflow

**Spec** [spec.md](spec.md) · **Plan** [plan.md](plan.md) · **Research** [research.md](research.md) · **Contracts** [tool](contracts/scom_get_workflow.md), [test scripts](contracts/test-scripts.md) · **Run guide** [quickstart.md](quickstart.md)

**Where to build**: a Windows machine with:
- the SCOM 2022 Operations console installed, for the SDK;
- 64-bit Windows PowerShell 5.1, for the SDK probe and the fixture script;
- network access to the lab management group;
- PowerShell 7.5 or later, the .NET SDK, and Claude Code signed in.

Before starting, confirm two git-ignored files exist. `.worktreeinclude` copies them into a new worktree. If either is missing, stop and ask the owner.
- `.claude/scom-test-lab-mcp.json`: the lab account B profile.
- Prepare `tests/fixtures/local/expected-alert-details.json` from current SCOM alerts using the [alert details fixture guide](../../tests/fixtures/README.md#alert-details). The workflow fixture uses both `monitorAlert.id` and `ruleAlert.id`.

**Prerequisite**: story 007 is proved and merged to `main`, so `UnavailablePart`, `ObjectClassRef` and `ScomValues` are on this branch. Confirm that `dotnet build -c Release` passes before T003.

**Time record**: write the UTC time when each task starts and ends. Note lab waiting time: the probe, the fixture write and the Claude Code runs. T006 copies these into the proof, with the story's wall-clock elapsed time and active time where known (constitution, development workflow).

**Order and parallel work**:
- T001 comes first. It may block the story, or change the code's mapping.
- T002 and T003 can then run side by side [P]. T002 is the lab fixture (script plus the owner's lab write); T003 is product code. Neither uses the other's output.
- T004 needs T003's exact result shape and T002's expected-file keys.
- T005 needs T002, T003 and T004.
- T006 comes last.

There is one user story, so the whole list is the minimum shippable scope.

## User Story 1 — Explain one workflow by its ID

**Independent test**:
- `test-workflow-details-happy.ps1` returns the recorded identity, pack, target and parent, and the expected product and company articles, for the fixture monitor and rule.
- `test-workflow-details-not-found.ps1` gets `No monitor or rule has ID <alert ID>.` for story 005's alert ID.

- [X] T001 [US1] Run lab checks L1, L2 and L4 before any lab write or product code. The output is the outcome record in `specs/008-workflow-details/research.md` R14. Follow [quickstart step 0](quickstart.md#step-0-lab-checks-before-any-write-l1-l2-l4):
  1. In a 64-bit Windows PowerShell 5.1 session, set account B's `SCOM_USERNAME` and `SCOM_PASSWORD` from the lab profile, and set `SCOM_SDK_PATH`, or work inside `.\tools\scom\Invoke-ScomPowerShell.ps1`. Run the quickstart probe from the repository root with `-ManagementServer` set to the server named in the profile. It reads story 005's two alerts and the monitor and rule that raised them.
  2. **Criteria check**. Stop if any of these fails: that is the spec's first blocking condition, and another workflow is picked only by owner decision.
     - The `monitorAlert` row lists an article that is `ENU`, `visible=True` and `MAML`, in `Microsoft.Windows.Server.AD.2016.Monitoring` with `sealed=True` (the monitor's own pack).
     - The `ruleAlert` row's pack is `Cookdown.Lab.Party.Checkout` with `sealed=False`, and the rule has no visible English article yet.
     - Both alerts are found. Story 005's alerts were open when recorded. If either has since been closed and groomed, `GetMonitoringAlert` fails.
  3. Replace R14's "Not yet run" lines with a "Lab check outcome (date, account B)" paragraph, as story 007's research has:
     - **L1**: each workflow's `type`, `category` and `target`, and the monitor's `parent`. If the monitor's `type` is not `ManagementPackUnitMonitor`, `ManagementPackAggregateMonitor` or `ManagementPackDependencyMonitor`, stop and record it, because R1's mapping would be wrong.
     - **L2**: each workflow's article rows as printed, and whether the product article holds a `navigationLink`. If it does, note the `uri` element's attributes, which R7 depends on.
     - **L4**: `timingMs`.

  Keep scratch scripts and output local. Commit only `research.md`.

- [X] T002 [P] [US1] Write the knowledge fixture script, run it, and record lab check L3 ([research R13](research.md#r13-fixture-and-lab-write)). The outputs are `specs/008-workflow-details/tests/Set-KnowledgeFixture.ps1`, the two lab articles, `tests/fixtures/local/expected-workflow-details.json` and L3 in R14.
  1. **Shape**: model `Set-KnowledgeFixture.ps1` on `specs/006-maintenance-overview/tests/Set-MaintenanceFixture.ps1`:
     - Comment-based help saying it is a lab write, run on demand only and never by a build or a test script, with the [quickstart step 1](quickstart.md#step-1-the-knowledge-fixture-lab-write-l3) command as its example.
     - `#Requires -Version 5.1`, `[Parameter(Mandatory)] [string] $ManagementServer`, `[switch] $AllowLabWrite`, and `$ErrorActionPreference = 'Stop'`.
     - A `Stop-Fixture` function that prints `FAIL <reason>` and exits 1.
     - Without `-AllowLabWrite`, `Stop-Fixture 'guard: -AllowLabWrite is required; this script adds knowledge articles in the lab.'`.
     - It connects exactly as that script does: `New-SCOMManagementGroupConnection` with a credential when both `SCOM_USERNAME` and `SCOM_PASSWORD` are set, otherwise as the Windows user, then `$group = Get-SCOMManagementGroup`.
     - It takes `Monitoring` through the declared-property reflection that the quickstart probe uses.
  2. **Find the workflows**: read `monitorAlert.id` and `ruleAlert.id` from `tests/fixtures/local/expected-alert-details.json`, and stop with a guard message if the file or a key is missing. For each alert, use `$group.OperationalData.GetMonitoringAlert([guid]$id).MonitoringRuleId`. The monitor alert's workflow is `GetMonitor` and the rule alert's is `GetRule`.
  3. **Company pack**: look up `Cookdown.Lab.Knowledge` by exact name with `$group.ManagementPacks.GetManagementPacks([Microsoft.EnterpriseManagement.Configuration.ManagementPackCriteria]::new("Name = 'Cookdown.Lab.Knowledge'"))`. If it is missing, build it by the prototype's A06 route:
     - `[Microsoft.EnterpriseManagement.Configuration.ManagementPack]::new('Cookdown.Lab.Knowledge', 'Cookdown.Lab.Knowledge', [Version]'1.0.0.0', $group)`;
     - `$pack.References.Add('R0', [Microsoft.EnterpriseManagement.Configuration.ManagementPackReference]::new($monitor.GetManagementPack()))`;
     - `$pack.AcceptChanges()`, then `$group.ManagementPacks.ImportManagementPack($pack)`;
     - read the installed pack back by name.
  4. **Articles**: write a helper `Add-FixtureArticle($element, $pack, $phrase)`.
     - It does nothing if the element already has an `ENU` article in that pack. Check `$group.Knowledge.GetKnowledgeArticles(<criteria KnowledgeReferenceId = '<id>'>)` for rows where `LanguageCode -eq 'ENU'` and `GetManagementPack().Name -eq $pack.Name`.
     - Otherwise it creates `[Microsoft.EnterpriseManagement.Configuration.ManagementPackKnowledgeArticle]::new($element, 'ENU', $pack)`, with `Visible = $true` and `MamlContent = '<maml:section xmlns:maml="http://schemas.microsoft.com/maml/2004/10"><maml:title>Cookdown lab fixture</maml:title><maml:para>' + $phrase + '</maml:para></maml:section>'`.
     - Then it calls `$pack.TryAcceptChanges()`. Any returned verification result whose `Category` is `Error` is `Stop-Fixture` with its message.

     Call it twice:
     - the monitor, in `Cookdown.Lab.Knowledge`, with `Cookdown lab company knowledge for story 008: check the DNS servers set on this domain controller's network adapters.`
     - the rule, in its own pack (`$rule.GetManagementPack()`, expected `Cookdown.Lab.Party.Checkout`), with `Cookdown lab knowledge for story 008: the party checkout endpoint raised a test event.`
  5. **Read back and write the expected file**: re-read both workflows, their packs, their target classes (`EntityTypes.GetClass(Target.Id)`), the monitor's parent (`GetMonitor(ParentMonitorID.Id)`) and their knowledge rows.
     - **Guard**: the monitor has a visible `ENU` MAML article in its own sealed pack and one in the unsealed `Cookdown.Lab.Knowledge`, and the rule has exactly one visible English article, in its own pack. `Stop-Fixture` naming any gap.
     - Write `tests/fixtures/local/expected-workflow-details.json` in the [Workflow details format](../../tests/fixtures/README.md#workflow-details), with `ConvertTo-Json -Depth 4` and UTF-8, creating the directory if needed.
     - `monitorType` comes from `-is` checks against `ManagementPackUnitMonitor`, `ManagementPackAggregateMonitor` and `ManagementPackDependencyMonitor` (`unit`, `aggregate`, `dependency`). `category` is `Category.ToString()`, and `managementPackVersion` is `Version.ToString()`.
     - `companyPhrase` and `rulePhrase` are the two fixed phrases above, and `alertId` is `monitorAlert.id`.
     - `productPhrase`: parse the monitor's product article (visible, `ENU`, its own sealed pack) with an `XmlReader` using R7's settings: fragment, DTD prohibited, no resolver, and the `maml` prefix declared. Take the first `para` element with no `navigationLink` descendant. Collapse its whitespace runs to one space, trim it, and cut it at the last space at or before character 60 when it is longer than 60.
     - Print each recorded value, then `PASS`.
  6. **Run it**. This is the owner's lab write, approved in the spec's clarifications on 2026-11-19. Confirm with the owner before the first run if they are not running it themselves: `.\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\008-workflow-details\tests\Set-KnowledgeFixture.ps1 -ManagementServer <server> -AllowLabWrite }`, with account B's credentials set. Then run the step 0 probe again for **L3**, and record the new rows in R14.
     - If adding the rule's article to its own pack fails, that is a blocking condition: stop and record `blocked`.
     - Run the script a second time and confirm it adds nothing and still prints `PASS`, so it is idempotent.

  Commit the script and `research.md`. The JSON file stays local.

- [X] T003 [P] [US1] Implement `scom_get_workflow` in `src/Cookdown.Scom.Mcp.Core/Workflows/`, `src/Cookdown.Scom.Mcp.Adapter/Operations/Workflows/` and `src/Cookdown.Scom.Mcp.Host/Tools/WorkflowTools.cs`, as in the [tool contract](contracts/scom_get_workflow.md) and the [plan](plan.md#approach). Then run `dotnet build -c Release`, which must finish with no new warnings.
  1. **Story 007 types** ([research R10](research.md#r10-partial-failure-and-unreadable-articles), [R3](research.md#r3-target-and-parent)):
     - In `src/Cookdown.Scom.Mcp.Core/Objects/UnavailablePart.cs`, add `public const string Target = "target";`, `public const string Parent = "parent";` and `public const string Knowledge = "knowledge";`, each with a doc comment naming `scom_get_workflow`. Change the class summary to "A part of a detail result that SCOM could not read. The rest of the result is still returned."
     - In `src/Cookdown.Scom.Mcp.Core/Objects/ObjectClassRef.cs`, change the class summary to "A class: its ID, name and display name."
     - Change nothing else in either file. `scom_get_object`'s results must not change.
  2. **Core**: in `src/Cookdown.Scom.Mcp.Core/Workflows/`, add one file per new type in the contract's Types table: `WorkflowDetail.cs`, `WorkflowPackRef.cs`, `ParentMonitorRef.cs` and `WorkflowKnowledgeArticle.cs`.
     - Style: immutable sealed classes with constructor-set, get-only properties and XML doc comments, as in `src/Cookdown.Scom.Mcp.Core/Objects/ObjectDetail.cs`, with members exactly as the table lists them.
     - **Every member marked `?` is a constructor parameter with a `= null` default.** The MCP SDK's output schema marks a parameter without a default as required, and story 005's first run failed on this.
     - Lists are `IReadOnlyList<T>`.
     - `WorkflowDetail.Kind` holds story 005's `AlertWorkflow.MonitorKind` or `AlertWorkflow.RuleKind` (`Cookdown.Scom.Mcp.Core.Alerts`). It declares `public const string UnitMonitorType = "unit"`, `AggregateMonitorType = "aggregate"` and `DependencyMonitorType = "dependency"`. `Target` is `ObjectClassRef`, and `Unavailable` is `IReadOnlyList<UnavailablePart>?`.
     - `WorkflowPackRef(string name, string version, bool @sealed, string? displayName = null)` and `ParentMonitorRef(Guid id, string name, string? displayName = null)`.
     - `WorkflowKnowledgeArticle(string type, WorkflowPackRef managementPack, string language, string text, bool truncated)` declares `public const string ProductType = "product"`, `CompanyType = "company"` and `public const int MaximumTextLength = 8000;`. The cap's doc comment says it is the one definition of the cap (owner's value, product policy), and that 8,000 also appears as literal text in `scom_get_workflow`'s description in `WorkflowTools.cs`, which must be kept equal.
  3. **Text** ([R7](research.md#r7-maml-text), [R8](research.md#r8-html-text), [R9](research.md#r9-text-cap)): add `src/Cookdown.Scom.Mcp.Adapter/Operations/Workflows/KnowledgeText.cs` as `internal static class KnowledgeText` with three members.
     - `internal static string FromMaml(string maml)`:
       - Reader: `XmlReaderSettings { ConformanceLevel = Fragment, DtdProcessing = Prohibit, XmlResolver = null, IgnoreComments = true, IgnoreProcessingInstructions = true, MaxCharactersInDocument = 100000 }`, and an `XmlParserContext` whose `XmlNamespaceManager` declares `maml` as `http://schemas.microsoft.com/maml/2004/10`. Read each top-level element with `XNode.ReadFrom`.
       - Walk in document order by local name: `title` and `para` give a line; a `para` inside a `listItem` gives a line starting with `- `; `row` gives one line of its `entry` texts joined with ` | `; `navigationLink` gives its `linkText` text, plus ` (<href>)` when its `uri` element's `href` starts with `http://` or `https://` (`OrdinalIgnoreCase`). Any other element recurses, and other text joins the current line.
       - Collapse whitespace runs to one space, trim lines, drop empty lines, and join with `\n`. An `XmlException` propagates.
     - `internal static string FromHtml(string stored)`: R8's steps 1 to 7, in order. Every `Regex` is built with the options it needs (`IgnoreCase`, `Singleline`) and `TimeSpan.FromSeconds(1)`. `WebUtility.HtmlDecode` runs once, after tag removal. A `RegexMatchTimeoutException` propagates.
     - `internal static string Cut(string text, out bool truncated)`: keep at most `WorkflowKnowledgeArticle.MaximumTextLength` characters, one fewer when the last kept character is a high surrogate (`char.IsHighSurrogate`), as story 005's `CapContext` does. `truncated` is true when the text was cut.
  4. **Adapter interface**: add `src/Cookdown.Scom.Mcp.Adapter/Operations/Workflows/IWorkflowOperations.cs`: `public interface IWorkflowOperations : IOperations` with `WorkflowDetail? GetWorkflow(Guid id);`. Its doc comment says: "One monitor or rule as the console's properties show it, with its knowledge. Configuration and knowledge are read on every call and never cached. Null when no monitor or rule has this ID."
  5. **Adapter implementation**: add `src/Cookdown.Scom.Mcp.Adapter/Operations/Workflows/WorkflowOperations.cs` as `internal sealed class WorkflowOperations : BaseManagementGroupOperation, IWorkflowOperations`, with `using static Cookdown.Scom.Mcp.Adapter.Operations.ScomValues;`. `GetWorkflow` does the following:
     - **Workflow** ([R1](research.md#r1-the-workflow-read), [R2](research.md#r2-category), [R4](research.md#r4-packs)), unguarded:
       - `Connection.Group.Monitoring.GetMonitor(id)`, catching only `ObjectNotFoundException`, then `GetRule(id)` the same way. If neither is found, return null.
       - From the one found: `Name`, `NullIfEmpty(DisplayName)`, `NullIfEmpty(Description)` and `Category.ToString()`.
       - For a monitor, `monitorType` from `is ManagementPackUnitMonitor`, `is ManagementPackAggregateMonitor` and `is ManagementPackDependencyMonitor`, in that order.
       - Its pack through a private static `ToPackRef(ManagementPack pack)`: `new WorkflowPackRef(pack.Name, pack.Version.ToString(), pack.Sealed, NullIfEmpty(pack.DisplayName))`.
     - **Guarded parts**: each later part runs in its own `try { ... } catch (Exception ex)`. A catch leaves the part null and adds `new UnavailablePart(<constant>, ex.Message)`.
       - **target** ([R3](research.md#r3-target-and-parent)): `Connection.Group.EntityTypes.GetClass(workflow.Target.Id)`, mapped to `new ObjectClassRef(c.Id, c.Name, NullIfEmpty(c.DisplayName))`.
       - **parent** ([R3](research.md#r3-target-and-parent)): only for a monitor whose `ParentMonitorID` is not null. `Connection.Group.Monitoring.GetMonitor(ParentMonitorID.Id)`, mapped to `new ParentMonitorRef(p.Id, p.Name, NullIfEmpty(p.DisplayName))`.
       - **knowledge** ([R5](research.md#r5-the-knowledge-read), [R6](research.md#r6-choosing-articles)):
         - The read: `Connection.Group.Knowledge.GetKnowledgeArticles(new ManagementPackKnowledgeArticleCriteria(string.Format(CultureInfo.InvariantCulture, "KnowledgeReferenceId = '{0}'", id.ToString("D", CultureInfo.InvariantCulture))))`.
         - Keep `Visible` rows only. If any kept row's `LanguageCode` starts with `EN` (`OrdinalIgnoreCase`), keep every such row. Otherwise keep the rows whose code equals (`StringComparer.Ordinal`) the first code in `StringComparer.Ordinal` order, as FR-003 and R6 say.
         - Map each kept row in its own `try`:
           - its pack via `row.GetManagementPack()` and `ToPackRef`;
           - its content: exactly one of `MamlContent` and `HtmlContent` must be non-null, otherwise throw `InvalidOperationException("The article has both MAML and HTML content.")` or `"The article has neither MAML nor HTML content."`;
           - its text: `KnowledgeText.FromMaml` or `FromHtml`, then `Cut`;
           - its `type`: `ProductType` when the pack is sealed, otherwise `CompanyType`.
         - A failing row is left out and adds `new UnavailablePart(UnavailablePart.Knowledge, <pack name, or the article ID when the pack is unknown> + " " + <language> + " article could not be read: " + ex.Message)`.
         - Order: product before company, then pack name, language and article ID, all ordinal. No kept row gives an empty list, not null.
     - Return `WorkflowDetail`, with `unavailable` null when the list is empty. Cache nothing.
  6. **Connection**: in `src/Cookdown.Scom.Mcp.Adapter/Connection/ManagementGroupConnection.cs`, add `private readonly Lazy<IWorkflowOperations> _workflows`, created in the constructor beside `_objects` as `new Lazy<IWorkflowOperations>(() => new WorkflowOperations(this))`. Add `public IWorkflowOperations Workflows => _workflows.Value;`, documented as "The workflow operations area for this connection, created on first use."
  7. **Host**: add `src/Cookdown.Scom.Mcp.Host/Tools/WorkflowTools.cs`, modelled on `ObjectTools.cs`:
     - `WorkflowDetailResult` with `workflow` and `error` members (`JsonPropertyName`, omitted when null).
     - `[McpServerToolType] public sealed class WorkflowTools` taking `IAuthorisedScomConnection` by constructor.
     - The tool method, with `Name = "scom_get_workflow"`, `Title = "Get one workflow"`, `ReadOnly = true`, `Idempotent = true`, `OpenWorld = false` and `UseStructuredContent = true`. A comment above it says that 8,000 repeats `WorkflowKnowledgeArticle.MaximumTextLength` (plan, complexity tracking). Its fixed `[Description]` says every point in the contract's Description row.
     - The parameter: `[Description("Required. The monitor's or rule's GUID, for example an alert's raisedBy.id. The alert's own id is not a workflow ID.")] string workflowId`.
     - When `Guid.TryParse` fails, return [R11](research.md#r11-input-and-errors)'s malformed-ID error without calling SCOM.
     - Then `_connection.UseManagementGroup(c => c.Workflows.GetWorkflow(guid))`. A null result returns `"No monitor or rule has ID " + guid.ToString("D") + "."`. Catch the missing-SDK case and other exceptions exactly as `GetObject` does.
     - The existing `WithToolsFromAssembly()` in `Program.cs` registers the class. Do not change `Program.cs`.

  Commit the Core, Adapter and Host changes together as one code commit.

- [X] T004 [US1] Write `specs/008-workflow-details/tests/test-workflow-details-happy.ps1` and `test-workflow-details-not-found.ps1` as in the [test-script contract](contracts/test-scripts.md). Model them on `specs/005-alert-details/tests/test-alert-details-happy.ps1`, which makes two calls and matches roles by ID, and on `specs/007-object-details/tests/test-object-details-not-found.ps1`. Keep that structure: the `-Profile` parameter, configuration checks before the harness, the `tests/Invoke-McpTest.ps1` call, one `PASS` or `FAIL` line per assertion, and `tests/Save-McpTestResult.ps1` on success.
  - `specs/008-workflow-details/tests/test-workflow-details-happy.ps1` reads `tests/fixtures/local/expected-workflow-details.json`.
    - It checks that every key the README lists is present and of the right form: GUIDs parse, `managementPackSealed` values are booleans, and names and phrases are non-empty. It exits 1 naming any gap before starting Claude Code.
    - It prompts as the contract says and matches results to roles by `workflow.id`.
    - It prints assertions 1 to 16, with lines naming the role, and puts `notes` as the contract says.
  - `specs/008-workflow-details/tests/test-workflow-details-not-found.ps1` reads only `alertId` from the same file and exits 1 if it is missing or not a GUID. It prompts for one call with `workflowId` set to it, and prints assertions 1 to 5.

  Commit the two scripts in their own commit, separate from the code.

- [X] T005 [US1] Prove both paths against the lab, with results in `specs/008-workflow-details/tests/results/`, following [quickstart steps 2 to 5](quickstart.md#step-2-build):
  1. Confirm the build from T003, and that the description in `WorkflowTools.cs` says 8,000, matching `WorkflowKnowledgeArticle.MaximumTextLength`.
  2. If the lab has changed since T002, re-run T002 step 6 first. For example, `Cookdown.Lab.Party.Checkout` was rebuilt, or the AD pack was upgraded.
  3. `pwsh specs/008-workflow-details/tests/test-workflow-details-happy.ps1 -Profile test-lab-mcp` exits 0 and writes `specs/008-workflow-details/tests/results/test-workflow-details-happy.json`.
  4. `pwsh specs/008-workflow-details/tests/test-workflow-details-not-found.ps1 -Profile test-lab-mcp` exits 0 and writes `specs/008-workflow-details/tests/results/test-workflow-details-not-found.json`.
  5. Run `pwsh specs/001-mcp-studio-base/tests/test-connection-happy.ps1 -Profile test-lab-mcp` after the lab runs, for the effective identity.

  How to handle problems:
  - A `FAIL` in a story 008 script is fixed in the code (back to T003) or recorded as `disproved`. Don't weaken an assertion.
  - Exception: a happy-path `FAIL` caused only by the fixture changing is a fixture refresh, not a code fix. For example, a pack upgrade changed its version or the product phrase, or an article was removed. Re-run T002 step 6, check that the fixture still meets the criteria, and re-run. Record the refresh in the proof.
  - An `unavailable` entry in the happy result is recorded with its `reason`. If it shows account B cannot read knowledge, that is a blocking condition.
  - If a blocking condition from the spec's Stop condition appears, stop and record `blocked`.

  Keep the new result files local.

- [X] T006 [US1] Record the verdict and overview in `specs/008-workflow-details/proof.md` and `docs/008-workflow-details.md`:
  1. Write `specs/008-workflow-details/proof.md` with the Record items from [quickstart.md](quickstart.md#record), in the style of `specs/007-object-details/proof.md`:
     - the verdict, with the commands used;
     - the SDK reads used, and the L1 to L4 outcomes;
     - the fixture workflows and articles, and how their values were recorded by T002's script, including any T005 refresh;
     - the L4 timings, and the happy result's `notes`: knowledge counts, text lengths and the parent's display name;
     - the exact model and Claude Code version from the result summaries, and the effective identity from T005 step 5;
     - every SC-003 case, marked unverified;
     - the two deviations the plan records (Principles III and IV);
     - the UTC times from every task.

     It links to the spec for the handoff and the out-of-scope list rather than repeating them.
  2. Change the spec header's **Status** to the verdict and its date.
  3. Add a terse `docs/008-workflow-details.md`, in the style of `docs/007-object-details.md`, with:
     - what the operator can do;
     - the verdict;
     - the fewest steps to run it;
     - the material caveat: English first and capped at 8,000 characters; HTML, links, hidden and unreadable articles unverified; the fixture articles live in the lab;
     - links to the proof, spec and contracts.
  4. Search the committed tree for the lab password without printing it, as story 007's T005 step 3 does: `$s = @((Get-Content .claude/scom-test-lab-mcp.json -Raw | ConvertFrom-Json -AsHashtable)['mcpServers'].Values)[0]; git grep -c -F -e $s['env']['SCOM_PASSWORD']`. If the password is in `args` instead, use that value. Record in the proof the date, what was searched and the hit count, which must be 0.

  Commit the proof, the spec header and the overview.
