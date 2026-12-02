using System;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>One performance series SCOM holds for an object, with its freshness over the last 24 hours.</summary>
/// <remarks>The labels and the rule's display name are text from SCOM, returned as data.</remarks>
public sealed class PerformanceCounter
{
    public PerformanceCounter(
        Guid seriesId,
        string objectName,
        string counterName,
        PerformanceRuleRef rule,
        string? instanceName = null,
        DateTime? lastSample = null,
        int? samples24h = null,
        bool? samplesCut = null)
    {
        SeriesId = seriesId;
        ObjectName = objectName;
        CounterName = counterName;
        InstanceName = instanceName;
        Rule = rule;
        LastSample = lastSample;
        Samples24h = samples24h;
        SamplesCut = samplesCut;
    }

    /// <summary>The series' ID.</summary>
    public Guid SeriesId { get; }

    /// <summary>SCOM's object label, as it is, for example <c>Memory</c>.</summary>
    public string ObjectName { get; }

    /// <summary>SCOM's counter label, as it is, for example <c>Available MBytes</c>.</summary>
    public string CounterName { get; }

    /// <summary>SCOM's instance label, or null when it is empty.</summary>
    public string? InstanceName { get; }

    /// <summary>The rule that collects the series.</summary>
    public PerformanceRuleRef Rule { get; }

    /// <summary>
    /// The newest sample's time in the freshness window, UTC; null when there was none, when the
    /// read stopped at <see cref="PerformanceCounterLimits.MaximumSamplesRead"/>, or when it failed.
    /// </summary>
    public DateTime? LastSample { get; }

    /// <summary>
    /// The samples in the freshness window, nulls included, at most
    /// <see cref="PerformanceCounterLimits.MaximumSamplesRead"/>; null when the read failed.
    /// </summary>
    public int? Samples24h { get; }

    /// <summary>True when the read stopped at <see cref="PerformanceCounterLimits.MaximumSamplesRead"/> samples; null otherwise.</summary>
    public bool? SamplesCut { get; }
}
