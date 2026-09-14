using System;
using System.ComponentModel;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// A single SCOM alert, flattened for return to an MCP client.
/// </summary>
/// <remarks>
/// Narrower than the SDK's <c>MonitoringAlert</c> by design: every field costs context, so
/// this carries what triage needs plus the <see cref="Id"/> to fetch the rest with
/// <c>scom_get_alert</c>.
/// </remarks>
public sealed class AlertRecord
{
    [Description("Stable identifier for this alert. Pass it to scom_get_alert for the description, context and product knowledge.")]
    public Guid Id { get; set; }

    [Description("What the alert is called, e.g. 'Logical disk free space is low'. The same wording for every occurrence, so it groups well.")]
    public string Name { get; set; } = string.Empty;

    [Description("Display name of the monitored object the alert was raised against.")]
    public string? Source { get; set; }

    [Description("Where that object is hosted, which is what tells two identically named sources apart.")]
    public string? SourcePath { get; set; }

    [Description("How bad SCOM considers this: Critical, Warning or Information.")]
    public AlertSeverity Severity { get; set; }

    [Description("How urgent SCOM considers this. Severity and priority are set independently by the management pack author, so a Critical alert may still be Low priority.")]
    public AlertPriority Priority { get; set; }

    [Description("Where the alert has got to, as a SCOM number. 0 is New and 255 is Closed; anything between is defined by this deployment.")]
    public int ResolutionState { get; set; }

    [Description("Name of that resolution state, resolved against this management group.")]
    public string? ResolutionStateName { get; set; }

    [Description("When the alert was first raised (UTC).")]
    public DateTime TimeRaisedUtc { get; set; }

    [Description("When the alert was last changed (UTC), by a person or by a repeat occurrence.")]
    public DateTime LastModifiedUtc { get; set; }

    [Description("How many times the condition has recurred since the alert was raised. A high count on a recent alert means a flapping condition, not many separate problems.")]
    public int RepeatCount { get; set; }

    [Description("True when a monitor raised the alert, which means it also carries health state and will close itself when the condition clears. False means a rule raised it, and it will stay open until somebody closes it.")]
    public bool IsMonitorAlert { get; set; }

    [Description("Who has taken ownership of the alert. Null means nobody has picked it up.")]
    public string? Owner { get; set; }
}
