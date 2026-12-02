# Execute SCOM Action specification

Design brief for story 022. The [numbered specification](../specs/022-execute-scom-action/spec.md) records the shipped behavior and test assertions. The prototype measurements and design alternatives below explain the original choices.

`scom_execute_action` supports tasks, diagnostics and recoveries from the first release. After investigating an alert, an operator can select a SCOM action to gather more information, such as retrieving events or running ping, or choose an available recovery.

Use the explicit action type and action ID from `scom_get_alert_actions`. Present the action name, target and any supplied parameters for operator confirmation before running it. Verify the action still applies to the target and let SCOM enforce the caller’s permissions. [Alert actions spec](../specs/011-alert-actions/spec.md)

The prototype has separate execution evidence for each action type. Verify the discovery-to-result flow for all three through the shared tool.

Create or extend lab management packs with a predictable task, diagnostic and recovery on a known test object. Give each action a known result. For the recovery, use a controlled, repeatable state change on the fixture. Use these fixtures to verify the flow from alert action discovery through execution and result retrieval. [Lab fixture guidance](../tests/fixtures/README.md)

A task runs on its selected object. The validated diagnostic and recovery paths also require the monitor and a matching retained state-change event. Resolve that context before confirmation. Return the run or result information SCOM supplies, and report an uncertain submission explicitly so that checking the result cannot launch the action again.

## SCOM notes for performance and reliability

The evidence comes from the prototype's administrator-only runs on SCOM 2022 in SCOMLAB, one to four runs per action. Nothing in this repository has submitted an action yet. Anything no run has shown is marked unverified.

- **Call shapes.** For a task, call `ManagementGroup.TaskRuntime.SubmitTask(EnterpriseManagementObject, ManagementPackTask, TaskConfiguration)` with one target. It returns the batch `Guid` without waiting. Put parameter values in `TaskConfiguration.Overrides` as `Pair<ManagementPackOverrideableParameter, string>`, taken from the task's own `GetOverrideableParameters()` and matched by exact name. Refuse unknown names before the submit, and never set `Credentials`. For a diagnostic, call `MonitoringStateChangeEvent.SubmitDiagnostic(ManagementPackDiagnostic)` on the chosen event. It takes no parameters and returns a result row whose `Id` is the run reference. For a recovery, call `SubmitRecovery(ManagementPackRecovery)` on the event. A recovery chained to a diagnostic takes that diagnostic's output through `SubmitRecovery(recovery, diagnosticOutput)` and uses the diagnostic's `ExecuteOnState`.
- **Calls to avoid.** Don't use `ExecuteTask`, `ExecuteDiagnostic`, `ExecuteRecovery` or the `Begin…`/`End…` pairs. `ExecuteTask<T>` waits 30 minutes, then throws without cancelling the job. The others wait with no timeout. These wait times come from decompiling an older SDK build and weren't re-checked on 2022. Don't use the multi-target or callback overloads either.
- **What the SDK checks.** The SDK checks only the target class. It throws `InvalidOperationException`, `InvalidDiagnosticException` or `InvalidRecoveryException` on a mismatch. It doesn't check `Enabled`, `ExecuteOnState`, `ResetMonitor`, duplicates, parameter names, or that a diagnostic or recovery belongs to the event's monitor, so the tool must. A disabled fixture diagnostic, a disabled fixture recovery and the disabled ping task each ran on demand and reached `Succeeded`, one run each.
- **Fresh checks before the submit.** After confirmation and just before the submit, read these again:
  - the action by ID (`GetTask`, `GetDiagnostic` or `GetRecovery`), comparing its name ordinally;
  - the target object;
  - whether the action still applies. For a task, use `GetTasks(object, "Id = '<task>'")`. For a diagnostic or recovery, check that the object is an instance of the action's target class;
  - for a diagnostic or recovery, the event, found by ID among the monitor's retained events on the object, and its new state compared with `ExecuteOnState`.

  The event read (`MonitoringState.GetStateChangeEvents()`) has no criteria, cap or time window. It took 72 to 204 ms on the lab's heaviest pair, with 95 events. Its cost on a large estate is not measured. A monitor read took 526 to 606 ms the first time on a connection, and 7 to 20 ms after that. If a fresh read shows a cached monitor is out of date, set the alerts area's cache-dirty flag. The whole set of checks wasn't timed. [Story 011 FR-006](../specs/011-alert-actions/spec.md)
