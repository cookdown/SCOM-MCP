namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>
/// The collecting rule's settings for the object. Each value is the winning override's effective
/// value when one applies, otherwise the literal management pack default.
/// </summary>
/// <remarks><see cref="ToleranceType"/> is text from SCOM, returned as data.</remarks>
public sealed class PerformanceCollection
{
    public PerformanceCollection(
        int intervalSeconds,
        bool optimized,
        bool overridden,
        double? tolerance = null,
        string? toleranceType = null,
        int? maximumSampleSeparation = null)
    {
        IntervalSeconds = intervalSeconds;
        Optimized = optimized;
        Tolerance = tolerance;
        ToleranceType = toleranceType;
        MaximumSampleSeparation = maximumSampleSeparation;
        Overridden = overridden;
    }

    /// <summary>The collection interval in seconds, from the rule's <c>IntervalSeconds</c> or <c>Frequency</c> parameter.</summary>
    public int IntervalSeconds { get; }

    /// <summary>
    /// True when the collecting module has both <c>MaximumSampleSeparation</c> and <c>Tolerance</c>,
    /// so the rule can skip samples within tolerance until it reaches the maximum sample separation.
    /// </summary>
    public bool Optimized { get; }

    /// <summary>The change a value needs before it is stored, when <see cref="Optimized"/>; null otherwise.</summary>
    public double? Tolerance { get; }

    /// <summary>The module's literal <c>ToleranceType</c>, for example <c>Percentage</c>, when optimized and present; null otherwise.</summary>
    public string? ToleranceType { get; }

    /// <summary>The most intervals between stored samples when the value stays within the tolerance, when <see cref="Optimized"/>; null otherwise.</summary>
    public int? MaximumSampleSeparation { get; }

    /// <summary>True when an override wins for the interval, the tolerance or the maximum sample separation.</summary>
    public bool Overridden { get; }
}
