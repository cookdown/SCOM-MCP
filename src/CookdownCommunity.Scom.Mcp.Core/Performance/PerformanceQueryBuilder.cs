using System;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>
/// Builds the T-SQL for a performance query against the SCOM data warehouse.
/// </summary>
/// <remarks>
/// Every caller-supplied value is a parameter; only the view and value column vary, and both
/// come from closed enums, so no caller input reaches the statement text.
/// <para>
/// The ordering is contractual. <c>TOP</c> keeps whatever the <c>ORDER BY</c> puts first, so
/// ordering by entity would make truncation drop whole entities — ten servers asked for, one
/// answered. Newest-first costs every series its oldest samples instead. The repository
/// re-sorts each series chronologically.
/// </para>
/// </remarks>
public static class PerformanceQueryBuilder
{
    /// <summary>Builds the statement text for the given resolution and aggregate.</summary>
    public static string Build(DataResolution resolution, SummaryValueType summaryValueType)
    {
        var view = ViewFor(resolution);
        var valueColumn = ValueColumnFor(resolution, summaryValueType);

        return $@"
SELECT TOP (@limit)
       me.ManagedEntityDefaultName AS Entity,
       me.Path                     AS EntityPath,
       pr.ObjectName               AS ObjectName,
       pr.CounterName              AS CounterName,
       pri.InstanceName            AS InstanceName,
       p.DateTime                  AS TimestampUtc,
       p.{valueColumn}             AS Value
FROM   {view} AS p
       INNER JOIN vPerformanceRuleInstance AS pri
               ON pri.PerformanceRuleInstanceRowId = p.PerformanceRuleInstanceRowId
       INNER JOIN vPerformanceRule AS pr
               ON pr.RuleRowId = pri.RuleRowId
       INNER JOIN vManagedEntity AS me
               ON me.ManagedEntityRowId = p.ManagedEntityRowId
WHERE  p.DateTime >= @fromUtc
  AND  p.DateTime <  @toUtc
  AND  pr.CounterName = @counterName
  AND  (@objectName   IS NULL OR pr.ObjectName    = @objectName)
  AND  (@instanceName IS NULL OR pri.InstanceName = @instanceName)
  AND  (@entity       IS NULL OR me.Path = @entity OR me.ManagedEntityDefaultName = @entity)
ORDER BY p.DateTime DESC;";
    }

    /// <summary>The warehouse view holding samples at the given resolution.</summary>
    public static string ViewFor(DataResolution resolution) => resolution switch
    {
        DataResolution.Raw => "Perf.vPerfRaw",
        DataResolution.Hourly => "Perf.vPerfHourly",
        DataResolution.Daily => "Perf.vPerfDaily",
        DataResolution.Auto => throw new ArgumentException(
            "Auto must be resolved by DataResolutionSelector before building a query.",
            nameof(resolution)),
        _ => throw new ArgumentOutOfRangeException(nameof(resolution), resolution, "Unknown resolution."),
    };

    /// <summary><c>vPerfRaw</c> has no aggregates, so the summary type does not apply to it.</summary>
    public static string ValueColumnFor(DataResolution resolution, SummaryValueType summaryValueType)
    {
        if (resolution == DataResolution.Raw)
        {
            return "SampleValue";
        }

        return summaryValueType switch
        {
            SummaryValueType.Average => "AverageValue",
            SummaryValueType.Minimum => "MinValue",
            SummaryValueType.Maximum => "MaxValue",
            _ => throw new ArgumentOutOfRangeException(
                nameof(summaryValueType), summaryValueType, "Unknown summary value type."),
        };
    }
}
