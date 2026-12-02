using System;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>
/// The window's samples, computed over the samples, not the buckets. Every member after
/// <see cref="NullSamples"/> is over the non-null samples, and null when there are none. Values are
/// rounded to 4 decimal places and never re-scaled; times are UTC.
/// </summary>
public sealed class PerformanceSummary
{
    public PerformanceSummary(
        int samples,
        int nullSamples,
        double? min = null,
        DateTime? minAt = null,
        double? max = null,
        DateTime? maxAt = null,
        double? mean = null,
        double? last = null,
        DateTime? lastAt = null,
        int? medianIntervalSeconds = null)
    {
        Samples = samples;
        NullSamples = nullSamples;
        Min = min;
        MinAt = minAt;
        Max = max;
        MaxAt = maxAt;
        Mean = mean;
        Last = last;
        LastAt = lastAt;
        MedianIntervalSeconds = medianIntervalSeconds;
    }

    /// <summary>Every stored sample in the window, nulls included.</summary>
    public int Samples { get; }

    /// <summary>The null samples in the window.</summary>
    public int NullSamples { get; }

    /// <summary>The smallest non-null sample.</summary>
    public double? Min { get; }

    /// <summary>The earliest time at which <see cref="Min"/> occurred.</summary>
    public DateTime? MinAt { get; }

    /// <summary>The largest non-null sample.</summary>
    public double? Max { get; }

    /// <summary>The earliest time at which <see cref="Max"/> occurred.</summary>
    public DateTime? MaxAt { get; }

    /// <summary>The plain mean of the non-null samples.</summary>
    public double? Mean { get; }

    /// <summary>The newest non-null sample.</summary>
    public double? Last { get; }

    /// <summary>The time of <see cref="Last"/>.</summary>
    public DateTime? LastAt { get; }

    /// <summary>
    /// The median interval between consecutive non-null samples, rounded to whole seconds, the lower
    /// middle for an even count; null with fewer than two non-null samples.
    /// </summary>
    public int? MedianIntervalSeconds { get; }
}
