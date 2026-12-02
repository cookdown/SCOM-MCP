using System;
using System.Collections.Generic;
using CookdownCommunity.Scom.Mcp.Core.Objects;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>One performance counter's history for one object (<c>scom_get_performance_data</c>).</summary>
/// <remarks>
/// Labels, names and failure reasons are text from SCOM, returned as data. Times are UTC with
/// <see cref="DateTime.Kind"/> <see cref="DateTimeKind.Utc"/>.
/// <para>
/// In this type and the types it holds, every member that may be null is a constructor parameter
/// with a <c>null</c> default: the MCP SDK's output schema marks a parameter without a default as
/// required, and a null member is left out of the result, so a required one fails validation.
/// </para>
/// </remarks>
public sealed class PerformanceData
{
    /// <summary>The <c>source</c> value: the samples were read from the operational database.</summary>
    public const string OperationalDatabase = "operationalDatabase";

    /// <summary>The <c>state</c> value when the window holds at least one non-null sample.</summary>
    public const string SamplesPresent = "samplesPresent";

    /// <summary>The <c>state</c> value when the window holds samples and every one is null.</summary>
    public const string OnlyNullSamples = "onlyNullSamples";

    /// <summary>The <c>state</c> value when the window holds no sample.</summary>
    public const string NoSamplesInWindow = "noSamplesInWindow";

    public PerformanceData(
        PerformanceSeriesInfo series,
        string source,
        PerformanceWindow window,
        string state,
        PerformanceSummary summary,
        string bucket,
        string bucketRequested,
        IReadOnlyList<PerformancePoint> points,
        IReadOnlyList<DateTime> partialBuckets,
        IReadOnlyList<PerformanceGap> gaps,
        bool mayStillArrive,
        bool truncated,
        PerformanceCollection? collection = null,
        PerformanceSpan? truncatedChunk = null,
        IReadOnlyList<UnavailablePart>? unavailable = null)
    {
        Series = series;
        Source = source;
        Window = window;
        State = state;
        Summary = summary;
        Bucket = bucket;
        BucketRequested = bucketRequested;
        Points = points;
        PartialBuckets = partialBuckets;
        Gaps = gaps;
        Collection = collection;
        MayStillArrive = mayStillArrive;
        Truncated = truncated;
        TruncatedChunk = truncatedChunk;
        Unavailable = unavailable;
    }

    /// <summary>The series read, its owner and its rule.</summary>
    public PerformanceSeriesInfo Series { get; }

    /// <summary>Where the samples were read: <see cref="OperationalDatabase"/>.</summary>
    public string Source { get; }

    /// <summary>The window used and the retention it was checked against.</summary>
    public PerformanceWindow Window { get; }

    /// <summary><see cref="SamplesPresent"/>, <see cref="OnlyNullSamples"/> or <see cref="NoSamplesInWindow"/>.</summary>
    public string State { get; }

    /// <summary>The window's samples, computed over the samples, not the buckets.</summary>
    public PerformanceSummary Summary { get; }

    /// <summary>The bucket size used, one of the <see cref="PerformanceBucket.Sizes"/>.</summary>
    public string Bucket { get; }

    /// <summary>The <c>bucket</c> asked for, in lower case: <see cref="PerformanceBucket.Auto"/> or a size.</summary>
    public string BucketRequested { get; }

    /// <summary>
    /// One point per bucket with at least one sample, oldest first, at most
    /// <see cref="PerformanceDataLimits.MaximumPoints"/>. Buckets with no sample are left out, never filled.
    /// </summary>
    public IReadOnlyList<PerformancePoint> Points { get; }

    /// <summary>The starts of the first and last buckets when the window covers only part of them.</summary>
    public IReadOnlyList<DateTime> PartialBuckets { get; }

    /// <summary>
    /// Up to <see cref="PerformanceDataLimits.MaximumGaps"/> of the longest stretches with no non-null
    /// sample, longest first, each clipped to the time outside every chunk cut at its cap.
    /// </summary>
    public IReadOnlyList<PerformanceGap> Gaps { get; }

    /// <summary>The collecting rule's settings, or null when they couldn't be read and <see cref="Unavailable"/> says why.</summary>
    public PerformanceCollection? Collection { get; }

    /// <summary>True when <c>to</c> is within <see cref="PerformanceDataLimits.LateDataMinutes"/> minutes of now, so newer samples may still arrive.</summary>
    public bool MayStillArrive { get; }

    /// <summary>
    /// True when a sample read chunk stopped at <see cref="PerformanceCounterLimits.MaximumSamplesRead"/>
    /// samples; the summary, points and gaps then cover only the samples read.
    /// </summary>
    public bool Truncated { get; }

    /// <summary>The first chunk that stopped at its cap, when <see cref="Truncated"/>; null otherwise.</summary>
    public PerformanceSpan? TruncatedChunk { get; }

    /// <summary>The parts SCOM could not read, or null when every part was read.</summary>
    public IReadOnlyList<UnavailablePart>? Unavailable { get; }
}
