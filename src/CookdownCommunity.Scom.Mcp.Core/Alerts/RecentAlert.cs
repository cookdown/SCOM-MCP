using System;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// One alert raised in the management group.
/// </summary>
/// <remarks>
/// <see cref="Name"/> and <see cref="Source"/> are text from SCOM, returned as data. Both times
/// are UTC with <see cref="DateTime.Kind"/> <see cref="DateTimeKind.Utc"/>.
/// </remarks>
public sealed class RecentAlert
{
    public RecentAlert(
        Guid id,
        string name,
        string severity,
        string priority,
        ResolutionStateRef resolutionState,
        DateTime timeRaised,
        DateTime lastModified,
        string source,
        bool isMonitorAlert,
        string? sourcePath = null,
        string? owner = null)
    {
        Id = id;
        Name = name;
        Severity = severity;
        Priority = priority;
        ResolutionState = resolutionState;
        TimeRaised = timeRaised;
        LastModified = lastModified;
        Source = source;
        IsMonitorAlert = isMonitorAlert;
        SourcePath = sourcePath;
        Owner = owner;
    }

    /// <summary>The alert's ID.</summary>
    public Guid Id { get; }

    /// <summary>The alert's formatted name as SCOM returns it.</summary>
    public string Name { get; }

    /// <summary>The severity's name, or its number when SCOM reports an unknown value.</summary>
    public string Severity { get; }

    /// <summary>The priority's name, or its number when SCOM reports an unknown value.</summary>
    public string Priority { get; }

    /// <summary>The alert's resolution state.</summary>
    public ResolutionStateRef ResolutionState { get; }

    /// <summary>When the alert was raised, UTC.</summary>
    public DateTime TimeRaised { get; }

    /// <summary>When the alert was last modified, UTC.</summary>
    public DateTime LastModified { get; }

    /// <summary>The display name of the object the alert was raised on, as SCOM returns it.</summary>
    public string Source { get; }

    public string? SourcePath { get; }
    public string? Owner { get; }

    /// <summary>Whether a monitor, rather than a rule, raised the alert.</summary>
    public bool IsMonitorAlert { get; }
}
