using System;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>
/// A stretch with no non-null sample: between two consecutive non-null samples, from the window's
/// start to the first, or from the last to the window's end. Times are UTC.
/// </summary>
public sealed class PerformanceGap
{
    public PerformanceGap(DateTime from, DateTime to, int seconds)
    {
        From = from;
        To = to;
        Seconds = seconds;
    }

    /// <summary>The stretch's start, UTC.</summary>
    public DateTime From { get; }

    /// <summary>The stretch's end, UTC.</summary>
    public DateTime To { get; }

    /// <summary>The stretch's length, rounded to whole seconds. A zero-length stretch is never listed.</summary>
    public int Seconds { get; }
}
