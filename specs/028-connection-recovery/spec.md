# Feature Specification — 028 · Connection recovery

[Implementation plan](plan.md) · [Rerun instructions](proof.md)

## Outcome

An operator leaves the server running. Hours later its SCOM connection has gone stale: the SDK service restarted, the channel timed out, or the network blinked. The next tool call notices, repairs the connection under the same SCOM identity, and answers with data read after the repair. Nothing the caller gets back comes from the old connection: every cache and saved cursor is dropped when the connection is replaced, and a write is never sent twice. If SCOM can't be reached, the call says so and the next call tries again, with no restart needed.

## Goal

An operator calls a read tool on a server whose connection has failed since its last call, and gets a normal answer from a restored connection. **Pass**: after a Data Access service restart, and again after the client's SDK group is disposed, `scom_test_connection` reports `isConnected: true` with the same identity as before the fault and one more reconnect, a cursor saved before the restart is reported as no longer available, and a fresh query returns rows; and while the service is stopped, the call returns a connection error within the time bound, and a call after the service starts succeeds in the same server process. **Fail**: anything else.

## Recovery design

A tool detects a lost connection on demand. Recovery tries the SDK’s in-place reconnect first, then creates a new management group through the configured credential path if needed. Recovery invalidates caches and cursors, preserves the identity established at startup and prevents old work from publishing stale data. Write submissions are never retried.

## Clarifications

### Session 2026-11-23

