# 028 · Connection recovery

A server left running no longer needs a restart when its SCOM connection fails. The next tool call notices, repairs the connection under the same SCOM identity, and answers with data read after the repair.

## What happens

- Every call checks the held connection first. A lost one is reconnected in place, retried for up to 30 seconds, then replaced by one full reconnect. One recovery takes at most 60 seconds, and calls made meanwhile wait for it.
- Any reconnect drops every cache and saved cursor. A cursor from before it returns the tool's usual "expired or unavailable" error: start a fresh query.
- If SCOM can't be reached, the call returns "The SCOM connection was lost and could not be restored", with SCOM's reason and the credential source. For a stopped service or a timeout, ask again later: the next call tries again. For a logon or permission failure, fix the named credential first, because every call logs on again.
- If SCOM reports another identity after a reconnect, the call says so and names both. Point the credential back at the first identity, or restart the server to change account.
- `scom_test_connection` reports `reconnects`, this process's successful reconnects, and `lastReconnect`, the time and kind (`inPlace` or `full`) of the latest.

## Caveats

- **A write is never sent twice.** That holds by design; no check sent a write under a fault. If the connection fails after `scom_update_alert` sends its change, the call says the change may or may not have been stored, and adds the alert as SCOM holds it now (`currentAlert`) and its newest history rows (`recentHistory`) when it can read them. Check both before trying again. `scom_execute_action` still reports `submissionUnknown` after a submit; a failure before it says "Nothing was run."
- **Client timeout.** A recovery can hold a call for up to 60 seconds. Keep the MCP client's tool timeout above 90 seconds.
- **A restarted SCOM service often needs no reconnect.** Once the Data Access service is back up, the SDK repairs its own channel, and `reconnects` doesn't change.
- Detection is lazy: there is no keep-alive, and nothing measured how long an idle connection lasts. [Unverified](../specs/028-connection-recovery/proof.md)

## Run the checks

On a lab assigned to this story alone, after the [connection recovery fixture](../tests/fixtures/README.md#connection-recovery):

```powershell
pwsh -File specs/028-connection-recovery/tests/test-recovery-service-restart.ps1 -Profile <profile>
```

The [quickstart](../specs/028-connection-recovery/quickstart.md) lists all three.

[Specification](../specs/028-connection-recovery/spec.md)
