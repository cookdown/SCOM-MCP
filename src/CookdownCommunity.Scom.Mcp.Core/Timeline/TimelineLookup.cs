namespace CookdownCommunity.Scom.Mcp.Core.Timeline;

/// <summary>
/// The outcome of a timeline lookup. Exactly one of <see cref="Timeline"/> and
/// <see cref="NotFound"/> is set.
/// </summary>
public sealed class TimelineLookup
{
    public TimelineLookup(TimelineResult? timeline = null, string? notFound = null)
    {
        Timeline = timeline;
        NotFound = notFound;
    }

    /// <summary>The timeline, or null when the alert or object was not found.</summary>
    public TimelineResult? Timeline { get; }

    /// <summary>The not-found error text, or null when the timeline was read.</summary>
    public string? NotFound { get; }
}
