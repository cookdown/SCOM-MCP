using System;
using System.Collections.Generic;
using System.Linq;
using CookdownCommunity.Scom.Mcp.Core.Performance;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Performance;

/// <summary>
/// The arithmetic of <c>scom_get_performance_data</c> (research R8 to R11): the bucket choice,
/// the points, the summary, the state and the gaps. It holds no SDK type and reads nothing; the
/// samples come from <c>PerformanceDataReads.ReadSamples</c>.
/// </summary>
internal static class PerformanceRollup
{
    /// <summary>
    /// Rolls the window's samples up. <paramref name="samples"/> are the window's samples sorted by
    /// time, a null value being a stored null. <paramref name="bucket"/> is
    /// <see cref="PerformanceBucket.Auto"/> or one of <see cref="PerformanceBucket.Sizes"/>, in lower
    /// case. <paramref name="collectionIntervalSeconds"/> is the rule's interval when
    /// <c>collection</c> was read, otherwise null. Returns null when no standard size gives at most
    /// <see cref="PerformanceDataLimits.MaximumPoints"/> buckets (the no-bucket-fits outcome).
    /// <paramref name="truncatedChunks"/> are the read chunks that stopped at their cap; gaps leave out
    /// their time, because which of it was read is unknown.
    /// </summary>
    internal static RollupResult? Compute(
        DateTime from,
        DateTime to,
        IReadOnlyList<(DateTime Time, double? Value)> samples,
        string bucket,
        int? collectionIntervalSeconds,
        IReadOnlyList<PerformanceSpan>? truncatedChunks = null)
    {
        if (to < from)
        {
            throw new ArgumentException("to must not be earlier than from.", nameof(to));
        }

        var values = samples.Where(s => s.Value.HasValue).Select(s => (s.Time, Value: s.Value!.Value)).ToList();
        var medianInterval = MedianInterval(values);

        // 013-Q7: the rule's interval when it was read, the median between samples only when it wasn't.
        TimeSpan? reference = collectionIntervalSeconds.HasValue
            ? TimeSpan.FromSeconds(collectionIntervalSeconds.Value)
            : medianInterval;

        var chosen = ChooseBucket(from, to, bucket, reference);
        if (chosen is null)
        {
            return null;
        }

        var size = chosen.Value.Value;
        return new RollupResult(
            chosen.Value.Key,
            State(samples.Count, values.Count),
            Summary(samples, values, medianInterval),
            Points(samples, size),
            PartialBuckets(from, to, size),
            Gaps(from, to, values, truncatedChunks ?? Array.Empty<PerformanceSpan>()));
    }

    /// <summary>R8: the buckets that the closed window <c>[from, to]</c> touches at a size, aligned to 0001-01-01T00:00Z.</summary>
    internal static long BucketCount(DateTime from, DateTime to, TimeSpan size) =>
        (to.Ticks / size.Ticks) - (from.Ticks / size.Ticks) + 1;

    /// <summary>The one rounding rule for values: 4 decimal places, away from zero at the midpoint (R10).</summary>
    internal static double Round(double value) => Math.Round(value, 4, MidpointRounding.AwayFromZero);

    /// <summary>
    /// R8 and R9. <c>auto</c>: the smallest size of at least <see cref="PerformanceDataLimits.AutoFactor"/>
    /// times the reference interval that fits, or with no reference interval the smallest that fits;
    /// when the factor asks for more than the largest size, the largest that fits. An explicit size
    /// that doesn't fit is widened to the smallest that does. Null when not even the largest fits.
    /// </summary>
    private static KeyValuePair<string, TimeSpan>? ChooseBucket(DateTime from, DateTime to, string bucket, TimeSpan? reference)
    {
        var fitting = PerformanceBucket.Sizes
            .Where(s => BucketCount(from, to, s.Value) <= PerformanceDataLimits.MaximumPoints)
            .ToList();

        if (fitting.Count == 0)
        {
            return null;
        }

        if (bucket == PerformanceBucket.Auto)
        {
            if (reference is null)
            {
                return fitting[0];
            }

            var least = TimeSpan.FromTicks(reference.Value.Ticks * PerformanceDataLimits.AutoFactor);
            foreach (var size in fitting)
            {
                if (size.Value >= least)
                {
                    return size;
                }
            }

            return fitting[fitting.Count - 1];
        }

        var requested = PerformanceBucket.Sizes.FirstOrDefault(s => s.Key == bucket);
        if (requested.Key is null)
        {
            throw new ArgumentException("bucket must be auto, 5m, 15m, 1h or 1d.", nameof(bucket));
        }

        // The sizes divide one another, so a fitting size is never smaller than a size that doesn't fit.
        foreach (var size in fitting)
        {
            if (size.Value >= requested.Value)
            {
                return size;
            }
        }

        return fitting[fitting.Count - 1];
    }

