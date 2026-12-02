using System;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations;

/// <summary>
/// A cached value and when it was read, UTC. An area's cache serves it while its age is within
/// that area's expiry, and reads again after (story 009's timeline, story 011's monitor cache).
/// </summary>
internal sealed class Timed<T>
{
    public Timed(T value, DateTime readAtUtc)
    {
        Value = value;
        ReadAtUtc = readAtUtc;
    }

    public T Value { get; }

    public DateTime ReadAtUtc { get; }
}