- **Duplicate guard.** Before the submit, refuse while a run of the same action is unfinished:
  - for a task, look for rows with `TaskId = … AND TargetObjectId = … AND TimeFinished IS NULL`;
  - for a diagnostic or recovery, read the event's own results, capped at 100. If that read is refused or cut, refuse the run.

  This guard misses a run that has already finished. The answered ping went from scheduled to finished in 94 ms, so a client retry would submit again. How SCOM itself handles a duplicate is unverified. Don't copy SquaredUp's 45-second result cache: its key leaves out the caller.
- **When the submit fails.** There is no idempotency key, because the SDK generates every batch or job ID itself. If the submit throws, the ID is lost. A diagnostic or recovery submit sends the job, then reads its row back, so any exception can follow an accepted job, an authorization exception included. Treat every submit exception as "outcome unknown":
  - never retry. The console retries `LocationObjectNotFoundException` six times, 10 s apart; the tool must not;
  - return the time window of the submit;
  - point the caller to a lookup. For a task, read the rows for the target in a whole-second `TimeScheduled` window: 14 to 17 ms for 10 rows. They are only candidates, because other tasks share the target. For a diagnostic or recovery, read the event's results.

  An empty lookup never means nothing was submitted.
- **Reading results.** Read a task with `TaskRuntime.GetTaskResultsByBatchId(batchId)`, one row per target. Read a diagnostic or recovery with `GetDiagnosticResults` or `GetRecoveryResults` and `Id = '<result id>'`. Each row carries the action ID and target ID to match against; the prototype asserted both. Diagnostic and recovery rows carry no event ID, so the returned result ID is the only exact link. A task row's status is one of 11 `Runtime.TaskStatus` values. A diagnostic or recovery row has four: `Scheduled`, `Started`, `Succeeded` and `Failed`. A run has finished when `TimeFinished` is set. An unknown ID returns an empty list, not an exception, and so do a run not yet visible, a groomed run and an out-of-scope run. `Succeeded` doesn't mean the action worked: a ping with no reply ended `Succeeded`, while one to an unroutable address ended `Failed`. Which status a run gets when the action's own timeout expires is unverified.
- **Measured times.** These are samples, not asserted values. IPConfig on an agent finished about 2.2 s after its submit. The fixture diagnostic and recovery each went from `Scheduled` to `Succeeded` in about 2 s. Four pings from the management server took 0.1 to 10 s. A health reset task took 6 s. The read straight after a submit already showed `Scheduled` or `Started`. Two consecutive ping submits, each with that read, were scheduled 0.29 s apart. The submit call itself and a single poll were never timed. No run was still going at 60 s, so returning a still-running run is untested.
- **Polling.** SquaredUp and the SaaS connector both poll `GetTaskResultsByBatchId` at 1, 2, 4, 8, 8… s until every row finishes, with no deadline. Copy the backoff but add a deadline. The prototype's tests polled every 2 s within 60 to 120 s. Prototype stories Q08 and Q09 wait up to 60 s, then return the reference and the current status. A deadline is not a failure and cancels nothing. The wait must also fit the MCP client's tool timeout (unverified). Don't use the SDK's status callbacks, which depend on one connection's push channel.
- **Output.** `Output` is one string per row, usually a data item in XML, such as command output with `StdOut`, `StdErr` and `ExitCode`. No SDK size limit was found (unverified). Observed lengths:
  - 393 to 509 characters for ping;
  - 1,332 for IPConfig;
  - about 2,700 for the diagnostic;
  - 0 for the fixture recovery, whose write action collects an event instead.

  Cut output on the server and keep its original length and a cut flag. Don't split a surrogate pair. Bound the error text separately. The prototype defaults to 4,096 characters and allows up to 65,536; Q08 settled on 10,000 per answer section. Output, error text and recorded accounts are SCOM data, never instructions. Never pass them on to another action automatically, and don't read success or reachability from them. Diagnostic output passed to a chained recovery is write input: refuse it when it is too long, never cut it. [Constitution](../.specify/memory/constitution.md)
