---

description: "Task list for listing recent alerts"
---

# Tasks: List recent alerts

**Input**: Design documents from `specs/004-recent-alerts/`

**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md), [contracts/scom_list_recent_alerts.md](contracts/scom_list_recent_alerts.md), [contracts/test-scripts.md](contracts/test-scripts.md), [quickstart.md](quickstart.md)

**Tests**: Exactly two, the happy path and the over-limit path (constitution 1.2.0, Principle VI). They are scripts built on story 002's harness and run against the lab. No other tests, and no unit test project.

**Organization**: One user story (US1). There is no foundational phase: story 003 already built the folders, `ManagementGroupConnection.Alerts`, `AlertOperations` and the resolution-state cache.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies on incomplete tasks)
- **[Story]**: Which user story this task belongs to (US1 only)

## Names used throughout

| Item | Value |
|---|---|
| Tool | `scom_list_recent_alerts` |
| Core types | `RecentAlert`, `ResolutionStateRef`, `RecentAlertList` in `src/Cookdown.Scom.Mcp.Core/Alerts/`, namespace `Cookdown.Scom.Mcp.Core.Alerts` |
| Operation area | `IAlertOperations` / `AlertOperations` in `src/Cookdown.Scom.Mcp.Adapter/Operations/Alerts/` (existing) |
| Host tool class | `AlertTools` (adds `RecentAlertsResult`) in `src/Cookdown.Scom.Mcp.Host/Tools/AlertTools.cs` (existing) |
| Harness and save helper (unchanged) | `tests/Invoke-McpTest.ps1`, `tests/Save-McpTestResult.ps1` |
| Story 004 test scripts | `specs/004-recent-alerts/tests/test-recent-alerts-happy.ps1`, `specs/004-recent-alerts/tests/test-recent-alerts-over-limit.ps1` |
| Local results | `specs/004-recent-alerts/tests/results/<script name without .ps1>.json` |
| Fixture configuration (never committed) | `.claude/expected-recent-alerts.json` |
| Custom state (never committed, from story 003) | `.claude/expected-resolution-state.json` |
| Profile (never committed, from story 003) | `.claude/scom-test-lab-mcp.json` |

Use file-scoped namespaces, as the existing files do. Project files do not change.

---

## Phase 1: Setup

**Purpose**: Keep the fixture configuration out of git before anyone writes it.

- [X] T001 Add `.claude/expected-recent-alerts.json` to `.gitignore` at the repo root, under the story 003 entry, with the comment `# Fixture alerts and window start for story 004's tests (lab-specific)`. Change no other entry.

---

## Phase 2: Foundational

