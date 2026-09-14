using System;
using System.Collections.Generic;
using System.ComponentModel;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>A single sample, or one aggregation bucket.</summary>
public sealed class PerformanceSample
{
    [Description("When the sample was taken (UTC), or the start of the bucket it aggregates.")]
    public DateTime TimestampUtc { get; set; }

    [Description("The value, in whatever unit the counter uses.")]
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
    [Description("The monitored object this counter belongs to.")]
    public string Entity { get; set; } = string.Empty;

    [Description("Where that object is hosted, which tells two identically named entities apart.")]
    public string? EntityPath { get; set; }

    [Description("The performance object, e.g. 'LogicalDisk'.")]
    public string ObjectName { get; set; } = string.Empty;

    [Description("The counter, e.g. '% Free Space'.")]
    public string CounterName { get; set; } = string.Empty;

    [Description("The instance, e.g. 'C:'. Null for single-instance counters.")]
    public string? InstanceName { get; set; }

    [Description("The samples, oldest first.")]
    public IReadOnlyList<PerformanceSample> Samples { get; set; } = new List<PerformanceSample>();
}

/// <summary>The result of a performance query, including how it was actually satisfied.</summary>
public sealed class PerformanceQueryResult
{
    [Description("One entry per matching counter on each matching entity.")]
    public IReadOnlyList<PerformanceSeries> Series { get; set; } = new List<PerformanceSeries>();

    /// <summary>
    /// The level actually read, which Auto may have chosen differently from the caller's
    /// expectation: hourly and daily values are aggregates, not readings.
    /// </summary>
    [Description("The aggregation level actually read. Auto may have chosen differently from what was asked: Hourly and Daily values are aggregates over a bucket, not instantaneous readings.")]
    public DataResolution Resolution { get; set; }

    /// <summary>
    /// Null for raw samples: vPerfRaw has no aggregate columns, so echoing back "Maximum"
    /// would claim peaks were read when they were not.
    /// </summary>
    [Description("Which aggregate the values are. Null when the resolution is Raw, because raw samples are readings and no aggregate was applied.")]
    public SummaryValueType? SummaryValueType { get; set; }

    [Description("Start of the window actually queried (UTC).")]
    public DateTime FromUtc { get; set; }

    [Description("End of the window actually queried (UTC).")]
    public DateTime ToUtc { get; set; }

    [Description("Total samples returned across every series.")]
    public int SampleCount { get; set; }

    [Description("True when the limit cut the result short. The most recent samples are the ones kept.")]
    public bool Truncated { get; set; }
}
