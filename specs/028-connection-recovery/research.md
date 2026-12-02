# Research — 028 · Connection recovery

**Reader:** the builder implementing story 028, and its independent reviewer. Decisions only; the spec holds the requirements and the SDK facts it relies on.

## R1 · What counts as a lost connection (FR-002)

- **Decision.** One internal classifier in the Adapter walks the exception and its inner exceptions. It returns *lost* for:
  - `ServiceNotRunningException`;
  - `ServerDisconnectedException`, unless its innermost exception is exactly `InvalidOperationException` (a SCOM refusal on a live connection, as the prototype's `StartMaintenance` tells them apart). A subclass such as `ObjectDisposedException` is still lost (review, 2026-11-24);
  - the exception the SDK raises on a disposed group (story 020 saw `ContainerException`), and `ObjectDisposedException` raised from an SDK frame;
  - WCF `CommunicationObjectFaultedException` and `CommunicationException` raised from an SDK frame.

  Anything else is *not lost*, and returns as it does today. An unknown type never starts a recovery.
- **Lab confirmation, in the build slot before product edits.** Run [`tools/scom/Invoke-ScomSdkProbe.ps1`](../../tools/scom/Invoke-ScomSdkProbe.ps1) against the assigned lab and record the type chain and message for: a read after a Data Access service restart, a read and `IsConnected` while the service is stopped, a read on a disposed group, and one SCOM refusal that arrives as `ServerDisconnectedException`. Adjust the list to what the lab shows; keep the probe local and record only the resulting list here.
- **Fast Lab result, 2026-11-23** (SCOM 2022, SDK 10.22, Windows PowerShell 5.1 over the lab SDK assemblies, Operations Manager Administrator role):

  | Situation | Observed |
  | --- | --- |
  | Restart (or stop then start), then a call once the service is up, about 15 s | `IsConnected` true; the read succeeds with no `Reconnect()`. Also after a read had failed while the service was down. |
  | A call at once after `Restart-Service` returns, and 3 s later | `IsConnected` false (0 ms); the read throws `ServerDisconnectedException` "The client has been disconnected from the server. Please call ManagementGroup.Reconnect() …" → `CommunicationObjectFaultedException` (WCF channel faulted), raised in `ExceptionHandlers.HandleChannelExceptions`. |
  | Service stopped | `IsConnected` false (1 ms); a read throws the same chain within 3 ms. `Reconnect()` and `new ManagementGroup(settings)` throw `ServiceNotRunningException` "The Data Access service is either not running or not yet initialized." → `EndpointNotFoundException` → `SocketException` 10061, after about 2 s. |
  | Group disposed | `IsConnected` still reads true. The C# read's exception is checked in check 3 (story 020 recorded `ContainerException`). |
  | SCOM refusal on a live connection | Not reproduced: it needs a maintenance write. The prototype's lab record (story 015-q14, 2026-11-14) shows `ServerDisconnectedException` with the same disconnect text → inner `InvalidOperationException` "The monitoring object is already in maintenance mode." |
  | Group disposed, then `Reconnect()` | `Reconnect()`, `GetUserName()` and `Name` all succeed, but the group's service areas stay empty, so every read still fails. |

  The *lost* list stands as decided above. `ServiceNotRunningException` is also what a failing `Reconnect()` raises, which the in-place retry (R4) keys on. The restart result led to the owner's decision to retry in place within the window (spec FR-003, plan alignment).
- **Rationale.** Types are stable; messages are localised. The refusal rule is the one known false positive.
- **Rejected.** Matching the "call `ManagementGroup.Reconnect()`" message text (localised, and absent from `ContainerException`); treating every `EnterpriseManagementException` as lost (reconnects on ordinary refusals).

- **Disposal skips the in-place step (build, 2026-11-24).** Because a disposed group "reconnects" without becoming usable, `ConnectionFailure.IsDisposal` (a `ContainerException`, or an `ObjectDisposedException` raised in an SDK frame) sends recovery straight to the full reconnect, and a disposal seen by an in-place try ends the tries. Check 3 confirmed it: `ContainerException` in `Container.GetService`, then a full reconnect.

## R2 · Where a failure is seen

- **Decision.** Two places, both inside `AuthorisedScomConnection`:
  1. **At call start** (FR-001): `IsConnected` on the held connection, under the attempt deadline (R4). A *suspect* mark left by an earlier call (below) also counts.
  2. **During a call**: an `AppDomain.FirstChanceException` handler, registered once, marks the current connection *suspect* when a *lost* exception is thrown on a thread inside a `UseManagementGroup` scope. The scope is an `AsyncLocal` holding the connection the call started with, so parallel timeline reads are covered. When the callback ends, by return or by throw, a suspect connection starts recovery.
- **Rationale.** About 60 Adapter catch sites turn SDK exceptions into partial results ("unavailable" parts, per-source errors). Without the handler, a call on a disposed group (check 3) would return partial results and the next call's `IsConnected`, which still reads true after `Dispose()`, would not notice. One handler covers every site without editing them.
- **Rejected.** A `NoteFailure(ex)` call in each catch site: about 60 edits, and every future story must remember it. Relying on `IsConnected` alone: misses the disposed-group fault and any error the channel reports before `IsConnected` does.
- **Limit.** The SDK may throw and catch a *lost* exception internally. That marks the connection suspect, and the call then reconnects in place (2–12 ms on a live channel), retires the wrapper, drops every cache and saved cursor, and runs the read again. The result looks the same, so only `reconnects` and stderr show it. To check for spurious recovery, run the [stdio development check](tests/dev/dev-stdio-checks.ps1) with `-SweepOnly` on a healthy lab connection.
- **Frames at first chance.** When the observer runs, only the throwing frame is known: `TargetSite` is set, but the stack trace has no caller yet (offline probe, 2026-11-24, [script](tests/dev/dev-classifier-offline.ps1)). So the observer sees an `ObjectDisposedException` or WCF fault thrown in an SDK frame, but not a WCF fault thrown below the SDK. The catch filter sees the frames the exception passed through, so it sees both. These two branches are best effort; the lab's chains came through the SDK's own types.

## R3 · In-place reconnect gets a new wrapper

- **Decision.** After `Reconnect()` succeeds on the SDK group, the server builds a **new `ManagementGroupConnection` over the same SDK group**. Its constructor reads the group name and `GetUserName()` again, which gives FR-011 its fresh identity. The old wrapper is *retired*: every created area's `ClearCache()` runs, it reads not connected, and it hands ownership of the SDK group to the new wrapper, so retiring it never disposes the group. The handoff is one step at publish, after the new wrapper's identity check passes; until then the new wrapper is a candidate that doesn't own the group, so a candidate refused by the identity check or abandoned at its deadline is dropped without disposing it. Once published, the new wrapper owns the group like one from a first connect, so a later full reconnect or shutdown disposes it.
- **Rationale.** FR-005 and FR-007 follow from object identity: the new wrapper's areas start empty. Retiring the old wrapper clears its saved finds, queries and inventories and moves their own generation counters (`SavedAlertFinds`, `SavedManagementPackQueries`, `SavedInventories`), so a read that began on it fails at publish ("cleared during collection", or the unavailable error) and adds nothing; its other caches are unreachable. Saved cursors are on the old wrapper, so FR-006's existing unavailable-cursor errors follow with no new code. No counter is threaded across wrappers.
- **Rejected.** Clearing caches on the same wrapper plus a generation check in every area that publishes (timeline, monitor facts, resolution states and three saved-page stores).
- **Dispose.** `ManagementGroupConnection.Dispose` and the new retire path call `ClearCache()` on **every** created area, which adds the timeline (FR-005).

## R4 · Time bound (FR-012)

- **Decision.** Each SDK step that can block (`IsConnected` at call start, `Reconnect()` plus the new wrapper's identity read, and the full connect) runs on a pool thread and is awaited for at most `ConnectionLimits.ReconnectAttemptSeconds = 30`, the one named definition.
  - The call-start check and the in-place try share the first 30-second window; a check that times out leaves the in-place try no time, so it counts as failed and the full reconnect gets the second window. One recovery therefore takes at most 60 seconds, as the spec states.
  - Within its window the in-place step calls `Reconnect()` again after a *lost* failure, waiting `ConnectionLimits.InPlaceRetrySeconds = 2` between tries, so a call that lands while the service is starting heals in place (owner's decision after R1). A failure that isn't *lost*, a failed identity check or the end of the window goes to the full reconnect, which is tried once.
  - A step that finishes after its deadline is abandoned. A continuation disposes a late `ManagementGroup` from a full connect; a late in-place `Reconnect()` touches only the old group, which the full reconnect has already disposed.
  - The recovery runs under the existing `_connectLock`, so a waiting caller (FR-010) waits at most for one bounded recovery.
- **Rationale.** The SDK call can't be cancelled; only the wait can be bounded. The SDK's own `InactivityTimeout`/`SendReceiveTimeout` stay unset (out of scope).

## R5 · Identity and credentials (FR-011)

- **Decision.**
  - The first successful connect stores its `Identity` for the process. Every later connection, whether in place, full, or the first connect after a failed recovery, must report the same identity, compared with `StringComparison.OrdinalIgnoreCase`, or it is disposed and the call fails with both names.
  - A full reconnect calls `Validate` again, so it reads the Credential Manager entry afresh and picks up a changed password for the same account.
  - An in-place `Reconnect()` of a credential-less connection runs as the calling pool thread. This server does no impersonation (no `Impersonat` in `src/`), so that is the process account; the identity check catches any difference.
- **Reconciliation.** The first connect after a failed recovery counts as a reconnect of kind `full` in `scom_test_connection`'s fields, because it replaces a lost connection. The spec's FR-004 calls it a first connect; the operator-visible effect is the same.

## R6 · Writes (FR-008, FR-009)

- **Decision.**
  - `IAuthorisedScomConnection` gains `UseManagementGroupForWrite<T>(…)`. It runs the call-start check and recovery like a read, and still recovers after a failure, but never runs the callback twice. `UseManagementGroup` runs a read callback once more after a successful recovery.
  - `scom_update_alert` and the confirmed `scom_execute_action` call move to the write method; for the latter that is the whole call, identity read, checks, submit and poll. A development check asserts that these two are its only callers and that no other `ReadOnly = false` tool exists. A raw lost-connection error from a write becomes `ScomConnectionLostException`, and `ExecuteActionTools` returns its message, adding "Nothing was run." before a submit (review, 2026-11-24).
  - `AlertOperations.UpdateAlert` sets a local *sent* flag just before `alert.Update(...)`. A *lost* exception after it is wrapped in an Adapter `WriteOutcomeUnknownException` naming the alert. `AlertTools` catches that, makes one best-effort read through `existingOnly` on the restored connection (`ReadAfterUnknownUpdate`: the alert in the updated-alert shape and its five newest history rows), and returns the "may or may not have been stored" error, with `currentAlert` and `recentHistory` when the read succeeds. A connection lost during the history lookup after a confirmed read-back leaves `historyEntry` out instead of making the outcome unknown. A failure before *sent* returns the ordinary connection error ("nothing was stored").
  - `scom_execute_action` already turns every submit exception into `submissionUnknown`; the scope's suspect mark (R2) still starts recovery after it returns.
- **Rejected.** Re-running reads by default and opting writes out by tool annotation (`ReadOnly`): it couples the Adapter to Host attributes. Making reads opt in: 20 call sites change for no safety gain over two writes.

## R7 · Proof harness

- **Decision.** One relay host, `Start-ConnectionRecoveryFaultHost.ps1`, generalised from [story 020's](../020-get-management-group-status/tests/Start-ManagementGroupStatusFaultHost.ps1): it launches the frozen Release exe, relays MCP lines, and before forwarding the *n*th `tools/call` performs the named fault:
  - `Restart` (check 1): `Restart-Service OMSDK -Force` on the assigned management server over WinRM with the profile's account, then start any stopped dependants (`cshost`), then forward the faulted call at once, while the service is starting; before the call after it, wait until an independent SDK canary connects;
  - `Stop` then `Start` (check 2): stop `OMSDK` before call 2, start it and wait for the canary before call 3;
  - `Dispose` (check 3): the story 020 debugger worker with a breakpoint on the pack tool's entry, `ManagementPackTools.FindManagementPacks`, disposing the held connection's SDK group on first hit, then `Go` and `DetachAll`. A breakpoint on the Adapter's `ManagementPackOperations.Find`, as first planned, bound after its SDK read in the Release build, so the disposal failed nothing (first build run, 2026-11-24).

  A `finally` block always starts `OMSDK` and its dependants and kills any owned IDE.
- **Call order.** The call-start `IsConnected` may still read true after a service restart, and does read true after an SDK `Dispose()`. So each check's first call after the fault is a **pack query that reads SCOM**, and `scom_test_connection` comes last. The spec's checks 1 and 3 are reordered to match (see the plan's alignment).
- **One session, two tools.** `tests/Invoke-McpTest.ps1` gains an optional `-AlsoAllow`, so one Claude Code session, and so one server process, can call `scom_test_connection` and `scom_find_management_packs`. The check reads every call from the raw stream; the harness summary still counts only `-Tool`'s calls.
- **Records and stderr.** Claude Code ends the relay without running its `finally`, so the relay saves `fault.json` and per-call times as they change, and the check, not the relay, makes the lab handback. The relay also writes the server's stderr lines with their time, which gives SC-004's lines without a separate direct stdio run.
- **Client timeout.** Check 2's first call can take up to 60 seconds. Before building, confirm Claude Code's MCP tool timeout (`MCP_TOOL_TIMEOUT`) exceeds 90 seconds and set it in the check's environment if not.

## Unverified going in

- ~~Whether a Data Access service restart leaves `IsConnected` false~~ (answered by R1: only while the service is down or starting). Whether `Reconnect()` succeeds in place once it is up (check 1 expects `inPlace`; `full` passes with the in-place path unverified).
- ~~Whether `IsConnected` blocks while the service is stopped~~ (R1: it returns false within 1 ms).
- Whether an in-place `Reconnect()` reads the `SecureString` password again.
