using System;

namespace CookdownCommunity.Scom.Mcp.Core.Timeline;

/// <summary>The span of time a timeline covers, both ends included.</summary>
public sealed class TimelineWindow
{
    public TimelineWindow(DateTime from, DateTime to)
    {
        From = from;
        To = to;
    }

    /// <summary>The start of the window, UTC.</summary>
    public DateTime From { get; }

    /// <summary>The end of the window, UTC.</summary>
    public DateTime To { get; }
}
