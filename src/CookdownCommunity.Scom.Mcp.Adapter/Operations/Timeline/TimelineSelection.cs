using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using CookdownCommunity.Scom.Mcp.Core.Timeline;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Timeline;

/// <summary>Choosing each source's entries and merging them (research R12).</summary>
internal static class TimelineSelection
{
    /// <summary>
    /// The <paramref name="limit"/> candidates nearest <paramref name="anchor"/>, and the
    /// source's summary.
    /// </summary>
    public static (IReadOnlyList<TimelineCandidate> Kept, TimelineSourceSummary Summary) Select(
        TimelineRead read, DateTime anchor, int limit, string name, DateTime readAt)
    {
        var kept = read.Candidates
            .OrderBy(c => Math.Abs((c.Entry.Time - anchor).Ticks))
            .ThenByDescending(c => c.Entry.Time)
            .ThenBy(c => c.Id, StringComparer.Ordinal)
            .Take(limit)
            .ToList()
            .AsReadOnly();

        if (read.Candidates.Count == 0 && read.Complete)
        {
            return (kept, new TimelineSourceSummary(name, TimelineSourceSummary.None, 0, total: 0, readAt: readAt));
        }

        if (kept.Count < read.Candidates.Count || !read.Complete)
        {
            // Unscanned events may fall between the kept ones, so a capped scan claims no cover.
            var covered = kept.Count > 0 && read.Total.HasValue;

            return (kept, new TimelineSourceSummary(
                name,
                TimelineSourceSummary.CutShort,
                kept.Count,
                total: read.Total,
                coveredFrom: covered ? kept.Min(c => c.Entry.Time) : (DateTime?)null,
                coveredTo: covered ? kept.Max(c => c.Entry.Time) : (DateTime?)null,
                readAt: readAt,
                reason: read.CutReason ?? "Ask for up to " + TimelineLimits.MaximumLimit.ToString(CultureInfo.InvariantCulture) + " entries or narrow the window."));
        }

        return (kept, new TimelineSourceSummary(name, TimelineSourceSummary.Complete, kept.Count, total: read.Total, readAt: readAt));
    }

    /// <summary>Every source's kept candidates, newest first, then by source name and ID.</summary>
    public static IReadOnlyList<TimelineCandidate> Merge(IEnumerable<TimelineCandidate> candidates) =>
        candidates
            .OrderByDescending(c => c.Entry.Time)
            .ThenBy(c => c.Entry.Source, StringComparer.Ordinal)
            .ThenBy(c => c.Id, StringComparer.Ordinal)
            .ToList()
            .AsReadOnly();
}