    /// <summary>R10: one point per bucket holding at least one sample, at the bucket's start.</summary>
    private static IReadOnlyList<PerformancePoint> Points(IReadOnlyList<(DateTime Time, double? Value)> samples, TimeSpan size)
    {
        var points = new List<PerformancePoint>();

        foreach (var group in samples.GroupBy(s => BucketStart(s.Time, size)).OrderBy(g => g.Key))
        {
            var nonNull = group.Where(s => s.Value.HasValue).Select(s => s.Value!.Value).ToList();
            var nulls = group.Count() - nonNull.Count;

            if (nonNull.Count == 0)
            {
                points.Add(new PerformancePoint(group.Key, 0, nulls: nulls));
                continue;
            }

            var min = nonNull.Min();
            var max = nonNull.Max();
            points.Add(new PerformancePoint(
                group.Key,
                nonNull.Count,
                avg: Round(Mean(nonNull, min, max)),
                min: Round(min),
                max: Round(max),
                nulls: nulls == 0 ? (int?)null : nulls));
        }

        return points.AsReadOnly();
    }

    /// <summary>
    /// R8: the first bucket when <paramref name="from"/> isn't its start, and the last. The window is
    /// closed at <paramref name="to"/>, and the bucket holding it runs to the next boundary, which the
    /// window never reaches, so the last bucket is always partial, even with <paramref name="to"/> on a
    /// boundary. Listed once when it is also the first.
    /// </summary>
    private static IReadOnlyList<DateTime> PartialBuckets(DateTime from, DateTime to, TimeSpan size)
    {
        var partial = new List<DateTime>();
        var first = BucketStart(from, size);
        var last = BucketStart(to, size);

        if (first.Ticks != from.Ticks)
        {
            partial.Add(first);
        }

        if (partial.Count == 0 || last != first)
        {
            partial.Add(last);
        }

        return partial.AsReadOnly();
    }

    /// <summary>R10: the summary over the samples, the value members over the non-null ones.</summary>
    private static PerformanceSummary Summary(
        IReadOnlyList<(DateTime Time, double? Value)> samples,
        List<(DateTime Time, double Value)> values,
        TimeSpan? medianInterval)
    {
        var nullSamples = samples.Count - values.Count;
        if (values.Count == 0)
        {
            return new PerformanceSummary(samples.Count, nullSamples);
        }

        // The samples are in time order, so a strict comparison keeps the earliest time of each extreme.
        var min = values[0];
        var max = values[0];
        foreach (var value in values)
        {
            if (value.Value < min.Value)
            {
                min = value;
            }

            if (value.Value > max.Value)
            {
                max = value;
            }
        }

        var last = values[values.Count - 1];
        int? medianSeconds = medianInterval.HasValue
            ? (int)Math.Round(medianInterval.Value.TotalSeconds, MidpointRounding.AwayFromZero)
            : null;

        return new PerformanceSummary(
            samples.Count,
            nullSamples,
            min: Round(min.Value),
            minAt: min.Time,
            max: Round(max.Value),
            maxAt: max.Time,
            mean: Round(Mean(values.Select(v => v.Value).ToList(), min.Value, max.Value)),
            last: Round(last.Value),
            lastAt: last.Time,
            medianIntervalSeconds: medianSeconds);
    }

    /// <summary>R10: <c>samplesPresent</c>, <c>onlyNullSamples</c> or <c>noSamplesInWindow</c>.</summary>
    private static string State(int samples, int nonNull)
    {
        if (nonNull > 0)
        {
            return PerformanceData.SamplesPresent;
        }

        return samples > 0 ? PerformanceData.OnlyNullSamples : PerformanceData.NoSamplesInWindow;
    }