None. Story 003 built everything this story builds on. Confirm before starting that `dotnet build -c Release` passes on this branch (it holds story 003's implementation commit).

---

## Phase 3: User Story 1 - List the alerts raised recently (Priority: P1) 🎯 MVP

**Goal**: An operator calls `scom_list_recent_alerts` and gets the alerts raised since a UTC time, newest raised first, at most `limit`, each with its resolution state named, and a `truncated` flag.

**Independent Test**: With the server built, the profile and story 003's custom state file present, and the fixture built and recorded, run [quickstart.md](quickstart.md) steps 2 and 3.

### Implementation for User Story 1

- [X] T002 [P] [US1] Create three Core types in namespace `Cookdown.Scom.Mcp.Core.Alerts` ([research R6](research.md#r6-shapes-core-types-and-where-the-state-name-comes-from)). Each is a `public sealed class` with one constructor that sets get-only properties. No JSON attributes, no SDK types, no package references; the MCP SDK's defaults serialise them camelCase, as story 003 showed in the lab.
  - `src/Cookdown.Scom.Mcp.Core/Alerts/ResolutionStateRef.cs`: `int Code`, `string? Name`. Summary: an alert's resolution state; `Name` comes from the management group's catalogue and is null when the code is not in it.
  - `src/Cookdown.Scom.Mcp.Core/Alerts/RecentAlert.cs`: `Guid Id`, `string Name`, `string Severity`, `string Priority`, `ResolutionStateRef ResolutionState`, `DateTime TimeRaised`, `DateTime LastModified`, `string Source`, `bool IsMonitorAlert`. Summary: `Name` and `Source` are text from SCOM, returned as data; both times are UTC with `Kind` `Utc`.
  - `src/Cookdown.Scom.Mcp.Core/Alerts/RecentAlertList.cs`: `DateTime Since`, `int Limit`, `bool Truncated`, `IReadOnlyList<RecentAlert> Alerts`. Summary: alerts raised at or after `Since` (UTC), newest `TimeRaised` first then `Id`; `Truncated` is true when more were raised in the window than `Alerts` holds.
- [X] T003 [US1] Edit `src/Cookdown.Scom.Mcp.Adapter/Operations/Alerts/IAlertOperations.cs`: add `RecentAlertList GetManagementGroupAlerts(DateTime sinceUtc, int limit);`, documented as "Alerts raised at or after `sinceUtc` (Kind Utc), newest raised first, at most `limit` (1 to 200). State, so never cached." Change nothing else. Depends on T002.
- [X] T004 [US1] In `src/Cookdown.Scom.Mcp.Adapter/Operations/Alerts/AlertOperations.cs`, add the private helpers ([research R4](research.md#r4-times-utc-in-utc-out-on-sqls-datetime-grid), [R10](research.md#r10-building-the-criteria-scoms-expression-text-from-a-small-typed-builder)). Depends on T003.
  - `private static DateTime AsScomUtc(DateTime value)`: `Unspecified` → `DateTime.SpecifyKind(value, DateTimeKind.Utc)`; `Utc` → unchanged; `Local` → `value.ToUniversalTime()`. Put this comment on it: SCOM stores alert times in UTC, but the SDK returns them with `DateTimeKind.Unspecified`; the kind is forced to UTC here without moving the ticks, as Cookdown's connectors do (saas-scom-connector `DataTypeTransformer.FormatDateTime`, ConnectionCenter `ScomAlertForSnow.CreateServiceNowDate`). Never call `ToUniversalTime()` on an `Unspecified` value: it treats it as local time, which a UTC+0 lab cannot catch. Every time read from SCOM in this class goes through this helper.
  - `private static DateTime CeilingToSqlDateTime(DateTime value)`: the earliest SQL `datetime` value at or after `value` (whole milliseconds ending in 0, 3 or 7), keeping `Kind`. Port the prototype's `AlertCriteriaText.CeilingToSqlDateTime` (`prototype/src/Cookdown.Scom.Adapter/Alerts/AlertCriteriaText.cs`). Comment why: SQL rounds a literal to `datetime` precision before comparing, and stored times are already on that grid.
  - `private static string TimeRaisedAtOrAfter(DateTime utc)`: throws `ArgumentException` unless `utc.Kind == DateTimeKind.Utc`; returns `"TimeRaised >= '" + utc.ToString("yyyy'-'MM'-'dd'T'HH':'mm':'ss'.'fff", CultureInfo.InvariantCulture) + "'"`. No `Z`. Comment: `MonitoringAlertCriteria` takes only SCOM's expression text (no public XML constructor), the SDK passes the literal through to the server unchanged, and this is the only place criteria text is built; only typed values reach it.
  - `private const int MaximumRead = 10000;` with a comment: the readers' largest `BufferSize` (prototype, Runtime).
- [X] T005 [US1] In the same file, add the count and the narrowing ([research R2](research.md#r2-getting-the-newest-limit-alerts-with-a-bounded-read-narrow-the-window-by-counting)). Depends on T004.
  - `private int CountRaisedAtOrAfter(DateTime utc)` → `Connection.Group.OperationalData.GetMonitoringAlertsCount(new MonitoringAlertCriteria(TimeRaisedAtOrAfter(utc)))`.
  - `private DateTime FindCutoff(DateTime sinceUtc, int limit)`, called only when the window's count is over `limit`. Comment at the top: the alert readers return rows newest **last-modified** first and cannot be asked for another order (research R1), so the first rows read are not the newest raised; instead, find the latest whole second whose count is still at least `limit`, so the sub-window from there holds every one of the newest `limit`.
    - `lo = sinceUtc` (its count is known to be over `limit`).
    - `hi` = `DateTime.UtcNow.AddDays(1)` rounded **up** to a whole second, `Kind` `Utc`. If `CountRaisedAtOrAfter(hi) >= limit`, throw `InvalidOperationException("At least " + limit + " alerts are dated more than a day in the future, so the newest cannot be found.")`.
    - While `hi - lo > TimeSpan.FromSeconds(1)`: `mid` = `lo + (hi - lo) / 2` rounded **down** to a whole second (`Kind` `Utc`); if `CountRaisedAtOrAfter(mid) >= limit` then `lo = mid`, else `hi = mid`.
    - Return `lo`.
- [X] T006 [US1] In the same file, implement `GetManagementGroupAlerts` ([research R3](research.md#r3-the-read-the-partial-reader-with-two-columns-the-prototype-did-not-prove), [R6](research.md#r6-shapes-core-types-and-where-the-state-name-comes-from), [contract](contracts/scom_list_recent_alerts.md#the-read)). Depends on T005.
  - Guard: `sinceUtc.Kind` must be `Utc` (`ArgumentException`); `limit` from 1 to 200 (`ArgumentOutOfRangeException`). The Host checks first; these are for programming errors.
  - `since = CeilingToSqlDateTime(sinceUtc)`; `total = CountRaisedAtOrAfter(since)`.
  - If `total == 0`, return `new RecentAlertList(since, limit, false, <empty read-only list>)` without opening a reader.
  - `cutoff = total > limit ? FindCutoff(since, limit) : since`. Let `expected` be the count at `cutoff` (`total`, or the last count `FindCutoff` saw at `lo`; returning it alongside is fine, or count once more). If `expected > MaximumRead`, throw `InvalidOperationException` saying more than 10,000 alerts were raised within one second of the cut-off.
  - Open `Connection.Group.OperationalData.GetPartialMonitoringAlertReader(new MonitoringAlertCriteria(TimeRaisedAtOrAfter(cutoff)), null, properties)` in a `using`, where `properties` is exactly `MonitoringAlertProperty.Id, Name, Parameters, Severity, Priority, ResolutionState, TimeRaised, MonitoringObjectDisplayName, IsMonitorAlert, LastModified`, each once. Comment: `LastModified` is required or the server refuses the query; `Parameters` makes `Name` the formatted name and is not returned; the `lastModified` argument is a changed-since filter and stays `null`.
  - Set `BufferSize = Math.Min(Math.Max(expected + 1, 100), MaximumRead)`. Read rows with `Read()` / `GetPartialMonitoringAlert()`. If a row would be the 10,001st, throw the same `InvalidOperationException` as above.
  - Map each row (an `IDictionary<MonitoringAlertProperty, object>`) to an intermediate value. If the dictionary has no key for `TimeRaised` or `MonitoringObjectDisplayName`, throw `InvalidOperationException("The partial alert reader did not return " + <property name> + ".")`, so the R3 blocking condition shows plainly in `error`. Values: `Id` as `Guid`; `Name` and `MonitoringObjectDisplayName` as `string`; `Severity`, `Priority` and `ResolutionState` through `Convert.ToInt32(value, CultureInfo.InvariantCulture)`; `TimeRaised` and `LastModified` as `DateTime` through `AsScomUtc`; `IsMonitorAlert` as `bool`.
  - Name `Severity` with `Enum.GetName(typeof(ManagementPackAlertSeverity), n)` and `Priority` with `Enum.GetName(typeof(ManagementPackWorkflowPriority), n)` (namespace `Microsoft.EnterpriseManagement.Configuration`), falling back to the number as invariant text.
  - Sort all rows by `TimeRaised` descending, then `Id` ascending; `truncated = total > limit || rows.Count > limit`; keep the first `limit`.
  - Build one `Dictionary<int, string>` from `GetResolutionStates()` (the cached catalogue) per call, and set each row's `ResolutionStateRef(code, name-or-null)`. No static table, no per-alert SDK call.
  - Return `new RecentAlertList(since, limit, truncated, new ReadOnlyCollection<RecentAlert>(array))`. Cache nothing.
  - Never filter or sort on `LastModified`.
- [X] T007 [US1] Edit `src/Cookdown.Scom.Mcp.Host/Tools/AlertTools.cs` per [the tool contract](contracts/scom_list_recent_alerts.md) ([research R5](research.md#r5-inputs-parsed-and-checked-in-the-host-before-scom)). Depends on T006.
  - Add `public sealed class RecentAlertsResult` with `[JsonPropertyName]` `since` (`DateTime?`), `limit` (`int?`), `truncated` (`bool?`), `alerts` (`IReadOnlyList<RecentAlert>?`) and `error` (`string?`), each with `[JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]`.
  - Add `ListRecentAlerts([Description("Optional. ISO 8601 UTC time ending in Z or an offset, for example 2026-11-18T09:00:00Z. Lists alerts raised at or after it. Default: 24 hours ago.")] string? since = null, [Description("Optional. Most alerts to return, 1 to 200. Default: 25.")] int? limit = null)` with `[McpServerTool(Name = "scom_list_recent_alerts", Title = "List recent alerts", ReadOnly = true, Idempotent = true, OpenWorld = false, UseStructuredContent = true)]` and `[Description]` set to the contract's exact description text.
  - Before any SCOM call: `limit ?? 25`, and if outside 1 to 200 return `Error = "limit must be from 1 to 200."`. For `since`: `null` → `DateTime.UtcNow.AddHours(-24)`; otherwise require it to match `(Z|z|[+-]\d{2}:\d{2})$` and parse with `DateTimeOffset.TryParse(since, CultureInfo.InvariantCulture, DateTimeStyles.None, out var value)`, using `value.UtcDateTime`; on either failure return `Error = "since must be an ISO 8601 UTC time ending in Z or an offset, for example 2026-11-18T09:00:00Z."`.
  - Then the same try/catch shape as `ListResolutionStates`: `var list = _connection.UseManagementGroup(c => c.Alerts.GetManagementGroupAlerts(sinceUtc, limitValue));` and return `since`, `limit`, `truncated`, `alerts` from it; `ScomSdkResolver.IsMissingSdk(ex)` → `NotFoundMessage`; any other exception → `ex.Message`.
  - No SDK `using` in this file. Do not change `ListResolutionStates` or `ResolutionStatesResult`.
- [X] T008 [US1] Build with `dotnet build -c Release`, passing with warnings as errors. Then check: `Microsoft.EnterpriseManagement` appears in the Host only in `Sdk/ScomSdkResolver.cs`; `ToUniversalTime` appears in `AlertOperations.cs` only inside `AsScomUtc`; `TimeRaised >=` appears only in `TimeRaisedAtOrAfter`; `LastModified` is never used in a criteria string or a sort. Depends on T007.
- [X] T009 [P] [US1] Create `specs/004-recent-alerts/tests/test-recent-alerts-happy.ps1` per [contracts/test-scripts.md](contracts/test-scripts.md), structured like `specs/003-resolution-states/tests/test-resolution-states-happy.ps1`:
  - `#Requires -Version 7`; one mandatory `-Profile` parameter; repo root three levels up from `$PSScriptRoot`.
  - **Configuration**: read `<root>/.claude/expected-recent-alerts.json` and `<root>/.claude/expected-resolution-state.json` with the checks in the contract's [Configuration](contracts/test-scripts.md#configuration) section (copy story 003's custom-state checks). On any problem print `FAIL configuration: <what>` and `exit 1` before calling the harness.
  - **Run**: `& "<root>/tests/Invoke-McpTest.ps1" -Profile $Profile -Tool scom_list_recent_alerts -Prompt "Call the scom_list_recent_alerts tool once with since set to $since and limit set to 200, then report its result."`. Keep `$LASTEXITCODE`; parse with `ConvertFrom-Json -Depth 50`.
  - **Print** the summary as it is (no redaction in the script; see the contract's [Redaction](contracts/test-scripts.md#redaction) section).
  - Non-zero harness exit: `FAIL harness: <failure>` and `exit 1`.
  - **Assertions** 1 to 14 from the contract's [Happy path](contracts/test-scripts.md#happy-path), one `PASS <name>` or `FAIL <name>: <detail>` line each, naming fixture alerts by role. Parse times with `[DateTimeOffset]::Parse($s, [Globalization.CultureInfo]::InvariantCulture)`. Index the built-in names by key with a plain hashtable of `[int]` keys (story 003's script hit a bug indexing an ordered dictionary by integer). A missing or `$null` result is a `FAIL`, never a throw. If any line is `FAIL`, `exit 1`.
  - **Save** through `tests/Save-McpTestResult.ps1` (which redacts secrets and checks for the profile's password) with the summary, `-ResultPath "<root>/specs/004-recent-alerts/tests/results/test-recent-alerts-happy.json"`, `-Test test-recent-alerts-happy`, the assertion lines and `-Notes @{ rowCount = <rows>; sinceEchoed = <since> }`. Exit with its exit code.
- [X] T010 [P] [US1] Create `specs/004-recent-alerts/tests/test-recent-alerts-over-limit.ps1`, sharing T009's structure:
  - Reads only `.claude/expected-recent-alerts.json` (for `since` and the GUIDs used to name roles in `rolesReturned`).
  - Prompt: `"Call the scom_list_recent_alerts tool once with since set to $since and limit set to 2, then report its result."`
  - Assertions 1 to 7 from the contract's [Over limit](contracts/test-scripts.md#over-limit).
  - Same printing and saving; save to `specs/004-recent-alerts/tests/results/test-recent-alerts-over-limit.json` with `-Test test-recent-alerts-over-limit` and `-Notes @{ rolesReturned = @(<role or id of each row>) }`.
- [ ] T011 [US1] **Owner, by hand** (an agent must not do this). Build the fixture in the lab per [research R8](research.md#r8-fixture-and-test-configuration) and the [spec's fixture table](spec.md#lab-fixture):
  - Choose `since`. Before it: the before-window alert. After it: trap older, then trap newer, then the custom-state alert (roles may share an alert, except before-window).
  - Then, in order: modify trap newer; modify trap older (for example set it to story 003's custom state); modify the before-window alert. Keep all four out of the Closed state.
  - Write `.claude/expected-recent-alerts.json` and confirm with `git status` that it does not appear.
  - From the console, record each fixture alert's time raised and last modified, and confirm fewer than 200 alerts were raised since `since`.

  If the lab cannot hold the fixture, record `blocked` with that condition in T014 and stop.
- [X] T012 [US1] **Happy path** ([quickstart step 2](quickstart.md#step-2-happy-path)), on the test machine with the T008 build: `pwsh specs/004-recent-alerts/tests/test-recent-alerts-happy.ps1 -Profile test-lab-mcp`. Pass: exit 0, every line `PASS`, result written. If `error` says the reader did not return `TimeRaised` or `MonitoringObjectDisplayName` (or refused them), that is the R3 blocking condition: record it in T014 and stop for a scope decision. If only the "fixture armed" line fails, fix the fixture (T011), not the code. Depends on T008, T009, T011.
- [X] T013 [US1] **Over limit** ([quickstart step 3](quickstart.md#step-3-over-limit)), soon after T012: `pwsh specs/004-recent-alerts/tests/test-recent-alerts-over-limit.ps1 -Profile test-lab-mcp`. Pass: exit 0, every line `PASS`, result written. Depends on T008, T010, T011.

If a run is blocked (the exe cannot run, the lab cannot be reached, account B is refused the read, or the partial reader refuses a column), record `blocked` with the first blocking condition in T014 and stop. Do not work around it.

**Checkpoint**: both tests have run against the lab; two local results exist if both passed.

---

## Phase 4: Polish & Cross-Cutting Concerns

- [X] T014 Write `specs/004-recent-alerts/proof.md`, the story's canonical record (Principle VII), in the shape of `specs/003-resolution-states/proof.md`. Depends on T012, T013.
  - What the operator can now do, linking to the spec and the tool contract.
  - Setup: building the fixture and `.claude/expected-recent-alerts.json`, linking to [research R8](research.md#r8-fixture-and-test-configuration) and the [test-script contract](contracts/test-scripts.md#configuration).
  - How to run the two tests (link to the quickstart).
  - **Proof record**: the verdict (with the first blocking condition if blocked); the scripts used; each fixture alert's raised and last-modified times as offsets from `since` (SC-003); the SDK read used and the happy path's row count; the over-limit `rolesReturned` against the happy path's first two rows, as an observation of FR-009, not a result; the exact model and Claude Code version; the effective identity from the latest `scom_test_connection` run; every spec edge case and the two unverified traps (truncated list is the newest `limit`; non-UTC criteria, including whether a `Z` literal would be shifted) listed as **unverified**; wall-clock, active and lab waiting time; the agent's judgement, if an agent ran the build, as a note.
  - Real lab values as they are (constitution 1.3.0, Redaction); `<redacted>` only for a password or secret key.
- [X] T015 Secret search (SC-004): run `git grep -i -F -- "<password>"` with the lab profile's `SCOM_PASSWORD` on the tree and on `git diff --cached`, and confirm no hits; also confirm no screenshot shows it. Lab names, alert names, sources and IDs may appear. Do it by hand, or have the agent run it without printing the password. Depends on T014.
- [X] T016 After the verdict, add `docs/004-recent-alerts.md`, a terse overview in the style of `docs/003-resolution-states.md`: what the tool does in one sentence; the verdict; the fewest steps to run it (build, then call `scom_list_recent_alerts`, or run the two scripts); links to the proof, the spec and both contracts. Depends on T014.

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: none.
- **User Story 1 (Phase 3)**:
  - T002, then T003, T004, T005, T006, T007 and T008 in order (T004 to T006 share one file).
  - T009 and T010 need only the contracts and can be written any time after T001.
  - T011 is the owner's and can happen any time.
  - T012 needs T008, T009 and T011. T013 needs T008, T010 and T011, and runs soon after T012.
- **Polish (Phase 4)**: T014 after T012 and T013; T015 and T016 after T014.

### Parallel Opportunities

- T002 (Core) alongside T009 and T010 (scripts).
- T009 and T010 (separate scripts), alongside any code task.
- T011 (owner) alongside anything.

---

## Parallel Example: User Story 1

```text
Task: "Create RecentAlert, ResolutionStateRef and RecentAlertList in src/Cookdown.Scom.Mcp.Core/Alerts/"
Task: "Create specs/004-recent-alerts/tests/test-recent-alerts-happy.ps1"
Task: "Create specs/004-recent-alerts/tests/test-recent-alerts-over-limit.ps1"
Task: "Owner builds the lab fixture and .claude/expected-recent-alerts.json"
```

---

## Implementation Strategy

The story is the MVP; nothing follows it until its verdict (Principle IV).

1. T001–T008: the ignore rule, the code, the build checks. Can be done on any machine with `SCOM_SDK_PATH`.
2. T009–T010: the two scripts.
3. T011: the owner builds the fixture.
4. T012: the happy path. **Stop if blocked**, especially on the R3 condition (the partial reader and `TimeRaised` or `MonitoringObjectDisplayName`).
5. T013: the over-limit path.
6. T014–T016: proof, secret search, then the `docs/` overview.

Timebox: half a day, with a checkpoint at any block.

---

## Notes

- Out of scope, do not add:
  - filters other than `since` and `limit`, a count tool, paging, or a total count in the result;
  - a general criteria builder class (R10 names when one is due);
  - filtering or ordering on `LastModified`, or a non-null `lastModified` argument to any reader;
  - alert detail, description, context, history or knowledge;
  - any write;
  - caching alerts, `InvalidateCaches()`, reconnect, or any call to `ClearCache()`;
  - a wrong-password or missing-SDK test for this tool;
  - changes to `scom_list_resolution_states`, `scom_test_connection`, `tests/Invoke-McpTest.ps1` or `tests/Save-McpTestResult.ps1`;
  - new folders.
- Pass or fail is never decided from the model's text.
- Keep local lab results out of version control.
