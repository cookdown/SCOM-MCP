using System;
using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Timeline;

/// <summary>
/// One <c>scom_get_timeline</c> call, as the Host validated it. A plain carrier: the Host checks
/// the inputs and fills the defaults from <see cref="TimelineLimits"/>.
/// </summary>
public sealed class TimelineRequest
{
    public TimelineRequest(
        Guid? alertId,
        Guid? objectId,
        int hours,
        string children,
        IReadOnlyList<string> sources,
        int limit,
        DateTime nowUtc)
    {
        AlertId = alertId;
        ObjectId = objectId;
        Hours = hours;
        Children = children;
        Sources = sources;
        Limit = limit;
        NowUtc = nowUtc;
    }

    /// <summary>The alert to start from, or null when the call gave an object.</summary>
    public Guid? AlertId { get; }

    /// <summary>The object to start from, or null when the call gave an alert.</summary>
    public Guid? ObjectId { get; }

    /// <summary>The window size in hours.</summary>
    public int Hours { get; }

    /// <summary>
    /// Which objects beneath the target are covered: <see cref="TimelineTarget.Hosting"/>,
    /// <see cref="TimelineTarget.Containment"/> or <see cref="TimelineTarget.None"/>.
    /// </summary>
    public string Children { get; }

    /// <summary>The source names to read, from <see cref="TimelineSourceSummary.AllSources"/>.</summary>
    public IReadOnlyList<string> Sources { get; }

    /// <summary>The most entries per source.</summary>
    public int Limit { get; }

    /// <summary>The time of the call, UTC.</summary>
    public DateTime NowUtc { get; }
}
