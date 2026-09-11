using System;
using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>A single sample, or one aggregation bucket.</summary>
public sealed class PerformanceSample
{
    public DateTime TimestampUtc { get; set; }

    public double Value { get; set; }
}

/// <summary>
/// One performance counter for one SCOM entity, over a time window.
/// </summary>
/// <remarks>
/// SCOM identifies a metric by the triple object/counter/instance hung off an entity. All
/// three parts are returned so a model can tell two series apart without re-querying.
/// </remarks>
public sealed class PerformanceSeries
{
    public string Entity { get; set; } = string.Empty;

    public string? EntityPath { get; set; }

    /// <summary>e.g. "LogicalDisk".</summary>
    public string ObjectName { get; set; } = string.Empty;

    /// <summary>e.g. "% Free Space".</summary>
    public string CounterName { get; set; } = string.Empty;

    /// <summary>e.g. "C:". Null for single-instance counters.</summary>
    public string? InstanceName { get; set; }

    /// <summary>Oldest first.</summary>
    public IReadOnlyList<PerformanceSample> Samples { get; set; } = new List<PerformanceSample>();
}

/// <summary>The result of a performance query, including how it was actually satisfied.</summary>
public sealed class PerformanceQueryResult
{
    public IReadOnlyList<PerformanceSeries> Series { get; set; } = new List<PerformanceSeries>();

    /// <summary>
    /// The level actually read, which Auto may have chosen differently from the caller's
    /// expectation: hourly and daily values are aggregates, not readings.
    /// </summary>
    public DataResolution Resolution { get; set; }

    /// <summary>
    /// Null for raw samples: vPerfRaw has no aggregate columns, so echoing back "Maximum"
    /// would claim peaks were read when they were not.
    /// </summary>
    public SummaryValueType? SummaryValueType { get; set; }

    /// <summary>The window actually queried (UTC).</summary>
    public DateTime FromUtc { get; set; }

    /// <inheritdoc cref="FromUtc" />
    public DateTime ToUtc { get; set; }

    /// <summary>Across all series.</summary>
    public int SampleCount { get; set; }

    public bool Truncated { get; set; }
}
