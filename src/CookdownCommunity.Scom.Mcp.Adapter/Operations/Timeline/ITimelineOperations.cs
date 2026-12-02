using CookdownCommunity.Scom.Mcp.Core.Timeline;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Timeline;

/// <summary>Timeline operations on one management group connection.</summary>
public interface ITimelineOperations : IOperations
{
    /// <summary>
    /// What happened to one alert's or object's object set over a window, newest first. State may
    /// be cached for at most <see cref="TimelineLimits.CacheSeconds"/> (constitution 1.5.0), and
    /// <see cref="IOperations.ClearCache"/> drops it, and the connection calls it on every created
    /// area when it is retired or disposed (story 028). Throws <see cref="System.ArgumentException"/> or
    /// <see cref="System.ArgumentOutOfRangeException"/> for a request outside its ranges.
    /// </summary>
    TimelineLookup GetTimeline(TimelineRequest request);
}
