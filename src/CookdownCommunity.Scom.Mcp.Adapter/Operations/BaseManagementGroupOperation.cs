using System.Collections.Concurrent;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations;

/// <summary>
/// Shared base for every operation area: the connection the area works on, and the area's
/// cache, which lives and dies with that connection.
/// </summary>
internal abstract class BaseManagementGroupOperation : IOperations
{
    /// <summary>
    /// 1 when the cache may be out of date, 0 otherwise. An <c>int</c> so it can be set with
    /// <see cref="Interlocked"/> and read with <see cref="Volatile"/>: the timeline reads its
    /// sources in parallel (story 010 research R3).
    /// </summary>
    private int _cacheDirty;

    /// <summary>
    /// The most seconds a configuration value is served from an area's cache: the constitution's
    /// default expiry for configuration. Used by the timeline's task names (story 009) and the
    /// alerts area's monitor cache (story 011 research R4).
    /// </summary>
    protected const int ConfigurationCacheSeconds = 1800;

    protected BaseManagementGroupOperation(ManagementGroupConnection connection)
    {
        Connection = connection;
    }

    /// <summary>The connection this area belongs to.</summary>
    protected ManagementGroupConnection Connection { get; }

    /// <summary>
    /// The area's cache. Holds only immutable, non-SDK values, so they are safe to share.
    /// </summary>
    protected ConcurrentDictionary<string, object> Cache { get; } = new ConcurrentDictionary<string, object>();

    /// <summary>
    /// True when something found that the area's cache may be out of date and nothing has
    /// refreshed it since (see <see cref="IOperations.MarkCacheDirty"/>). Nothing reads it yet: a
    /// later cache story acts on it. Kept at the owner's request, a Principle V exception (story
    /// 010 plan, Complexity Tracking).
    /// </summary>
    public bool IsCacheDirty => Volatile.Read(ref _cacheDirty) != 0;

    /// <inheritdoc />
    public void MarkCacheDirty() => Interlocked.Exchange(ref _cacheDirty, 1);

    /// <inheritdoc />
    public virtual void ClearCache()
    {
        Cache.Clear();
        Interlocked.Exchange(ref _cacheDirty, 0);
    }
}