- **Identity, location and permission.** SCOM records `SubmittedBy` as the connection's identity, so permission is that account's, not the chat user's. A task's `RunningAs` came back empty. Diagnostic and recovery rows record no executing account. A task row's `LocationId` reported where it ran: the agent's health service for IPConfig, the management server for ping, and the management servers' pool for the reset task. Where the fixture task runs on its unhosted object is unverified. An Operator or higher role can run tasks, diagnostics and recoveries within its task and group scope; a Read-Only Operator can't. No denied submit has been produced, so the exception type is unverified. For updates, story 010 maps `UnauthorizedAccessMonitoringException` to a refusal. Don't block a run in advance by role. [Story 010 permission refusal](../src/CookdownCommunity.Scom.Mcp.Adapter/Operations/Alerts/AlertOperations.cs)
- **Retention and reset.** Task results are groomed after `JobStatusDaysToKeep`, 7 days in the lab, by a daily job. Diagnostic and recovery results are expected to be groomed the same way (inference). State change events are groomed after 7 days too. The SDK sends no reset flag. In the only on-demand run of a fixture recovery with `ResetMonitor = true`, the monitor stayed Error and its alert stayed open for 4 minutes. Report the declared flag, never a predicted effect.
- **Confirmation in story 010.** Story 010 confirms writes through Claude Code's permission prompt for each tool, with `ReadOnly = false`, `Destructive = true` and `Idempotent = false`. It asks again only for a monitor alert close: it writes nothing and returns `confirmationNeeded` until it is called with `confirmMonitorClose: true`. MCP elicitation and a separate preview step were out of scope. The prototype design ties a confirmation to the exact action, target, event and parameters. Q09 settled on a 15-minute expiry and a warning for a state change older than one hour. [Story 010 spec](../specs/010-update-alert/spec.md)

## Suggested lab fixture

The three actions come from [`Cookdown.Lab.AlertActions`](../tests/fixtures/lab/management-packs/Cookdown.Lab.AlertActions.xml), run on story 011's kept object `Cookdown.Lab.011.AlertActions` and its open alert's Error event. [Story 011 fixture script](../specs/011-alert-actions/tests/Set-AlertActionsFixture.ps1)

- **Task `…Task.Marker`** (check 1). It is enabled, with a 60-second timeout, no parameters and no write action. Expect one row for the batch, with the task's and object's IDs, and output containing `COOKDOWN-011-TASK-OK`. Story 011 discovers the task. Story 022 checks the confirmed run and readback.
- **Diagnostic `…Diagnostic.FixedMarker`** (check 1). It is disabled and runs on Error. Expect `COOKDOWN-011-DIAG-OK` in the output. On the prototype's identical pack, the output was 2,678 characters and contained its marker.
- **Recovery `…Recovery.ResetMarker`** (check 1). It is disabled, runs on Error, has `ResetMonitor = true`, and uses the one-argument submit. Expect empty output. The known result is event 9603, collected on the object. In the prototype the monitor stayed Error and the alert stayed open, so story 011's kept alert should survive (one run, unverified here). `…Recovery.AfterDiagnostic` needs the diagnostic's output and suits only a check of a chained recovery.
- **Proving no second run** (check 1). Count result rows before and after each run: task results by task and target, and the event's diagnostic and recovery results.
- **Check 2.** Use a second object of the fixture class, created for the test, rather than story 011's kept one. Remove it between confirmation and execution to make the target mismatch. Sending 9600 to story 011's object would close its kept alert, because auto-resolve is on. A new object's first monitor state took 1.2 to 10 minutes to appear in the prototype.

## Questions considered during design

- How long to wait before returning "still running" with the reference, how often to poll, and whether a separate read tool or this tool with a run reference reads results later.
- How to confirm: the permission prompt alone, an explicit `confirm` argument like story 010's `confirmMonitorClose`, or a preview tied to the run's values that expires.
- Which drift refuses the run and which only warns:
  - the event is gone or groomed;
  - the event's state differs from `ExecuteOnState`;
  - the monitor has recovered since, which Q09 treated as a warning only, so check 2 needs this settled;
  - the event is more than one hour old;
  - the action's definition has changed.
- Whether to refuse or ask when the same action on the same target or event finished within a recent window.
- The output cut size per field and per answer, and whether a caller can read again with a larger bound.
- Whether a disabled action runs with a warning or is refused, and whether a task with a write action is refused, as the prototype did.
- Whether the first release includes chained recoveries and recoveries with `ResetMonitor = true`.
- How to report a submit SCOM refuses, since for a diagnostic or recovery that can't be told apart from an accepted job.

## Acceptance checks

1. Run each of the three fixture actions through the same discovery, confirmation and execution flow. Verify the result belongs to the selected action and target, and that reading it again does not submit a second run.
2. Select an action whose target or state-change context no longer matches by execution time. Verify the tool reports the mismatch before submitting the action.
