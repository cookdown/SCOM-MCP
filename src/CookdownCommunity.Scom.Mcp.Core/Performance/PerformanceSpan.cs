using System;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>A span of time, UTC: the sample read chunk that <see cref="PerformanceData.TruncatedChunk"/> names.</summary>
public sealed class PerformanceSpan
{
    public PerformanceSpan(DateTime from, DateTime to)
    {
        From = from;
        To = to;
    }

    /// <summary>The span's start, UTC.</summary>
    public DateTime From { get; }

    /// <summary>The span's end, UTC.</summary>
    public DateTime To { get; }
}
