using System;

namespace CookdownCommunity.Scom.Mcp.Core.Objects;

/// <summary>
/// A part of a detail result that SCOM could not read. The rest of the result is still returned.
/// </summary>
public sealed class UnavailablePart
{
    /// <summary>The object's most-derived classes.</summary>
    public const string Classes = "classes";

    /// <summary>The object's host.</summary>
    public const string Host = "host";

    /// <summary>The object's current maintenance window.</summary>
    public const string MaintenanceWindow = "maintenanceWindow";

    /// <summary>The top monitor's aggregates.</summary>
    public const string Aggregates = "aggregates";

    /// <summary>The top monitor's health changes.</summary>
    public const string History = "history";

    /// <summary>The workflow's target class (<c>scom_get_workflow</c>).</summary>
    public const string Target = "target";

    /// <summary>The monitor's parent monitor (<c>scom_get_workflow</c>).</summary>
    public const string Parent = "parent";

    /// <summary>The workflow's knowledge, or one of its articles (<c>scom_get_workflow</c>).</summary>
    public const string Knowledge = "knowledge";

    /// <summary>The alert's object (<c>scom_get_alert_actions</c>).</summary>
    public const string Object = "object";

    /// <summary>The tasks for the alert's object (<c>scom_get_alert_actions</c>).</summary>
    public const string Tasks = "tasks";

    /// <summary>The fresh read of the monitor that raised the alert (<c>scom_get_alert_actions</c>).</summary>
    public const string Monitor = "monitor";

    /// <summary>The unit monitor's type, for its on-demand detection (<c>scom_get_alert_actions</c>).</summary>
    public const string MonitorType = "monitorType";

    /// <summary>The monitor's state on the alert's object (<c>scom_get_alert_actions</c>).</summary>
    public const string State = "state";

    /// <summary>The monitor's diagnostics (<c>scom_get_alert_actions</c>).</summary>
    public const string Diagnostics = "diagnostics";

    /// <summary>The monitor's recoveries (<c>scom_get_alert_actions</c>).</summary>
    public const string Recoveries = "recoveries";

    /// <summary>The object's computer: the hosting walk, the <c>System.Computer</c> lookup or the containment parents (<c>scom_list_performance_counters</c>).</summary>
    public const string Computer = "computer";

    /// <summary>The computer's containment subtree (<c>scom_list_performance_counters</c>).</summary>
    public const string Subtree = "subtree";

    /// <summary>The series read for the whole object set (<c>scom_list_performance_counters</c>).</summary>
    public const string Series = "series";

    /// <summary>One row's samples in the freshness window (<c>scom_list_performance_counters</c>).</summary>
    public const string Freshness = "freshness";

    /// <summary>The count of performance-collection rules for the empty note (<c>scom_list_performance_counters</c>).</summary>
    public const string Rules = "rules";

    /// <summary>The collecting rule's interval and optimized-collection settings (<c>scom_get_performance_data</c>).</summary>
    public const string Collection = "collection";

    public UnavailablePart(string part, string reason, Guid? objectId = null)
    {
        Part = part;
        Reason = reason;
        ObjectId = objectId;
    }

    /// <summary>One of the part constants on this type.</summary>
    public string Part { get; }

    /// <summary>The failure's message, text from SCOM returned as data.</summary>
    public string Reason { get; }

    /// <summary>
    /// The object whose read failed, when a tool names it; null, and left out, otherwise. Which tools
    /// and parts set it is each tool's contract, not a list kept here.
    /// </summary>
    public Guid? ObjectId { get; }
}
