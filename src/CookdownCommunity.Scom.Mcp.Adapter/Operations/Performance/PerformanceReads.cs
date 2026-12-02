using System;
using System.Collections.Generic;
using System.Linq;
using CookdownCommunity.Scom.Mcp.Core.Performance;
using Microsoft.EnterpriseManagement;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Performance;

/// <summary>
/// The performance reads (research R4 to R6): the one series read for the whole object set, the
/// filter, the order and the limit, and one row's freshness. The only place that reads series or
/// samples. Failures propagate: the area lists them in <c>unavailable</c>.
/// </summary>
internal static class PerformanceReads
{
    /// <summary>
    /// R4: one <c>IN</c> read over the set's IDs. The criteria is built from the GUIDs only, in
    /// lower-case <c>D</c> format, never from the caller's text. A row whose owner isn't in the set
    /// is dropped. The read stops past <see cref="PerformanceCounterLimits.MaximumSeriesRead"/> kept
    /// rows, keeping them, and reports the cut.
    /// </summary>
    internal static SeriesRead ReadSeries(ManagementGroup group, IReadOnlyCollection<Guid> objectIds)
    {
        var criteria = "MonitoringObjectId IN (" + string.Join(", ", objectIds.Select(id => "'" + id.ToString("D") + "'")) + ")";
        var owners = new HashSet<Guid>(objectIds);
        var rows = new List<SeriesRow>();
        var cut = false;

        using (var reader = group.OperationalData.GetMonitoringPerformanceDataReader(new MonitoringPerformanceDataCriteria(criteria)))
        {
            // C32: the cap plus one in one batch, so a capped read is one round trip.
            reader.BufferSize = PerformanceCounterLimits.MaximumSeriesRead + 1;

            while (reader.Read())
            {
                var data = reader.GetMonitoringPerformanceData();
                if (data is null)
                {
                    break;
                }

                if (!owners.Contains(data.MonitoringObjectId))
                {
                    continue;
                }

                if (rows.Count == PerformanceCounterLimits.MaximumSeriesRead)
                {
                    cut = true;
                    break;
                }

                rows.Add(new SeriesRow(data));
            }
        }

        return new SeriesRead(rows.AsReadOnly(), cut);
    }

    /// <summary>
    /// R5: keeps the rows whose object, counter or instance name contains
    /// <paramref name="nameFilter"/> (ordinal, ignoring case; every row when it is null), orders
    /// them by owner, then within an owner, and takes the first <paramref name="limit"/>.
    /// </summary>
    internal static RowSelection Select(
        IReadOnlyList<SeriesRow> rows,
        IReadOnlyList<PerformanceSetObject> set,
        string? nameFilter,
        int limit)
    {
        var byId = set.ToDictionary(o => o.Id);

        // Owners: the requested object, then the computer, then the rest by display name, then ID.
        var ownerRank = set
            .OrderBy(o => RelationRank(o.Relation))
            .ThenBy(o => o.DisplayName, StringComparer.OrdinalIgnoreCase)
            .ThenBy(o => o.Id.ToString("D"), StringComparer.OrdinalIgnoreCase)
            .Select((o, i) => (o.Id, i))
            .ToDictionary(p => p.Id, p => p.i);

        var matched = rows
            .Where(r => byId.ContainsKey(r.OwnerId) && Matches(r, nameFilter))
            .ToList();

        // Rows within an owner: object name, counter name, instance name (an empty one first, as
        // the empty string sorts first), rule display name, then series ID, each ignoring case.
        var returned = matched
            .OrderBy(r => ownerRank[r.OwnerId])
            .ThenBy(r => r.ObjectName, StringComparer.OrdinalIgnoreCase)
            .ThenBy(r => r.CounterName, StringComparer.OrdinalIgnoreCase)
            .ThenBy(r => r.InstanceName, StringComparer.OrdinalIgnoreCase)
            .ThenBy(r => r.RuleDisplayName, StringComparer.OrdinalIgnoreCase)
            .ThenBy(r => r.Id.ToString("D"), StringComparer.OrdinalIgnoreCase)
            .Take(limit)
            .ToList();

        return new RowSelection(matched.Count, returned.AsReadOnly());
    }

