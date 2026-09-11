using System;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// A single SCOM alert, flattened for return to an MCP client.
/// </summary>
/// <remarks>
/// Narrower than the SDK's <c>MonitoringAlert</c> by design: every field costs context, so
/// this carries what triage needs plus the <see cref="Id"/> to fetch the rest.
/// </remarks>
public sealed class AlertRecord
{
    public Guid Id { get; set; }

    /// <summary>e.g. "Logical disk free space is low".</summary>
    public string Name { get; set; } = string.Empty;

    /// <summary>Display name of the entity the alert was raised against.</summary>
    public string? Source { get; set; }

    /// <summary>Disambiguates identically named sources.</summary>
    public string? SourcePath { get; set; }

    public AlertSeverity Severity { get; set; }

    public AlertPriority Priority { get; set; }

    /// <summary>0 is New, 255 is Closed, others are deployment-defined.</summary>
    public int ResolutionState { get; set; }

    /// <summary>Resolved against the management group.</summary>
    public string? ResolutionStateName { get; set; }

    public DateTime TimeRaisedUtc { get; set; }

    public DateTime LastModifiedUtc { get; set; }

    public int RepeatCount { get; set; }

    /// <summary>A monitor rather than a rule raised it.</summary>
    public bool IsMonitorAlert { get; set; }

    public string? Owner { get; set; }
}
