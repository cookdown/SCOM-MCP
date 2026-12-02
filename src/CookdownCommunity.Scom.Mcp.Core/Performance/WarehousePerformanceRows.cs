using System;
using System.Collections.Generic;
using System.Linq;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>A warehouse query row before samples from the same counter are grouped.</summary>
public readonly struct WarehousePerformanceRow
{
    public WarehousePerformanceRow(
        string entity, string? entityPath, string objectName, string counterName, string? instanceName,
        DateTime timestampUtc, double value)
    {
        Entity = entity;
        EntityPath = entityPath;
        ObjectName = objectName;
        CounterName = counterName;
        InstanceName = instanceName;
        TimestampUtc = timestampUtc;
        Value = value;
    }

    public string Entity { get; }
    public string? EntityPath { get; }
    public string ObjectName { get; }
    public string CounterName { get; }
    public string? InstanceName { get; }
    public DateTime TimestampUtc { get; }
    public double Value { get; }
}

/// <summary>Shapes the newest rows returned by the warehouse into chronological series.</summary>
public static class WarehousePerformanceRows
{
    public static PerformanceQueryResult Group(
        IReadOnlyList<WarehousePerformanceRow> newestRows,
        DateTime fromUtc,
        DateTime toUtc,
        DataResolution resolution,
        SummaryValueType summaryValueType,
        int limit)
    {
        var series = newestRows.Take(limit)
            .GroupBy(row => new { row.EntityPath, row.Entity, row.ObjectName, row.CounterName, row.InstanceName })
            .Select(group => new PerformanceSeries
            {
                Entity = group.Key.Entity,
                EntityPath = group.Key.EntityPath,
                ObjectName = group.Key.ObjectName,
                CounterName = group.Key.CounterName,
                InstanceName = group.Key.InstanceName,
                Samples = group.OrderBy(row => row.TimestampUtc)
                    .Select(row => new PerformanceSample { TimestampUtc = row.TimestampUtc, Value = row.Value })
                    .ToList(),
            })
            .OrderBy(item => item.Entity, StringComparer.OrdinalIgnoreCase)
            .ThenBy(item => item.InstanceName, StringComparer.OrdinalIgnoreCase)
            .ToList();

        return new PerformanceQueryResult
        {
            Series = series,
            Resolution = resolution,
            SummaryValueType = resolution == DataResolution.Raw ? null : summaryValueType,
            FromUtc = fromUtc,
            ToUtc = toUtc,
            SampleCount = Math.Min(newestRows.Count, limit),
            Truncated = newestRows.Count > limit,
        };
    }
}
