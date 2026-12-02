using System;
using CookdownCommunity.Scom.Mcp.Core.Objects;

namespace CookdownCommunity.Scom.Mcp.Core.Performance;

/// <summary>The performance series a <c>scom_get_performance_data</c> call read.</summary>
/// <remarks>The labels, the object's display name and the rule's display name are text from SCOM, returned as data.</remarks>
public sealed class PerformanceSeriesInfo
{
    public PerformanceSeriesInfo(
        Guid seriesId,
        ObjectRef @object,
        string objectName,
        string counterName,
        string instanceName,
        PerformanceRuleRef rule)
    {
        SeriesId = seriesId;
        Object = @object;
        ObjectName = objectName;
        CounterName = counterName;
        InstanceName = instanceName;
        Rule = rule;
    }

    /// <summary>The series' ID.</summary>
    public Guid SeriesId { get; }

    /// <summary>The object that owns the series.</summary>
    public ObjectRef Object { get; }

    /// <summary>SCOM's object label, as it is, for example <c>Memory</c>.</summary>
    public string ObjectName { get; }

    /// <summary>SCOM's counter label, as it is. SCOM stores no units, so the name is the only clue to them.</summary>
    public string CounterName { get; }

    /// <summary>SCOM's instance label, as it is; empty when the counter has no instance.</summary>
    public string InstanceName { get; }

    /// <summary>The rule that collects the series.</summary>
    public PerformanceRuleRef Rule { get; }
}
