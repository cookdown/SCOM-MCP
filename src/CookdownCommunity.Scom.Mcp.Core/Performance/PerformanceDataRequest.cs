using System;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>
/// A checked <c>scom_get_performance_data</c> call. The Host has parsed the IDs, filled in the
/// default window, checked that <c>from</c> is not after <c>to</c> nor <c>to</c> after now, and
/// lower-cased the bucket.
/// </summary>
public sealed class PerformanceDataRequest
{
    public PerformanceDataRequest(Guid objectId, Guid seriesId, DateTime from, DateTime to, string bucket, DateTime nowUtc)
    {
        ObjectId = objectId;
        SeriesId = seriesId;
        From = from;
        To = to;
        Bucket = bucket;
        NowUtc = nowUtc;
    }

    /// <summary>The object that should own the series.</summary>
    public Guid ObjectId { get; }

    /// <summary>The series to read.</summary>
    public Guid SeriesId { get; }

    /// <summary>The window's start, UTC, inclusive.</summary>
    public DateTime From { get; }

    /// <summary>The window's end, UTC, inclusive.</summary>
    public DateTime To { get; }

    /// <summary><see cref="PerformanceBucket.Auto"/> or one of the <see cref="PerformanceBucket.Sizes"/>.</summary>
    public string Bucket { get; }

    /// <summary>The call's time, UTC, read once in the Host so every check uses one clock.</summary>
    public DateTime NowUtc { get; }
}
