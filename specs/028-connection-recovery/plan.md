# Implementation Plan — 028 · Connection recovery

[Specification](spec.md) · [Rerun instructions](proof.md)

## Approach

All product changes are in the Adapter's connection code, the two write paths and one tool result. [Research](research.md) records each decision and its rejected alternative.

1. **Classifier** (R1). `Connection/ConnectionFailure.cs`, internal static: `IsLost(Exception)` walks the chain against the lab-confirmed list.
2. **Recovery in `AuthorisedScomConnection`** ([today](../../src/CookdownCommunity.Scom.Mcp.Adapter/Connection/AuthorisedScomConnection.cs)).
   - `UseManagementGroup` and the new `UseManagementGroupForWrite` share one path: get or connect; at call start, check `IsConnected` and the suspect mark under the 30-second window; recover if needed; run the callback inside an `AsyncLocal` scope; afterwards, if the scope's connection was marked suspect or the callback threw a *lost* exception, recover. A read then runs its callback once more on the restored connection; a write rethrows or returns its result.
   - The `existingOnly` overload, used by the management pack, Find Alerts and inventory cursor resumes, runs the same call-start check, so a resume after a drop finds the restored wrapper and its existing unavailable-cursor error. It never starts a first connect: with no connection held, the resume returns that error at once, and it never runs twice.
   - Recovery holds `_connectLock`. A caller that finds the connection it saw already replaced uses the replacement without recovering again (FR-010).
   - In place: `Reconnect()`, repeated after a *lost* failure every `ConnectionLimits.InPlaceRetrySeconds` (2) until it succeeds or the window ends, then a new wrapper over the same SDK group; the old wrapper is retired (R3). Full: dispose the old wrapper and group, then `Validate` and `Connect` as the first connect does, once. Each step under `ConnectionLimits.ReconnectAttemptSeconds` (R4).
   - A disposed SDK group skips the in-place step and goes straight to the full reconnect (R1, found while building).
   - Every new wrapper after the first is checked against the pinned identity (R5). On failure, `_connection` is null and the call throws an `InvalidOperationException` whose message is FR-004's: "The SCOM connection was lost and could not be restored: <SCOM's reason>. The next call will try again." No password, only the credential source.
   - A process-wide `AppDomain.FirstChanceException` handler marks the scope's connection suspect on a *lost* exception (R2).
   - Counters: `Reconnects` and `LastReconnect` (UTC time and kind) on `IAuthorisedScomConnection`, updated only on success, never reset.
   - Stderr lines, prefixed `cookdown-scom-mcp:` like the credential line: failure found (cause type and where), in-place result, full result, caches dropped, identity refused. Never stdout, never secrets.
3. **`ManagementGroupConnection`** ([today](../../src/CookdownCommunity.Scom.Mcp.Adapter/Connection/ManagementGroupConnection.cs)). Every published wrapper owns its SDK group, including one built over the same group after an in-place reconnect, which takes ownership when it is published. `Retire()` clears every created area's cache, marks it not connected and gives up ownership without disposing the group, which its successor now owns; `Dispose()` does the same and disposes the group if it still owns it. So a full reconnect or shutdown after an in-place reconnect still disposes the group. Both now cover all eight areas, the timeline included (FR-005). Its `IsConnected` comment is corrected.
4. **Remove the local drop checks** (FR-015): the timeline's `IsConnected` branch, `EnsureFindConnection` in Find Alerts and `EnsureConnected` in management packs. A retired wrapper reads not connected, so their callers' existing error codes still appear when a saved page is resumed after recovery. Update the `IOperations.ClearCache` comment.
5. **Writes** (R6). `AlertTools` (`scom_update_alert`) and the confirmed `ExecuteActionTools` call use `UseManagementGroupForWrite`. For `scom_execute_action` that is the whole confirmed call: identity read, checks, submit and poll. A raw lost-connection error from a write becomes `ScomConnectionLostException`, and `ExecuteActionTools` returns its message, adding "Nothing was run." when the submit hadn't happened. `AlertOperations.UpdateAlert` raises `WriteOutcomeUnknownException` for a *lost* exception after it sends. `AlertTools` then returns the outcome-unknown error with a best-effort read through `existingOnly`: `ReadAfterUnknownUpdate` returns the alert in the updated-alert shape (`currentAlert`) and its five newest history rows (`recentHistory`). A connection lost during the history lookup after a confirmed read-back leaves `historyEntry` out instead.
6. **`scom_test_connection`** ([tool](../../src/CookdownCommunity.Scom.Mcp.Host/Tools/ConnectionTools.cs)). Adds `reconnects` and `lastReconnect` per the [contract](contracts/scom_test_connection.md). The tool help in `ToolHelp.json` gets one sentence on them.
7. **Named definitions.** `ConnectionLimits.ReconnectAttemptSeconds = 30` and `ConnectionLimits.InPlaceRetrySeconds = 2` in the Adapter's `Connection` folder, the only places the values appear; the error text and stderr lines read them.

