using System;
using CookdownCommunity.Scom.Mcp.Core.Performance;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Performance;

/// <summary>Performance operations on one management group connection.</summary>
public interface IPerformanceOperations : IOperations
{
    /// <summary>
    /// The performance series SCOM holds for one object (<paramref name="scope"/>
    /// <see cref="PerformanceCounterScope.Object"/>), or for the object's computer and everything on
    /// it (<see cref="PerformanceCounterScope.Computer"/>), each with its freshness over the last
    /// <see cref="PerformanceCounterLimits.FreshnessHours"/> hours. Nothing is cached. Null when SCOM
    /// has no object with this ID. A part SCOM could not read after the object is listed in
    /// <see cref="PerformanceCounterList.Unavailable"/>. Throws <see cref="ArgumentException"/> for a
    /// <paramref name="scope"/> other than the two values or a <paramref name="nameFilter"/> outside
    /// its rule, and <see cref="ArgumentOutOfRangeException"/> for a <paramref name="limit"/> outside
    /// 1 to <see cref="PerformanceCounterLimits.MaximumLimit"/>.
    /// </summary>
    PerformanceCounterList? ListPerformanceCounters(Guid objectId, string scope, string? nameFilter, int limit);

    /// <summary>
    /// One performance series' history for one object (story 013). It checks its arguments again as
    /// <see cref="ListPerformanceCounters"/> does, throwing <see cref="ArgumentException"/> for an
    /// empty GUID, an unknown bucket or a window outside <c>from ≤ to ≤ NowUtc</c>. Then it reads, in
    /// this order: the object, the series, the owner check (and the owner's name on a mismatch), the
    /// retention, the window checks, the samples in chunks, the rule and its overrides, then the
    /// rollup. Nothing is cached. A missing object or series, a series of another object, a window
    /// longer than the retention and a window no bucket fits are outcomes, not exceptions. A
    /// collection part SCOM could not read is listed in <see cref="PerformanceData.Unavailable"/>;
    /// any other failed read throws.
    /// </summary>
    PerformanceDataOutcome GetPerformanceData(PerformanceDataRequest request);
}
