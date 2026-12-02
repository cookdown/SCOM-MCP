using System;
using System.Collections.Generic;
using System.Globalization;
using CookdownCommunity.Scom.Mcp.Core.Timeline;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Timeline;

/// <summary>
/// One object of the object set, copied into plain values so that no SDK object leaves the
/// object-set read (research R4, R10).
/// </summary>
internal sealed class TimelineObjectInfo
{
    public TimelineObjectInfo(Guid id, string displayName, DateTime? stateLastModified, bool inMaintenanceMode, DateTime? maintenanceModeLastModified)
    {
        Id = id;
        DisplayName = displayName;
        StateLastModified = stateLastModified;
        InMaintenanceMode = inMaintenanceMode;
        MaintenanceModeLastModified = maintenanceModeLastModified;
    }

    public Guid Id { get; }

    public string DisplayName { get; }

    /// <summary>When the object's health last changed, UTC; null when SCOM has no stamp.</summary>
    public DateTime? StateLastModified { get; }

    public bool InMaintenanceMode { get; }

    /// <summary>When the object's maintenance last changed, UTC; null when it was never in maintenance.</summary>
    public DateTime? MaintenanceModeLastModified { get; }
}

/// <summary>The object set: the target first, then the objects reached beneath it (research R4).</summary>
internal sealed class TimelineSet
{
    private readonly Dictionary<Guid, TimelineObjectInfo> _byId;

    public TimelineSet(IReadOnlyList<TimelineObjectInfo> objects, bool cut, bool readAsGroup)
    {
        Objects = objects;
        Cut = cut;
        ReadAsGroup = readAsGroup;
        Ids = new HashSet<Guid>();
        _byId = new Dictionary<Guid, TimelineObjectInfo>();

        foreach (var info in objects)
        {
            Ids.Add(info.Id);
            _byId[info.Id] = info;
        }
    }

    public IReadOnlyList<TimelineObjectInfo> Objects { get; }

    /// <summary>True when more than <see cref="TimelineLimits.MaximumObjects"/> objects were reached.</summary>
    public bool Cut { get; }

    /// <summary>True when the target is a group, so the set is the target alone (spec FR-004).</summary>
    public bool ReadAsGroup { get; }

    /// <summary>The IDs of <see cref="Objects"/>. Phase 2 keeps only rows whose object is here.</summary>
    public HashSet<Guid> Ids { get; }

    /// <summary>The object with <paramref name="id"/>, or null when it is not in the set.</summary>
    public TimelineObjectInfo? Find(Guid id) => _byId.TryGetValue(id, out var info) ? info : null;
}

/// <summary>
/// The window as the readers use it: both ends, the anchor, and the whole-second criteria
/// literals. <see cref="Lower"/> is <see cref="From"/> rounded down and <see cref="Upper"/> is
/// <see cref="To"/> rounded up, so SCOM's criteria never drop a row the window holds; each reader
/// then keeps only rows whose time is in <c>[From, To]</c>.
/// </summary>
internal sealed class TimelineSpan
{
    public TimelineSpan(DateTime from, DateTime to, DateTime anchor, string lower, string upper)
    {
        From = from;
        To = to;
        Anchor = anchor;
        Lower = lower;
        Upper = upper;
    }

    public DateTime From { get; }

    public DateTime To { get; }

    /// <summary>The alert's raise time, or the call's time for an object (research R2).</summary>
    public DateTime Anchor { get; }

    public string Lower { get; }

    public string Upper { get; }

    /// <summary>A span with its criteria literals built from <paramref name="from"/> and <paramref name="to"/>.</summary>
    public static TimelineSpan Create(DateTime from, DateTime to, DateTime anchor) =>
        new TimelineSpan(from, to, anchor, Literal(FloorToWholeSecond(from)), Literal(CeilingToWholeSecond(to)));

    private static string Literal(DateTime value) =>
        value.ToString("yyyy'-'MM'-'dd'T'HH':'mm':'ss", CultureInfo.InvariantCulture);

    // Repeats AlertOperations.CeilingToWholeSecond and FloorToWholeSecond.
    private static DateTime CeilingToWholeSecond(DateTime value)
    {
        var remainder = value.Ticks % TimeSpan.TicksPerSecond;
        var ticks = remainder == 0 ? value.Ticks : value.Ticks + (TimeSpan.TicksPerSecond - remainder);
        return new DateTime(ticks, DateTimeKind.Utc);
    }

    private static DateTime FloorToWholeSecond(DateTime value) =>
        new DateTime(value.Ticks - (value.Ticks % TimeSpan.TicksPerSecond), DateTimeKind.Utc);
}

/// <summary>One entry a source read, with its ID, unique within the source (research R12).</summary>
internal sealed class TimelineCandidate
{
    public TimelineCandidate(TimelineEntry entry, string id)
    {
        Entry = entry;
        Id = id;
    }

    public TimelineEntry Entry { get; }

    public string Id { get; }
}

/// <summary>What one source read: every candidate in the window, and whether the read was whole.</summary>
internal sealed class TimelineRead
{
    public TimelineRead(IReadOnlyList<TimelineCandidate> candidates, int? total, bool complete, string? cutReason)
    {
        Candidates = candidates;
        Total = total;
        Complete = complete;
        CutReason = cutReason;
    }

    public IReadOnlyList<TimelineCandidate> Candidates { get; }

    /// <summary>The number matched; null when the event scan reached its cap.</summary>
    public int? Total { get; }

    /// <summary>False when the read stopped before it read every row.</summary>
    public bool Complete { get; }

    /// <summary>Why the read stopped early; null when it did not.</summary>
    public string? CutReason { get; }

    /// <summary>A complete read with no candidates.</summary>
    public static TimelineRead Empty() => new TimelineRead(Array.Empty<TimelineCandidate>(), 0, true, null);

    /// <summary>A complete read of <paramref name="candidates"/>.</summary>
    public static TimelineRead Whole(List<TimelineCandidate> candidates) =>
        new TimelineRead(candidates.AsReadOnly(), candidates.Count, true, null);
}