## Live proof

[Quickstart](quickstart.md) gives the run steps. Fixture: the [management pack catalogue](../../tests/fixtures/README.md#management-pack-catalogue) from story 017; a short "Connection recovery" section added to `tests/fixtures/README.md` names the service, the canary and the handback. Timebox one session; [stop condition](spec.md#stop-condition).

**Shared pieces** under `specs/028-connection-recovery/tests/`:

- `Start-ConnectionRecoveryFaultHost.ps1`: the relay host from R7, taking `-Fault Restart|Stop|Dispose` and the call index to fault before. It writes `fault.json` (UTC time, method, service states, canary result) to the scratch folder.
- `ConnectionRecoveryCheck.ps1`: builds the scratch profile whose command is the relay host, runs `tests/Invoke-McpTest.ps1` with Sonnet at medium effort, and saves a passing result with `Save-McpTestResult.ps1`, `fault.json` copied into its notes.
- `Control-ConnectionRecoveryDebugger.ps1` and `ConnectionRecoveryDebugger.cs`: story 020's worker with the breakpoint moved to the pack tool's entry, `ManagementPackTools.FindManagementPacks`, and the public disposal of the held connection's SDK group (R7).
- `ConnectionRecoveryLab.ps1`: the WinRM service control, the canary, the frozen inventory and the debugger worker, shared by the relay and the checks.

**Retained checks**

| Script | Calls, in order, and assertions |
| --- | --- |
| `test-recovery-service-restart.ps1` | `scom_test_connection` (identity A, `reconnects` 0); blank pack query (100 rows, `nextCursor`); **restart**, forwarding the next call as soon as `Restart-Service` returns, while the service is still starting; blank pack query (rows, a different `nextCursor`); the first cursor (unavailable-cursor `error`, no rows); `scom_test_connection` (identity A, `reconnects` 1, `lastReconnect.atUtc` after `fault.json`'s time). `kind` `inPlace` passes; `full` passes and the notes mark the in-place path unverified. |
| `test-recovery-service-stopped.ps1` | `scom_test_connection` (identity A); **stop**; blank pack query (an `error` naming the lost connection and "next call", no `managementPacks`, call time ≤ 60 s by the relay clock, no other `DOMAIN\user`); **start**, wait for the canary; `scom_test_connection` (identity A, `isConnected` true, `reconnects` 1, `lastReconnect.kind` `full`; call 1 reported `reconnects` 0). One server process recorded. Leak check against the profile. |
| `test-recovery-disposed-group.ps1` | `scom_test_connection` (identity A, `reconnects` 0); blank pack query with the debugger **disposing** the group at the tool's entry (rows returned); `scom_test_connection` (identity A, `reconnects` 1, `kind` `full`). |

**Regression.** The connection path every tool uses changes, so rerun all earlier stories' retained scripts with fixtures brought up, the owner's standing preference. Story 020's `test-management-group-status-agents-unavailable.ps1` disposes the group mid-call to make the agent read fail; after this story that call recovers and runs again, so the agents would be available. Per the project owner's decision (above), this story changes 020's fault instead of its expectation:

- In [`Control-ManagementGroupStatusDebugger.ps1`](../020-get-management-group-status/tests/Control-ManagementGroupStatusDebugger.ps1), at the Agent class's `FindClass` hit, set `name` to a class name that doesn't exist instead of disposing the group after it (owner's decision, 2026-11-24, after `agentClass = null` proved unassignable in Release). `Single()` then throws `InvalidOperationException`, which R1 classifies as not lost, so no recovery runs and the agent part is reported unavailable as before, while the connection stays healthy.
- The receipt records the new expression; the script's `-ExpectedFailureReason` is that exception's message, recorded from the first lab run.
- Confirm in the lab that nothing is marked suspect (stderr), then add a dated note to [020's proof](../020-get-management-group-status/proof.md) naming the new fault, this story and the result. 020's original verdict stands.

**Development checks**, recorded in the proof, not retained:

- The R1 lab probe list.
- A `ServerDisconnectedException` refusal on a live connection starts no recovery (stderr shows none).
- Two concurrent calls during check 2's stop share one recovery (one set of stderr lines).
- `scom_update_alert` with the group disposed after `Update` is sent returns the outcome-unknown error and the alert's history shows one new row.
- The timeline cache is empty after `Retire` and `Dispose` (offline).
- An identity mismatch is refused (offline, a stubbed second identity).
- A healthy full Find Alerts run marks nothing suspect.
- Stderr lines over [`tests/Invoke-McpStdio.ps1`](../../tests/Invoke-McpStdio.ps1) contain no password.
