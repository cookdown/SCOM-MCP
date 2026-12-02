# Tasks — 005 Explain one alert

**Spec** [spec.md](spec.md) · **Plan** [plan.md](plan.md) · **Research** [research.md](research.md) · **Contracts** [tool](contracts/scom_get_alert.md), [test scripts](contracts/test-scripts.md) · **Run guide** [quickstart.md](quickstart.md)

**Where to build**: on a Windows machine with the SCOM 2022 Operations console installed (for the SDK and the `OperationsManager` module), network access to the lab management group, PowerShell 7.5 or later, the .NET SDK, and Claude Code signed in. Before starting, confirm that `.claude/scom-test-lab-mcp.json` (the lab account B profile) exists and that `tests/fixtures/local/expected-resolution-state.json` and `expected-recent-alerts.json` exist for step 4. These are git-ignored; `.worktreeinclude` copies them into a new worktree. If any is missing, stop and ask the owner.

**Time record**: write the UTC time when each task starts and ends; T005 copies them into the proof.

**Order**: T001 → T002 → T003 → T004 → T005. Each depends on the one before. Nothing runs in parallel: T002 and T003 could, but T003's checks depend on T002's exact result shape, so keep them in order.

## User Story 1 — Explain one alert by its ID

- [X] T001 [US1] *(2026-11-18 21:46Z–21:53Z)* Record the lab fixture and settle research R1 and R2 in `tests/fixtures/local/expected-alert-details.json` and `specs/005-alert-details/research.md`, before writing any product code. Follow [quickstart step 0](quickstart.md#step-0-record-the-fixture-and-run-the-lab-checks-before-any-code):
  1. In `.\tools\scom\Invoke-ScomPowerShell.ps1`, connect with `New-SCOMManagementGroupConnection` to the management server named in the lab profile, and list candidates with `Get-SCOMAlert -ResolutionState 0 | Select-Object Id, Name, IsMonitorAlert, PrincipalName, @{n='ctx';e={$_.Context.Length}}, UnformattedDescription`. Pick one open alert with `IsMonitorAlert` true and one with it false that meet every [Alert details criterion](../../tests/fixtures/README.md#alert-details) (both have a `PrincipalName` and non-empty context; the rule alert's `UnformattedDescription` contains `{0}` or similar and its `Description` does not). Prefer a monitor that stays unhealthy. If no pair qualifies, stop: that is the spec's first blocking condition.
  2. Run the quickstart snippet for both IDs and write the JSON file in the README's format, with values exactly as printed (`managementPackSealed` as a JSON boolean).
  3. R2: from the same output, record under "R2" in `research.md` which of `MonitoringRuleId`, `RuleId` and `ProblemId` equal the workflow's ID on each alert, and which field `GetAlert` will use (`RuleId` unless it is wrong for the monitor alert, then `ProblemId`; if neither partial-reader field is right, use the fallback read in R1).
  4. R1: with `.\tools\scom\Invoke-ScomSdkProbe.ps1 -ManagementServer <server>` (account B's credentials in `SCOM_USERNAME` and `SCOM_PASSWORD`), read the rule alert through `$group.OperationalData.GetPartialMonitoringAlertReader([Microsoft.EnterpriseManagement.Monitoring.MonitoringAlertCriteria]::new("Id = '<rule alert id>'"), $null, <the contract's 20 columns>)`. Record under "R1" whether the server accepted the query, whether `Description` equals the recorded `description`, and whether `Context` has the full length. If any is no, `GetAlert` uses `OperationalData.GetMonitoringAlert(Guid)` instead, and R1 records why.
  Keep scratch scripts and output local. Commit only `research.md`.

- [X] T002 [US1] *(2026-11-18 21:52Z–21:55Z)* Implement `scom_get_alert` as in the [tool contract](contracts/scom_get_alert.md) and [plan](plan.md#approach), then run `dotnet build -c Release` with no new warnings:
  1. **Core**, in `src/Cookdown.Scom.Mcp.Core/Alerts/`: add `AlertDetail.cs`, `AlertSource.cs`, `AlertClassRef.cs`, `AlertWorkflow.cs`, `ManagementPackRef.cs` and `AlertContext.cs`, immutable classes with constructor-set, get-only properties and XML doc comments in the style of `RecentAlert.cs`, members exactly as in the contract's Types table, nullable where it marks `?`. `AlertWorkflow.Kind` is the string `monitor` or `rule`. `AlertContext` holds `public const int MaximumLength = 8000;`, "the one definition of the context cap (owner's value, product policy)". Times are UTC with `DateTimeKind.Utc`. Reuse `ResolutionStateRef`.
  2. **Adapter**: add `AlertDetail? GetAlert(Guid id);` to `src/Cookdown.Scom.Mcp.Adapter/Operations/Alerts/IAlertOperations.cs`, documented as "state, never cached; null when SCOM has no alert with this ID". Implement it in `AlertOperations.cs`:
     - Read with the method T001 settled (R1). For the partial reader, build criteria in one new private method `IdEquals(Guid id)` returning `"Id = '" + id.ToString("D") + "'"`, select the contract's 20 columns (including `LastModified`, which the server requires, and `Parameters`, which makes `Name` and `Description` formatted), dispose the reader, and return null when it yields no row. Read values with the existing `Required`, `NameOf` and `AsScomUtc` helpers.
     - Workflow ID from the field T001 settled (R2). If `IsMonitorAlert`, call `Connection.Group.Monitoring.GetMonitor(id)`, else `GetRule(id)`. On `null` or `ObjectNotFoundException`, set only `Kind` and `Id`. Otherwise set `Name`, `DisplayName` and `ManagementPack` from `GetManagementPack()` (`Name`, `DisplayName`, `Sealed`).
     - Class: `Connection.Group.EntityTypes.GetClass(classId)`. On `null` or `ObjectNotFoundException`, keep only `Id`.
     - State name from `GetResolutionStates()` by code, or null when the code is not in the catalogue.
     - Context: `null` or empty gives `Data = ""` and `Truncated = false`. Longer than `AlertContext.MaximumLength`: cut to that length, one character shorter if the last kept character is a high surrogate, and set `Truncated = true`.
     - `Owner`, `Path` and `Computer` (from `PrincipalName`) are null when SCOM gives null or empty.
     - Cache nothing new.
  3. **Host**: in `src/Cookdown.Scom.Mcp.Host/Tools/AlertTools.cs`, add `AlertDetailResult` with `alert` and `error` members (`JsonPropertyName`, omitted when null, like `RecentAlertsResult`), and the tool method with the contract's listing: `Name = "scom_get_alert"`, `Title = "Get one alert"`, `ReadOnly = true`, `Idempotent = true`, `OpenWorld = false`, `UseStructuredContent = true`, the contract's fixed description, and one required `string id` parameter with a `[Description]`. When `Guid.TryParse` fails, return `error: "id must be an alert GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e."` without calling SCOM. Otherwise call `_connection.UseManagementGroup(c => c.Alerts.GetAlert(guid))`; a null result returns `error: "No alert has ID " + guid.ToString("D") + "."`. Catch the missing-SDK case and other exceptions exactly as `ListRecentAlerts` does.
  Commit the Core, Adapter and Host changes together as one code commit.

- [X] T003 [US1] *(2026-11-18 21:53Z–21:54Z)* Write the two test scripts as in the [test-script contract](contracts/test-scripts.md), modelled on `specs/004-recent-alerts/tests/test-recent-alerts-happy.ps1` for structure: `-Profile` parameter, configuration checks before the harness, the `tests/Invoke-McpTest.ps1` call, one `PASS` or `FAIL` line per assertion, and `tests/Save-McpTestResult.ps1` on success.
  - `specs/005-alert-details/tests/test-alert-details-happy.ps1` reads `tests/fixtures/local/expected-alert-details.json`. It checks every key the README lists, including that the rule alert's `description` is present, and exits 1 naming any gap before starting Claude Code. It prompts for two calls (monitor alert, then rule alert), matches results to roles by `alert.id` case-insensitively, prints assertions 1 to 13 with the role in each per-role line, and puts `notes` as the contract says.
  - `specs/005-alert-details/tests/test-alert-details-not-found.ps1` commits the fixed GUID `5f0c3a2e-7d41-4b8e-9c6a-0e5a1d2b3c4f` as a script constant, prompts for one call, and prints assertions 1 to 5.
  Commit the two scripts in their own commit, separate from the code.

- [X] T004 [US1] *(2026-11-18 21:54Z–21:56Z)* Prove both paths against the lab and re-run the earlier alert scripts, following [quickstart steps 1 to 4](quickstart.md#step-1-build):
  1. `pwsh specs/005-alert-details/tests/test-alert-details-happy.ps1 -Profile test-lab-mcp` exits 0 and writes `specs/005-alert-details/tests/results/test-alert-details-happy.json`.
  2. `pwsh specs/005-alert-details/tests/test-alert-details-not-found.ps1 -Profile test-lab-mcp` exits 0 and writes `specs/005-alert-details/tests/results/test-alert-details-not-found.json`.
  3. Re-run `specs/003-resolution-states/tests/test-resolution-states-happy.ps1`, `specs/004-recent-alerts/tests/test-recent-alerts-happy.ps1` and `specs/004-recent-alerts/tests/test-recent-alerts-over-limit.ps1` with `-Profile test-lab-mcp`, and note each exit code and any `FAIL` line.

  A `FAIL` in a story 005 script is fixed in the code (back to T002) or recorded as `disproved`. Don't weaken an assertion. A story 004 failure caused only by its fixture being groomed is recorded, not fixed. If a blocking condition from the spec's Stop condition appears, stop and record it as `blocked`. Keep the new result files local.

- [X] T005 [US1] *(2026-11-18 21:56Z–21:58Z)* Record the verdict and overview:
  1. Write `specs/005-alert-details/proof.md` with the Record items from [quickstart.md](quickstart.md#record):
     - the verdict, with the commands used;
     - the SDK read and workflow ID field used (R1, R2);
     - how the two fixture alerts were chosen and read;
     - the exact model and Claude Code version from the result summaries, and the effective identity from the latest `scom_test_connection` result;
     - whether either context was cut, from `notes`;
     - every SC-003 case marked unverified;
     - the T004 step 3 outcomes;
     - the UTC times from every task.
     It links to the spec for the handoff and out-of-scope list rather than repeating them.
  2. Add a terse `docs/005-alert-details.md` in the style of `docs/004-recent-alerts.md`: what the operator can do, the verdict, the fewest steps to run it, the material caveat (the unverified cases), and links to the proof, spec and contracts.
  3. Search the committed tree for the lab password without printing it, for example in PowerShell: `$s = @((Get-Content .claude/scom-test-lab-mcp.json -Raw | ConvertFrom-Json -AsHashtable)['mcpServers'].Values)[0]; git grep -c -F -e $s['env']['SCOM_PASSWORD']`. The profile holds one server under `mcpServers`, as `tests/Save-McpTestResult.ps1` reads it. If the password is in `args` instead, use that value. Record the date, what was searched and the hit count, which must be 0, in the proof.
  Commit the proof and overview.
