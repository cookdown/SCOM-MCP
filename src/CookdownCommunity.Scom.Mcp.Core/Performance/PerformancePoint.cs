using System;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>
/// One bucket with at least one stored sample. A bucket with no sample has no point. Values are
/// rounded to 4 decimal places and never re-scaled.
/// </summary>
public sealed class PerformancePoint
{
    public PerformancePoint(DateTime t, int n, double? avg = null, double? min = null, double? max = null, int? nulls = null)
    {
        T = t;
        Avg = avg;
        Min = min;
        Max = max;
        N = n;
        Nulls = nulls;
    }

    /// <summary>The bucket's start, UTC.</summary>
    public DateTime T { get; }

    /// <summary>The plain mean of the bucket's non-null samples, or null when <see cref="N"/> is 0.</summary>
    public double? Avg { get; }

    /// <summary>The smallest of the bucket's non-null samples, or null when <see cref="N"/> is 0.</summary>
    public double? Min { get; }

    /// <summary>The largest of the bucket's non-null samples, or null when <see cref="N"/> is 0.</summary>
    public double? Max { get; }

    /// <summary>The bucket's non-null samples.</summary>
    public int N { get; }

    /// <summary>The bucket's null samples, or null when there are none.</summary>
    public int? Nulls { get; }
}
