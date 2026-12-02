# Data model — 028 · Connection recovery

**Reader**: the implementer. No data is stored outside the server process.

## Held connection (`AuthorisedScomConnection`, one per process)

| State | Meaning | Next |
|---|---|---|
| None | No connection held: before the first call, or after a failed recovery. | A call connects as the first connect does. Success → Connected; failure → None. |
| Connected | One current wrapper is published. | A call that finds it failed (call-start check or a suspect mark) → Recovering. |
| Recovering | One recovery holds the lock; other calls wait (FR-010). | In place succeeds → Connected (new wrapper, same SDK group). Otherwise full succeeds → Connected (new wrapper, new SDK group). Both fail, time out or fail the identity check → None. |
| Disposed | Server shutdown. | Terminal. |

Process-level values, which survive every transition except shutdown:

- **Pinned identity**: the `Identity` of the first successful connect. Every later wrapper must match it, ignoring case.
- **Reconnects**: a count of successful transitions out of Recovering, plus first connects after None that follow an earlier connection.
- **Last reconnect**: UTC time and kind (`inPlace`, `full`) of the latest of those.

## Wrapper (`ManagementGroupConnection`)

| State | Reads connected | Caches | SDK group |
|---|---|---|---|
| Current | live `IsConnected` | its own, per area | owned. A first or full connect creates the group; an in-place reconnect hands the old wrapper's group to the new one |
| Retired | false | cleared on retire; anything published later is unreachable | ownership passed to its successor; never disposed by the retired wrapper |
| Disposed | false | cleared | disposed if still owned |

The current wrapper always owns the SDK group, so a full reconnect or server shutdown that disposes it also disposes the group, including one carried over by an in-place reconnect.

A wrapper never returns to Current. A call's scope holds the wrapper it started with; a suspect mark is set on that wrapper only.