- Q: How long may each reconnect attempt take, and how long may one call wait for the whole recovery? → A: 30 seconds per attempt, so at most 60 seconds for the in-place try and the full reconnect together (option A, the prototype's value).
- Q: Should any tool result show that a reconnect happened, or only stderr? → A: `scom_test_connection` also reports how many reconnects there have been and the time and kind (in place or full) of the last one; stderr lines stay too (option B).
- Q: How does the proof make the connection fail, and does each kind of reconnect get its own retained check? → A: Three checks: a Data Access service restart on the assigned build lab (check 1, expected in place), the service stopped through a recovery and then started (check 2, the named failure), and story 020's debugger disposal of the SDK group (check 3, expected full) (option A).
- Q: Which of the marked defaults (Q1, Q3, Q5, Q6, Q7) should be revisited before planning? → A: None; all five stand as written (option A).

## Dependencies and assumptions

- **Connect path and credential order (story 025, proved).** A full reconnect repeats the first connect: same server, credential source resolved again in the order `SCOM_USERNAME`/`SCOM_PASSWORD`, then the Credential Manager entry, then the process account, with no switch after a failure. [Story 025 spec](../025-credential-manager-connection/spec.md) · [Connect code](../../src/CookdownCommunity.Scom.Mcp.Adapter/Connection/AuthorisedScomConnection.cs)
- **Constitution v2.3.0 rules this story satisfies, stated once:** [One identity, no fallback](../../.specify/memory/constitution.md#architecture-constraints), [Scoped access to SCOM](../../.specify/memory/constitution.md#architecture-constraints), [The SDK stays in the Adapter](../../.specify/memory/constitution.md#architecture-constraints) and [Caching](../../.specify/memory/constitution.md#architecture-constraints) (caches belong to one connection and are discarded when it drops or reconnects). Detection and recovery therefore live in the Adapter, and the proof records the identity SCOM saw before and after a reconnect.
- **Connection-scoped state**:
  - alerts: the resolution-state catalogue, monitor facts and on-demand flags (story 011), and saved Find Alerts pages (story 016);
  - objects: health-tree monitor definitions (story 023) and saved inventory positions (story 024);
  - management packs: saved query pages (story 017);
  - timeline: state entries and task names (story 009).

  Maintenance, workflows, performance and management group status hold none. [`Dispose`](../../src/CookdownCommunity.Scom.Mcp.Adapter/Connection/ManagementGroupConnection.cs#L90-L116) clears the alerts, objects and management-pack caches but not the timeline's.
- **Writes today.** `scom_execute_action` reports every submit exception as `submissionUnknown`, with no automatic retry ([story 022 spec](../022-execute-scom-action/spec.md)). `scom_update_alert` does not: a connection failure at `Update` or at its [read-back](../../src/CookdownCommunity.Scom.Mcp.Adapter/Operations/Alerts/AlertOperations.cs#L606) returns a bare error, which is open finding C2. FR-008 changes that for connection failures only.
- **Action preview tokens** are bound to the server and the identity SCOM reported, not to the connection object, so they survive a reconnect as long as the identity holds (FR-011).
- **Forced fault, the only one exercised.** Story 020 disposed the SDK group from a debugger attached to the verified MCP subprocess; the next read threw `ContainerException` ([story 020 proof](../020-get-management-group-status/proof.md)). There is no production hook for it.
- **Lab-measured SDK facts** (the prototype, SCOM 2022 10.22), which this spec relies on but has not re-checked:
  - On a live channel `Reconnect()` only pings; on a dropped channel it recreates the channel.
  - A connection made without credentials reconnects as the thread that calls `Reconnect()`. One made with passed credentials reconnects with them from any thread.
  - A connect to a host with no SDK listener blocks for about 63 seconds, and the SDK call can't be cancelled.
  - SCOM business refusals can arrive wrapped as `ServerDisconnectedException` on a healthy connection, with an inner `InvalidOperationException`.
- **Fast Lab facts, R1 probe on 2026-11-23** (SCOM 2022, SDK 10.22): once a restarted or started Data Access service is up (about 15 seconds), the old group reads connected and reads succeed with no `Reconnect()`. While the service is stopped or starting, `IsConnected` reads false at once, and a read throws `ServerDisconnectedException`; `Reconnect()` and a new connect throw `ServiceNotRunningException` after about 2 seconds rather than blocking. [R1](research.md#r1--what-counts-as-a-lost-connection-fr-002)
- **Known gaps this story does not close:**
  - No real network or service-side drop has been exercised, and nothing has measured how long a connection lives against a real server over hours, which is the owner's actual concern. The only idle test (300 seconds) didn't drop.
  - Whether an in-place reconnect reads a `SecureString` password again is unverified.
  - Reconnect against work already in flight has never been exercised. Story 009's [timed-out reads](../009-object-timeline/plan.md#complexity-tracking) can outlive their callback.

## Domain handoff

- **Expert's starting reference:**
  - Detect: `ManagementGroup.IsConnected`, which asks the SDK service whether the channel is alive (one round trip).
  - In place: `ManagementGroup.Reconnect()` on the same object, then `IsConnected` again.
  - Full: dispose the old group, then `new ManagementGroup(ManagementGroupConnectionSettings)` exactly as the first connect.
  - Identity: `ManagementGroup.GetUserName()`, read after each reconnect as it is after the first connect.
  - Console or service: stopping the **System Center Data Access Service** on the management server drops every SDK client,.
- **Fixture.** The [management pack catalogue](../017-get-management-packs/spec.md) of more than 100 packs, so that a blank `scom_find_management_packs` query returns a `nextCursor`. The faults are the Data Access service on the assigned build lab's management server, and the debugger attached to the verified MCP subprocess as in story 020 (FR-014). No SCOM object is written.
- **Expected result.** Before the fault: `scom_test_connection` returns `{ "isConnected": true, "identity": "<A>", "reconnects": 0 }` and a blank pack query returns 100 rows and a `nextCursor`. After the fault: `scom_test_connection` returns `{ "isConnected": true, "identity": "<A>", "reconnects": 1, "lastReconnect": { "atUtc": "<after the fault>", "kind": "<inPlace or full>" } }`, the old cursor returns the existing unavailable-cursor `error`, and a fresh blank query returns 100 rows and a new `nextCursor`.
- **Likely mistake:**
  - Given SCOM's "The client has been disconnected from the server. Please call ManagementGroup.Reconnect()" text, a client model may tell the user to restart the server or the MCP client. The intended advice is to call again: the next call repairs the connection.
  - "The server lost SCOM" may mean the MCP client lost the server process. That is a different problem, out of scope here.

## User Scenarios & Testing

Retain the checks below, run unattended through the reference client, each recording the client version, the exact model and the identity SCOM reported before and after the fault. [Proof convention](../../.specify/memory/constitution.md#vi-minimal-tests)

Each check leaves the Data Access service running and the debugger detached, even when it fails, and records that in the build-lab handback.

1. **Happy path: a service restart heals on the next call.**
   - Given: in one server process, `scom_test_connection` has reported identity A, and a blank `scom_find_management_packs` query has returned a `nextCursor`.
   - When: the Data Access service is restarted, and while it is still starting a fresh blank query is made, then the saved cursor is passed, then `scom_test_connection` is called. (The SDK repairs its own channel once the service is up, so only a call that arrives during the restart needs a reconnect.)
   - Then: the fresh query returns rows and a new cursor; the saved cursor returns the unavailable-cursor `error` and no rows; `scom_test_connection` returns `isConnected: true` with identity A, `reconnects` one higher than before, and a `lastReconnect` after the restart with kind `inPlace`.
   - If the kind is `full`, the check still passes on the rest, and the proof marks the in-place path unverified.
2. **Named failure: recovery fails while the service is stopped, then the next call succeeds.**
   - Given: a connected server process, and the Data Access service stopped.
   - When: a blank `scom_find_management_packs` query is made, the service is started, and `scom_test_connection` is called.
   - Then: the query returns, within the 60-second bound (FR-012), a connection `error` that gives SCOM's reason, says the next call will try again and contains no password, and no rows; `scom_test_connection`, in the same server process, returns `isConnected: true` with identity A.
3. **Second success path: a disposed client group heals with a full reconnect.**
   - Given: in one server process, `scom_test_connection` has reported identity A.
   - When: a blank pack query is made, and during it the SDK group is disposed from the debugger as in story 020 and the debugger detaches; then `scom_test_connection` is called.
   - Then: the query still returns rows, read again on the restored connection (FR-009); `scom_test_connection` returns `isConnected: true` with identity A, `reconnects` one higher than before and a `lastReconnect` with kind `full`.
   - The first call after each fault is a query that reads SCOM, and `scom_test_connection` comes last, because `IsConnected` may still read true after a service restart and does read true after the SDK group is disposed (plan, R7).

## Functional Requirements

- **FR-001 Lazy check on every call** *(default, Q3)*. Every tool call that needs SCOM first checks the held connection. There is no timer, poll or keep-alive. A call made while no connection is held connects as it does today.
- **FR-002 What counts as a connection failure.** Recovery starts only for:
  - the held connection reporting that it is not connected when a call starts;
  - an error during a call that says the connection to the SDK service is gone: SCOM's "client has been disconnected … call `ManagementGroup.Reconnect()`" text, the error after the client's group was disposed, and the SDK service not running.

  A SCOM refusal that arrives wrapped as a disconnect on a live connection (its innermost exception exactly an `InvalidOperationException`) does not count, and neither do other errors, the caller's cancellation or a tool's own deadline. Those return as they do today. The plan names the exact classification and checks it in the lab.
- **FR-003 Recovery order.**
  1. An in-place reconnect on the held connection, tried again about every 2 seconds while SCOM reports the connection lost, until it succeeds or its 30-second window (FR-012) ends (the project owner, 2026-11-23, after the R1 lab probe). It succeeds when the connection then reports connected and the identity check (FR-011) passes. A disposed group is skipped straight to step 2, because `Reconnect()` on it returns and reads connected while its services stay empty (Fast Lab, 2026-11-23).
  2. Otherwise, one full reconnect: the old connection is disposed and discarded, a new one is made through the first connect's path (same server, credential source resolved again), and it is used only once it is connected and its identity check passes.

  There are no further attempts within one recovery, and never another server, `localhost` or another account.
- **FR-004 Recovery fails.** The call returns a connection error with SCOM's reason, says that the connection was lost and could not be restored and that the next call will try again, and names the credential source but never its contents. An identity refusal (FR-011) is returned on its own instead. The server then holds no connection, so the next call connects again; because an identity is already pinned, that connect is a full reconnect, bounded, counted and checked against the identity. Calls that waited on the failed recovery share its error (FR-010); a call that arrives after it tries again.
- **FR-005 Caches dropped on any reconnect.** Before any call uses a restored connection, every area listed under [Dependencies and assumptions](#dependencies-and-assumptions) has dropped its cached data and saved pages, and its cache-dirty flag is cleared. Disposing a connection also drops the timeline's cache. This closes story 011's [monitor-cache exception](../011-alert-actions/plan.md#complexity-tracking) and X-G2.
- **FR-006 Saved cursors are gone, never re-run.** A cursor issued before a reconnect returns the tool's existing unavailable-cursor error (Find Alerts `cursor_unavailable`, and the "expired or unavailable" errors of the management pack and inventory searches), and the caller starts a fresh query. The server never silently re-runs the query behind it.
- **FR-007 Old work doesn't reach the new connection** *(default, Q5)*. A read that started before a reconnect and finishes after it adds nothing to the restored connection's caches or saved pages.
- **FR-008 Writes are never re-sent.** This applies to `scom_update_alert` and `scom_execute_action`.
  - A failure found when the call starts is repaired first; the write is then sent once, which is its first send.
  - A failure found during or after the send is not retried. Recovery still runs, so the next call benefits.
  - `scom_execute_action` keeps story 022's `submissionUnknown`, unchanged.
  - `scom_update_alert` returns an error that says the change may or may not have been stored, names the alert and tells the caller to read it with `scom_get_alert` before trying again. When recovery succeeded, the error also carries a fresh read of the alert from the restored connection *(default)*.
- **FR-009 A failed read runs once more** *(default, Q1)*. A read tool call that hits a connection failure partway through runs once more on the restored connection, and returns only that run's result. If that run also fails, the call returns the error. A cursor resume is not a read that runs again (FR-006).
- **FR-010 One recovery at a time** *(default, Q5)*. Calls that find the connection failed while a recovery is running wait for that recovery's outcome, then go on (success) or return its error (failure). They don't start a second recovery.
- **FR-011 Same identity, checked** *(default, Q6)*.
  - After any reconnect, the server reads the identity SCOM reports and compares it, ignoring case, with the identity the process first connected as. On a mismatch it discards the connection and returns an error naming both identities.
  - The first identity holds for the life of the process. Changing the account needs a restart.
  - A full reconnect picks up a changed password in the Credential Manager entry for the same account, because it reads the entry again. The `SCOM_*` variables are fixed when the process starts, so they can't change.
- **FR-012 Time bound**.
  - Each reconnect attempt, in place or full, has a deadline of 30 seconds, so one recovery takes at most 60 seconds. A call waiting on another call's recovery (FR-010) waits no longer than that recovery's own bound.
  - The SDK blocks for about 63 seconds on a dead host and its call can't be cancelled, so the deadline stops the wait, not the SDK call.
  - The value is a shipped product default with one named definition in the owning code. It has no per-call override; a deployment setting waits for the persistent-configuration story.
  - A call that reaches the bound returns a connection error saying recovery didn't finish within the time, and the server holds no connection. An attempt that finishes after its deadline is discarded and never used *(default)*.
- **FR-013 What the operator sees.**
  - The server writes stderr lines, never stdout (the protocol channel), when it finds a failure, when each attempt succeeds or fails, and when it drops caches. They name the cause category and the credential source, never secrets.
  - `scom_test_connection` goes through FR-001, so after a drop it reconnects and reports the restored connection, where today it reports `isConnected: false`.
  - `scom_test_connection` also reports:
    - `reconnects`: how many successful reconnects this server process has made, in place or full; 0 before any;
    - `lastReconnect`: the UTC time and kind (`inPlace` or `full`) of the most recent one, omitted when there has been none.

    Both belong to the process, not the connection, so a failed recovery doesn't reset them. The connect after a failed recovery counts as a `full` reconnect (FR-004). The fields are added; existing fields keep their meaning. The plan's contract confirms the names. Apart from FR-008's outcome-unknown `scom_update_alert` error, no other tool's result changes.
- **FR-014 Forcing a fault for the proof**. The checks use two faults, and the server gains no test-only hook:
  - stopping and starting the System Center Data Access Service on the assigned build lab's management server, a real service-side drop (checks 1 and 2). It interrupts every SDK client of that lab, so it runs only in the story's build slot;
  - story 020's debugger disposal of the SDK group on the verified MCP subprocess (check 3).

  Aborting the SDK's channel by reflection is not used.
- **FR-015 The three local checks go** *(default, Q7)*. The timeline, Find Alerts and management pack checks are replaced by FR-001. Their caller-visible errors stay for the cases above, and the comments that say nothing detects a drop are corrected. The `scom_test_connection` contract and overview each get one line on the change and its two new fields.

## Success Criteria

- **SC-001.** Check 1 shows identity A before and after the fault, one more reconnect of the expected kind, the saved cursor reported unavailable, and fresh rows from the restored connection.
- **SC-002.** Check 2 shows a connection error within 60 seconds, with no password and no identity other than A, and a successful call afterwards answered by the same server process.
- **SC-003.** Check 3 shows identity A and one more reconnect of kind `full`, and fresh rows from the restored connection.
- **SC-004.** The proof records the fault method, which reconnect (in place or full) each check exercised as `scom_test_connection` reported it, and the server's stderr lines, which the fault relay captures because the Claude Code harness can't see them.
- **Development checks, not retained:**
  - A SCOM refusal wrapped as a disconnect on a live connection starts no recovery.
  - Two calls made during one recovery share it.
  - A connection failure during `scom_update_alert`'s write returns the may-or-may-not-have-been-stored error, and the alert's history shows one update, not two.
  - The timeline's cache is empty after a dispose and after a reconnect.
  - An identity mismatch is refused (offline, with a stubbed identity).
- **Unverified, to list in the proof:** a multi-hour idle; a real network drop; whether an in-place reconnect reads the password again; an in-place reconnect of a credential-less connection from a non-domain thread; a read in flight across a reconnect against the live lab.

## Stop condition

Timebox the proof to one agreed working session. Record `blocked` at the first of these: the checks can't stop and start the Data Access service on the assigned build lab unattended; story 020's debugger disposal can't be repeated unattended on the build machine; the service doesn't return to running after a check. Record `disproved` if, after a fault, any call returns data from before the fault, reports an identity other than A, re-sends a write, or needs a server restart to recover. Record `proved` when all three checks pass, with the in-place path marked unverified if check 1 reports `full`.

## Out of scope

- A periodic keep-alive or background health check (owner's decision: lazy only).
- Failover to another management server, which the constitution forbids.
- The MCP transport between client and server, including a client that loses the server process.
- SQL or data warehouse reconnection; the server makes no SQL connection.
- Switching to another account without a restart, and rotating the `SCOM_*` variables of a running process.
- Measuring how long a connection lives against a real server over hours. A later soak test may follow this story.
- Timeouts on ordinary SDK reads (`InactivityTimeout`, `SendReceiveTimeout`), which this server doesn't set.
- Testing in a client other than Claude Code.

## Decisions

- **2026-11-23: The route (the project owner, settled).** Lazy check, with no poll or keep-alive. On a failure, one in-place `Reconnect()` on the same object, then a full reconnect through the first connect's path if that fails, published only on success. Every area's cache is dropped on any reconnect. If the full reconnect fails, the call reports it and the server keeps nothing, as a failed first connect does today.
- **2026-11-23: Writes are never retried (the project owner, firm constraint).** A write whose outcome can't be determined reports that, and the reconnect only helps the next call (FR-008).
- **2026-11-23 · Alignment (the project owner).** The R1 lab probe showed that the SDK heals a Data Access service restart by itself once the service is up, so check 1 would never see a reconnect. The in-place step now retries within its 30-second window (FR-003), and check 1's query arrives while the service is starting. [Plan alignment](plan.md)
- **2026-11-23 · Clarify (one question per turn).** the project owner settled the time bound (FR-012), the visible effect (FR-013) and the fault method (FR-014), and kept the defaults marked inline as written: Q1 a failed read runs once more (FR-009), Q3 check on every call (FR-001), Q5 one shared recovery and no publishing from old work (FR-007, FR-010), Q6 identity pinned for the process (FR-011) and Q7 the local checks go (FR-015). Q2 (what counts as a failure) is settled at headline level in FR-002, and Q10 in Out of scope. [Clarifications](#clarifications)
