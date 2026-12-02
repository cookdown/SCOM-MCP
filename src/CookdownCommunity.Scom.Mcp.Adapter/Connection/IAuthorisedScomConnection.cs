using System;

namespace CookdownCommunity.Scom.Mcp.Adapter.Connection;

/// <summary>
/// An authorised connection to a SCOM management group. Nothing on this interface returns an SDK type.
/// </summary>
public interface IAuthorisedScomConnection : IDisposable
{
    /// <summary>
    /// Runs a read <paramref name="callback"/> against the live management group connection.
    /// The callback must materialise its result inside the call and must not keep the
    /// <see cref="ManagementGroupConnection"/> beyond it (scoped access). A connection found failed
    /// is recovered first; a read that hits a lost connection partway runs once more on the
    /// restored connection, and only that run's result is returned (story 028, FR-009).
    /// </summary>
    T UseManagementGroup<T>(Func<ManagementGroupConnection, T> callback);

    /// <summary>
    /// Optionally restrict scoped access to an already-open connection, returning null when unavailable.
    /// A held connection found failed is recovered first; the callback never runs twice (a cursor resume).
    /// </summary>
    T? UseManagementGroup<T>(Func<ManagementGroupConnection, T> callback, bool existingOnly) where T : class;

    /// <summary>
    /// Runs a write <paramref name="callback"/>. A failure found when the call starts is recovered
    /// before the write is sent; the callback never runs twice, and a failure during or after it is
    /// returned to the caller while recovery still runs for the next call (story 028, FR-008).
    /// </summary>
    T UseManagementGroupForWrite<T>(Func<ManagementGroupConnection, T> callback);

    /// <summary>Successful reconnects this server process has made, in place or full. Never reset.</summary>
    int Reconnects { get; }

    /// <summary>The most recent successful reconnect, or null before any.</summary>
    ReconnectRecord? LastReconnect { get; }
}