    /// <summary>
    /// R11 (013-Q6): the stretches from <paramref name="from"/> to the first non-null sample, between
    /// consecutive ones, and from the last to <paramref name="to"/>; a null doesn't end a stretch. The
    /// longest <see cref="PerformanceDataLimits.MaximumGaps"/>, ties by the earlier start, with no
    /// zero-length stretch. Each stretch is first clipped to the time outside every capped chunk (R5),
    /// as which of a capped chunk's time was read is unknown; a stretch that a capped chunk splits
    /// gives one piece on each side. Empty with no non-null sample.
    /// </summary>
    private static IReadOnlyList<PerformanceGap> Gaps(
        DateTime from,
        DateTime to,
        List<(DateTime Time, double Value)> values,
        IReadOnlyList<PerformanceSpan> truncatedChunks)
    {
        if (values.Count == 0)
        {
            return Array.Empty<PerformanceGap>();
        }

        var bounds = new List<DateTime>(values.Count + 2) { from };
        bounds.AddRange(values.Select(v => v.Time));
        bounds.Add(to);

        var capped = truncatedChunks.OrderBy(c => c.From).ToList();
        var stretches = new List<(DateTime From, DateTime To)>();
        for (var i = 1; i < bounds.Count; i++)
        {
            // Clip the stretch to the time outside every capped chunk, which was read in full.
            var start = bounds[i - 1];
            foreach (var chunk in capped)
            {
                if (chunk.To <= start || chunk.From >= bounds[i])
                {
                    continue;
                }

                if (chunk.From > start)
                {
                    stretches.Add((start, chunk.From));
                }

                start = chunk.To;
            }

            if (bounds[i] > start)
            {
                stretches.Add((start, bounds[i]));
            }
        }

        return stretches
            .OrderByDescending(s => (s.To - s.From).Ticks)
            .ThenBy(s => s.From)
            .Take(PerformanceDataLimits.MaximumGaps)
            .Select(s => new PerformanceGap(s.From, s.To, (int)Math.Round((s.To - s.From).TotalSeconds, MidpointRounding.AwayFromZero)))
            .ToList()
            .AsReadOnly();
    }

    /// <summary>
    /// R10: the median interval between consecutive non-null samples, the lower middle for an even
    /// count; null with fewer than two.
    /// </summary>
    private static TimeSpan? MedianInterval(List<(DateTime Time, double Value)> values)
    {
        if (values.Count < 2)
        {
            return null;
        }

        var intervals = new List<long>(values.Count - 1);
        for (var i = 1; i < values.Count; i++)
        {
            intervals.Add((values[i].Time - values[i - 1].Time).Ticks);
        }

        intervals.Sort();
        return TimeSpan.FromTicks(intervals[(intervals.Count - 1) / 2]);
    }

    /// <summary>
    /// The plain mean, kept within <paramref name="min"/> and <paramref name="max"/>: summing equal
    /// values can put the mean a hair outside them, and rounding, which is monotonic, then keeps
    /// <c>min ≤ avg ≤ max</c> (R10).
    /// </summary>
    private static double Mean(List<double> values, double min, double max)
    {
        var mean = values.Sum() / values.Count;
        return Math.Min(Math.Max(mean, min), max);
    }

    private static DateTime BucketStart(DateTime time, TimeSpan size) =>
        new DateTime(time.Ticks - (time.Ticks % size.Ticks), DateTimeKind.Utc);
}

/// <summary>The rollup of one window: the size used, the state, the summary, the points, the partial buckets and the gaps.</summary>
internal sealed class RollupResult
{
    public RollupResult(
        string bucket,
        string state,
        PerformanceSummary summary,
        IReadOnlyList<PerformancePoint> points,
        IReadOnlyList<DateTime> partialBuckets,
        IReadOnlyList<PerformanceGap> gaps)
    {
        Bucket = bucket;
        State = state;
        Summary = summary;
        Points = points;
        PartialBuckets = partialBuckets;
        Gaps = gaps;
    }

    /// <summary>The size used, one of <see cref="PerformanceBucket.Sizes"/>.</summary>
    public string Bucket { get; }

    /// <summary>One of the <c>state</c> values on <see cref="PerformanceData"/>.</summary>
    public string State { get; }

    public PerformanceSummary Summary { get; }

    public IReadOnlyList<PerformancePoint> Points { get; }

    public IReadOnlyList<DateTime> PartialBuckets { get; }

    public IReadOnlyList<PerformanceGap> Gaps { get; }
}
