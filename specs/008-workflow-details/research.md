# Research — 008 Explain one workflow

**Reader**: the implementer of `scom_get_workflow` and its fixture script. Each item gives the decision, the evidence and what was rejected. Items marked **lab check** (L1 to L4) are confirmed in [quickstart](quickstart.md) steps 0 and 1, under account B: L1, L2 and L4 before code is written, and L3 alongside it (tasks T002 and T003 run in parallel). Scratch output stays local; only the outcome is recorded here, in [R14](#r14-lab-check-outcomes).

**Offline evidence (2026-11-19)**: reflection over the installed SCOM 2022 console SDK through `tools/scom/Invoke-ScomSdkProbe.ps1`, with no connection. None of the members named below is `[Obsolete]` unless this page says so.

**Prior validation**: the prototype's validated operations in `prototype/validated-operations`: C06 (MonitorById, RuleById), C40 (KnowledgeArticlesForElement, KnowledgeArticlePack) and A06 and A01 (building, importing and committing an unsealed pack). They were proven against SCOM 2022 (10.22.10118.0) on 2026-11-14 as an Operations Manager Administrator. The knowledge findings are in `prototype/specs/032-q31-knowledge-article/research.md`. Account B's role is not the same, so L2 re-runs the knowledge read under account B.

## R1 The workflow read

**Decision**: `Group.Monitoring.GetMonitor(id)`. On `ObjectNotFoundException`, `Group.Monitoring.GetRule(id)`. On `ObjectNotFoundException` again, null, which becomes "No monitor or rule has ID <id>." These are the calls story 005 already makes (`AlertOperations.ReadMonitor` and `ReadRule`). The workflow's `GetManagementPack()` is read with it, as story 005 does. Any other exception from these reads is the call's `error`.

From the one workflow found: `Name`, `DisplayName` and `Description` (empty is left out, through `ScomValues.NullIfEmpty`), and `Category` ([R2](#r2-category)). For a monitor, `monitorType` is `unit` for `ManagementPackUnitMonitor`, `aggregate` for `ManagementPackAggregateMonitor` and `dependency` for `ManagementPackDependencyMonitor`.

**Evidence**: offline reflection. The three monitor types derive from `ManagementPackMonitor`. The SDK's only other public subclasses, `UnitMonitor`, `InternalRollupMonitor` and `ExternalRollupMonitor`, are `[Obsolete]` and derive from one of the three, so three `is` checks cover every monitor. **Lab check L1** records the fixture monitor's runtime type. Looking for a monitor first costs a rule one extra lookup. IDs are unique across pack elements, so the order never changes the answer.

**Rejected**: a `kind` input (the owner chose `workflowId` only); `GetMonitors` or `GetRules` with an ID criterion, which gives nothing over the keyed lookup.

## R2 Category

**Decision**: `Category.ToString()`, SCOM's own name, for example `ConfigurationHealth`. A value outside the enum prints as its number, as story 004 does for an unknown severity.

**Evidence**: offline, `Category` is `ManagementPackCategoryType`, declared on both `ManagementPackMonitor` and `ManagementPackRule`. Its names are PerformanceCollection, Operations, EventCollection, StateCollection, SoftwareAndUpdates, Alert, System, Custom, AvailabilityHealth, PerformanceHealth, ConfigurationHealth, SecurityHealth, Discovery, Notification, DSIntegration, ConnectorFramework, ExceptionMonitoring, Maintenance and None. **Lab check L1** records the fixture monitor's and rule's values.

**Rejected**: console words. The console has no other name for a category.

## R3 Target and parent

**Target decision**: `Group.EntityTypes.GetClass(workflow.Target.Id)`, mapped to story 007's `ObjectClassRef` (ID, name, display name). Story 005 uses the same lookup for an alert's class. Any exception puts `target` in `unavailable` ([R10](#r10-partial-failure-and-unreadable-articles)).

**Parent decision**: monitors only. `ParentMonitorID` null means no parent: the monitor is the top of its tree, such as `System.Health.EntityState`. Otherwise `Group.Monitoring.GetMonitor(ParentMonitorID.Id)`, mapped to `ParentMonitorRef` (ID, name, display name). Any exception puts `parent` in `unavailable`.

**Evidence**: offline, `Target` is `ManagementPackElementReference<ManagementPackClass>` on both workflow types, and `ParentMonitorID` is `ManagementPackElementReference<ManagementPackAggregateMonitor>` on `ManagementPackMonitor`. Both expose `Id`. **Lab check L1** records the fixture monitor's parent and both targets.

**Rejected**: `Target.GetElement()` and `ParentMonitorID.GetElement()`. They resolve through the workflow's pack references, which this codebase has not used yet, while the keyed lookups are proven by story 005.

## R4 Packs

**Decision**: one mapping for every pack in the result, used for the workflow's pack and each article's pack: `Name`, `DisplayName` (empty is left out), `Version.ToString()` and `Sealed`, as `WorkflowPackRef`. Story 005's `ManagementPackRef`, which has no version, does not change.

**Evidence**: offline, `ManagementPack.Version` is `System.Version`, so `ToString()` gives the four-part version. `Sealed` is `bool`. `GetManagementPack()` is declared on `ManagementPackElement` and, for articles, on `ManagementPackElementInfo`.

## R5 The knowledge read

**Decision**: `Group.Knowledge.GetKnowledgeArticles(new ManagementPackKnowledgeArticleCriteria("KnowledgeReferenceId = '<id>'"))`, with the ID in `D` format and invariant culture. It is read on every call and never cached (FR-004). Any exception puts `knowledge` in `unavailable`, and `knowledge` is left out.

**Evidence**: prototype C40 (`KnowledgeArticlesForElement`) returns every article on the element, in every language and from every pack, with `Visible` as stored, in one fetch with no paging. A `TOP` term is refused. The lab's largest element had 18 articles, and a fetch took about 25 ms. The prototype treats `InvalidDatabaseDataException` from the fetch as unreadable content; here it lands in `unavailable`. Offline, `ManagementGroup.Knowledge` is `IKnowledgeManagement`, with `GetKnowledgeArticles` overloads taking nothing, criteria, a `ManagementPackElement`, a `ManagementPackSubElement` or a `Guid`. **Lab check L2** repeats the read under account B.

**Rejected**: `GetKnowledgeArticles(ManagementPackElement)`, which reveals the languages of hidden articles (the prototype's Q03 correction). `GetKnowledgeArticles(Guid)` is present, but what its GUID selects is unverified. A server-side `LanguageCode` term would narrow the read to one language, but the English rule ([R6](#r6-choosing-articles)) needs several codes, and one round trip already returns everything. No SDK path bounds the row count, so the fetch is bounded only by how many articles packs attach to one element (the prototype's recorded exception OD-3).

## R6 Choosing articles

**Decision**, in order:

1. Drop every article with `Visible` false. It is never counted, mapped or logged (FR-003).
2. Language: an English article is one whose `LanguageCode` starts with `EN` (ordinal, ignoring case). If any visible article is English, keep every English one. Otherwise keep the articles whose code equals the first code in ordinal order among the visible ones.
3. For each kept article: its pack ([R4](#r4-packs)); `type` is `product` when that pack is sealed and `company` when it is not; its text ([R7](#r7-maml-text) or [R8](#r8-html-text)) and the cap ([R9](#r9-text-cap)).
4. Order: product, then company; within each, by pack name, then language, then article ID, all ordinal.

**Evidence**: offline, over the .NET Framework 4.8 culture table on the test machine. The Windows three-letter code of every English culture is one of ENA, ENB, ENC, ENE, ENG, ENH, ENI, ENJ, ENL, ENM, ENN, ENP, ENS, ENT, ENU, ENW and ENZ. No culture of another language has a code that starts with EN, and English cultures without a Windows code report ZZZ. So the prefix test equals "a code for English" for every code Windows assigns. Classification by the article pack's sealed flag is the owner's rule (spec Clarifications). The prototype verified the two cases where it agrees with "own pack is product". The rule's own-pack article is the happy path's check of the case where they differ.

**Rejected**: a `CultureInfo` lookup per code, which gives the same answer, more slowly, and depends on the host's culture data.

## R7 MAML text

**Decision**: parse with the prototype's verified reader settings (`KnowledgeMaml.Parse`): `ConformanceLevel.Fragment`, `DtdProcessing.Prohibit`, `XmlResolver = null`, comments and processing instructions ignored, the `maml` prefix declared up front as `http://schemas.microsoft.com/maml/2004/10`, and `MaxCharactersInDocument` of 100,000. Then walk the elements in document order, matching on local name:

- `title` and `para`: one line each.
- A `para` inside a `listItem`: one line that starts with `- `.
- `row`: one line, its `entry` texts joined with ` | `.
- `navigationLink`: its `linkText` text. When its `uri` element's `href` starts with `http://` or `https://` (ignoring case), the text is followed by ` (<href>)`. Any other target is dropped.
- Any other element: its children, in order. Text outside the elements above joins the current line.

A `para`, `title`, list, table, row or entry nested inside a line is kept apart from its neighbours by a space, so two paragraphs in one table entry do not run together. Within a line, each run of whitespace becomes one space and the line is trimmed. Empty lines are dropped, and lines are joined with `\n`. The cap ([R9](#r9-text-cap)) comes last. A parse failure, for example a DTD or malformed XML, makes the article unreadable ([R10](#r10-partial-failure-and-unreadable-articles)).

**Evidence**: prototype C40 and `KnowledgeMaml` (DTD prohibited, no resolver). Company MAML written through the SDK parses with them. The console's company-knowledge shape is `maml:section`, `maml:title`, `maml:para`, `maml:list` and `maml:listItem` (prototype `CompanyKnowledgeMaml`). The link shape (`navigationLink` holding `linkText` and `uri` with `href`) comes from the MAML 2004/10 schema and has not been seen in the lab. **Lab check L2** looks for one in the fixture monitor's product article; if there is none, links stay unverified (SC-003).

**Rejected**: returning MAML; a MAML-to-Markdown converter, which needs more rules than the spec asks for; `XmlDocument`, which gives no reason to differ from the verified reader.

## R8 HTML text

**Decision**:

1. Undo SCOM's storage escaping once: `&lt;` to `<` and `&gt;` to `>`, then `&amp;` to `&`. In this order, exactly one level is undone.
2. Remove comments, then `script` and `style` elements with their content. An unclosed comment, `script` or `style` runs to the end of the article.
3. Collapse every run of whitespace in the source, line breaks included, to one space. Only markup makes a line.
4. An `a` element whose own `href` attribute starts with `http://` or `https://` becomes its text followed by ` (<href>)`. Any other `a` element becomes its text. The attributes are read in turn, so `data-href`, or `href=` inside another attribute's value, is never taken for it. A link's text never spans another link's start, so an unclosed anchor cannot swallow the next link.
5. A `tr` becomes one line of its `td` and `th` texts joined with ` | `, as a MAML row is. `br`, and the start and end tags of `p`, `div`, `h1` to `h6`, the list and table containers, `blockquote`, `pre`, `hr` and the HTML5 sectioning elements, become line breaks. A line from an `li` starts with `- `.
6. Remove every remaining tag.
7. Decode the authored HTML's own entities once, with `WebUtility.HtmlDecode`. This comes after tag removal, so decoded text can never become markup.
8. Whitespace and lines as in [R7](#r7-maml-text), then the cap.

Steps 2 to 5 were widened in the review, before the HTML branch had any lab evidence. Ending lines only at the end tags joined words across cells and unclosed paragraphs. Source line breaks were kept as lines. A loose `href` match could show an address the link does not point to. Unclosed `script` and comments leaked their content.

The regular expressions have a one-second match timeout. A timeout makes the article unreadable.

**Evidence**: prototype correction R2 on the C40 page. HTML written through the SDK and HTML written by hand in pack XML both read back with exactly one level of `&`, `<` and `>` escaping, with quotes unchanged: decode once, never twice. The fixture workflows have no HTML article, so HTML is unverified (SC-003).

**Rejected**: an HTML parser package, which is a new dependency for an unverified branch (Principle V); `HtmlDecode` before tag removal, which would turn escaped `&lt;script&gt;` text into markup.

## R9 Text cap

**Decision**: `WorkflowKnowledgeArticle.MaximumTextLength = 8000`, the owner's value and its one definition. Text longer than that is cut to 8,000 characters, or one fewer when the cut would split a surrogate pair, and `truncated` is true. The cap counts characters of the plain text, after R7 or R8, not of the stored MAML or HTML.

The surrogate-safe cut is a private helper in the workflow area. It repeats story 005's `CapContext` rule rather than sharing it: sharing would change story 005's area and require re-running story 005's scripts, for three lines.

## R10 Partial failure and unreadable articles

**Decision**: the workflow read ([R1](#r1-the-workflow-read)) is unguarded. `target`, `parent` and `knowledge` each run in their own `try`/`catch (Exception)`. A catch leaves the member null and adds `new UnavailablePart(part, ex.Message)`.

Inside `knowledge`, each kept article is mapped in its own `try`/`catch`. An article is left out when its pack cannot be read, when it has both MAML and HTML or neither, or when R7 or R8 fails. It then adds `UnavailablePart("knowledge", "<pack name, or the article ID when the pack is unknown> <language> article could not be read: <message>")`, and the other articles are still returned.

Expected outcomes never reach `unavailable`: a rule (no parent read), a monitor with no `ParentMonitorID`, and no visible article (an empty list).

`UnavailablePart` (story 007, `Core/Objects`) is the one shape for this. This story adds its constants `Target = "target"`, `Parent = "parent"` and `Knowledge = "knowledge"`, and widens its summary from "a part of an object's detail" to "a part of a detail result". `scom_get_object`'s behaviour does not change, so its scripts are not re-run.

**Not exercised**: a part cannot be made to fail in the lab without breaking a read, so a part listed in `unavailable`, and an unreadable article, are unverified in SC-003.

## R11 Input and errors

**Decision**, as story 007's R8:

- A `workflowId` that is not a GUID: `workflowId must be a monitor or rule GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e. An alert's raisedBy.id is a workflow ID; the alert's own id is not.` SCOM is not reached.
- Not found: `No monitor or rule has ID <id>.`, with the ID in lower-case `D` format.
- A missing SDK: `ScomSdkResolver.NotFoundMessage`. Any other exception: its message.

None is an MCP error.

## R12 Caching and cost

**Decision**: nothing is cached. A call makes at most two workflow lookups, then one class, one parent monitor, one knowledge fetch and one pack per kept article, each a keyed read. Knowledge must never be cached (FR-004). The constitution allows caching classes, monitors and packs, but no measured need exists. **Lab check L4** records each read's time.

## R13 Fixture and lab write

**Decision**: a lab-write script, `specs/008-workflow-details/tests/Set-KnowledgeFixture.ps1 -ManagementServer <server> -AllowLabWrite`, run inside `tools/scom/Invoke-ScomPowerShell.ps1`, as story 006's maintenance fixture is. It is never run by a build or a test script. It is idempotent: an article that already exists for the same workflow, language and pack is left as it is. It:

1. Reads story 005's two alert IDs from `tests/fixtures/local/expected-alert-details.json` and resolves their workflows through each alert's `MonitoringRuleId`. Story 005's proof found that this equals the workflow's ID for both kinds of alert.
2. Creates the unsealed pack `Cookdown.Lab.Knowledge` if it is missing, by the prototype's A06 route: `new ManagementPack(name, name, new Version(1, 0, 0, 0), group)`, a reference to the monitor's pack, `AcceptChanges()`, then `ManagementPacks.ImportManagementPack(pack)`.
3. Adds one `ENU` MAML company article for the monitor to that pack: `new ManagementPackKnowledgeArticle(monitor, "ENU", pack) { MamlContent = ..., Visible = true }`, then `TryAcceptChanges()`, failing on any verification error. This is the prototype's C40 and A11 route.
4. Adds one `ENU` MAML article for the rule to the rule's own pack, `Cookdown.Lab.Party.Checkout`, the same way. The prototype never added an article to the element's own unsealed pack, so this step is unproven, and its failure is a blocking condition.
5. Reads both workflows and their visible English articles back through the SDK, not the tool, and writes `tests/fixtures/local/expected-workflow-details.json` in the [Workflow details format](../../tests/fixtures/README.md#workflow-details). The product phrase is the first 60 characters, ending at a word boundary, of the first `maml:para` without a `navigationLink` in the monitor's English article stored in its own sealed pack, with whitespace collapsed.

Each article written is the console's shape: one `maml:section` with a `maml:title` and one `maml:para` holding the script's fixed phrase.

**Rejected**: the console's knowledge editor, which needs Microsoft Word on the console machine and cannot be scripted; hand-written pack XML, which needs its reference version kept in step with the AD pack.

**Persistence**: `Cookdown.Lab.Knowledge` and the rule's article stay in the lab. If the owner rebuilds `Cookdown.Lab.Party.Checkout` from its source, the rule's article is lost, and the script must be run again.

## R14 Lab check outcomes

Read the two current fixture alerts and follow their workflow IDs. Verify their monitor and rule metadata, compare their visible knowledge articles before and after fixture setup, and time the reads separately. Follow the [quickstart](quickstart.md) and keep the outputs local.
