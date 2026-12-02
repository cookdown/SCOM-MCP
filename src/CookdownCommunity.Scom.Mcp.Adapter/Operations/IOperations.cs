namespace CookdownCommunity.Scom.Mcp.Adapter.Operations;

/// <summary>An operation area on a management group connection.</summary>
public interface IOperations
{
    /// <summary>
    /// Clears whatever the area caches, saved query pages included, and the cache-dirty flag. The
    /// connection calls it on every created area when it is retired by a reconnect or disposed
    /// (story 028, FR-005).
    /// </summary>
    void ClearCache();

    /// <summary>
    /// Marks the area's cache dirty: something found that a cached copy may be out of date, but
    /// nothing has refreshed it (story 010 spec FR-010). It is a hint, not proof: SCOM stores codes
    /// the catalogue lacks, so an alert in such a state marks it on every read. On
    /// <see cref="IOperations"/> so code in one area can mark another area's cache.
    /// <see cref="ClearCache"/> clears the flag.
    /// </summary>
    void MarkCacheDirty();
}