    /// <summary>
    /// R6: one row's samples whose time falls inside the exact window from
    /// <paramref name="nowUtc"/> minus <see cref="PerformanceCounterLimits.FreshnessHours"/> to
    /// <paramref name="nowUtc"/>. SCOM is asked from the start cut to the whole second to
    /// <paramref name="nowUtc"/> cut to the whole second plus one second (C33: the SDK writes the
    /// bounds without fractions of a second). The newest counted sample is kept, not the last one
    /// read, as the order is not documented. Past
    /// <see cref="PerformanceCounterLimits.MaximumSamplesRead"/> samples the read stops.
    /// </summary>
    internal static Freshness ReadFreshness(SeriesRow row, DateTime nowUtc)
    {
        var start = nowUtc.AddHours(-PerformanceCounterLimits.FreshnessHours);
        var sdkStart = WholeSecond(start);
        var sdkEnd = WholeSecond(nowUtc).AddSeconds(1);

        var count = 0;
        DateTime? newest = null;

        using (var reader = row.Data.GetValueReader(sdkStart, sdkEnd))
        {
            reader.BufferSize = PerformanceCounterLimits.MaximumSamplesRead + 1;

            while (reader.Read())
            {
                var value = reader.GetMonitoringPerformanceDataValue();
                if (value is null)
                {
                    break;
                }

                var sampled = AsScomUtc(value.TimeSampled);
                if (sampled < start || sampled > nowUtc)
                {
                    continue;
                }

                if (count == PerformanceCounterLimits.MaximumSamplesRead)
                {
                    return new Freshness(count, null, true);
                }

                count++;
                if (newest is null || sampled > newest.Value)
                {
                    newest = sampled;
                }
            }
        }

        return new Freshness(count, newest, false);
    }

    /// <summary>Kept when its object, counter or instance name contains the filter, ordinal and ignoring case.</summary>
    private static bool Matches(SeriesRow row, string? nameFilter)
    {
        if (nameFilter is null)
        {
            return true;
        }

        return row.ObjectName.IndexOf(nameFilter, StringComparison.OrdinalIgnoreCase) >= 0
            || row.CounterName.IndexOf(nameFilter, StringComparison.OrdinalIgnoreCase) >= 0
            || row.InstanceName.IndexOf(nameFilter, StringComparison.OrdinalIgnoreCase) >= 0;
    }

    private static int RelationRank(string relation)
    {
        switch (relation)
        {
            case PerformanceCounterOwner.Requested:
                return 0;
            case PerformanceCounterOwner.Computer:
                return 1;
            default:
                return 2;
        }
    }

    private static DateTime WholeSecond(DateTime value) =>
        new DateTime(value.Ticks - (value.Ticks % TimeSpan.TicksPerSecond), DateTimeKind.Utc);
}

/// <summary>One object in the set: its ID, its display name as the set read it, and its relation.</summary>
internal sealed class PerformanceSetObject
{
    public PerformanceSetObject(Guid id, string displayName, string relation)
    {
        Id = id;
        DisplayName = displayName;
        Relation = relation;
    }

    public Guid Id { get; }

    public string DisplayName { get; }

    /// <summary><see cref="PerformanceCounterOwner.Requested"/>, <see cref="PerformanceCounterOwner.Computer"/> or <see cref="PerformanceCounterOwner.OnComputer"/>.</summary>
    public string Relation { get; }
}

/// <summary>
/// One series row, its labels read once, with null labels as empty. Holds the SDK row for its
/// freshness read, so it never leaves the <c>UseManagementGroup</c> callback.
/// </summary>
internal sealed class SeriesRow
{
    public SeriesRow(MonitoringPerformanceData data)
    {
        Data = data;
        Id = data.Id;
        OwnerId = data.MonitoringObjectId;
        // R8's MonitoringClassId: the SDK marks it obsolete in favour of ClassId, the same value.
        ClassId = data.ClassId;
        ObjectName = data.ObjectName ?? string.Empty;
        CounterName = data.CounterName ?? string.Empty;
        InstanceName = data.InstanceName ?? string.Empty;
        RuleId = data.RuleId;
        RuleDisplayName = data.RuleDisplayName ?? string.Empty;
    }

    public MonitoringPerformanceData Data { get; }

    public Guid Id { get; }

    public Guid OwnerId { get; }

    public Guid ClassId { get; }

    public string ObjectName { get; }

    public string CounterName { get; }

    public string InstanceName { get; }

    public Guid RuleId { get; }

    public string RuleDisplayName { get; }
}

/// <summary>The kept rows of the series read, and whether it stopped at the cap.</summary>
internal sealed class SeriesRead
{
    public SeriesRead(IReadOnlyList<SeriesRow> rows, bool cut)
    {
        Rows = rows;
        Cut = cut;
    }

    public IReadOnlyList<SeriesRow> Rows { get; }

    public bool Cut { get; }
}

/// <summary>The number of rows that passed the filter, and the rows returned in order.</summary>
internal sealed class RowSelection
{
    public RowSelection(int matched, IReadOnlyList<SeriesRow> returned)
    {
        Matched = matched;
        Returned = returned;
    }

    public int Matched { get; }

    public IReadOnlyList<SeriesRow> Returned { get; }
}

/// <summary>One row's samples in the freshness window: the count, the newest time and whether the read stopped at the cap.</summary>
internal sealed class Freshness
{
    public Freshness(int samples, DateTime? lastSample, bool cut)
    {
        Samples = samples;
        LastSample = lastSample;
        Cut = cut;
    }

    public int Samples { get; }

    public DateTime? LastSample { get; }

    public bool Cut { get; }
}
