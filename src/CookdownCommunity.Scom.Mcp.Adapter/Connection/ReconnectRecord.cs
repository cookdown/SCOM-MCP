using System;

namespace CookdownCommunity.Scom.Mcp.Adapter.Connection;

/// <summary>The most recent successful reconnect of this server process (story 028, FR-013).</summary>
public sealed class ReconnectRecord
{
    /// <summary>Kind for a reconnect that restored the held SDK group with <c>Reconnect()</c>.</summary>
    public const string InPlaceKind = "inPlace";

    /// <summary>Kind for a reconnect that replaced the SDK group through the first connect's path.</summary>
    public const string FullKind = "full";

    internal ReconnectRecord(DateTime atUtc, string kind)
    {
        AtUtc = atUtc;
        Kind = kind;
    }

    /// <summary>When the restored connection was published, in UTC.</summary>
    public DateTime AtUtc { get; }

    /// <summary><see cref="InPlaceKind"/> or <see cref="FullKind"/>.</summary>
    public string Kind { get; }
}
