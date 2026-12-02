using System;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// The monitor that raised an alert, as a monitor-close confirmation names it.
/// <see cref="DisplayName"/> is null when the monitor cannot be read.
/// </summary>
public sealed class AlertMonitorRef
{
    public AlertMonitorRef(Guid id, string? displayName = null)
    {
        Id = id;
        DisplayName = displayName;
    }

    /// <summary>The monitor's ID, as stored on the alert.</summary>
    public Guid Id { get; }

    /// <summary>
    /// The monitor's display name, or its name when the display name is empty; null when the
    /// monitor cannot be read.
    /// </summary>
    public string? DisplayName { get; }
}
