using System;

namespace CookdownCommunity.Scom.Mcp.Core.Maintenance;

/// <summary>An object's current maintenance window.</summary>
/// <remarks>
/// <see cref="Comments"/> and <see cref="User"/> are text from SCOM, returned as data. Times are UTC
/// with <see cref="DateTime.Kind"/> <see cref="DateTimeKind.Utc"/>.
/// </remarks>
public sealed class MaintenanceWindowInfo
{
    public MaintenanceWindowInfo(
        DateTime startTime,
        DateTime scheduledEndTime,
        DateTime lastModified,
        string reason,
        string user,
        string? comments = null,
        Guid? monitoringObjectId = null)
    {
        StartTime = startTime;
        ScheduledEndTime = scheduledEndTime;
        Reason = reason;
        Comments = comments;
        User = user;
        LastModified = lastModified;
        MonitoringObjectId = monitoringObjectId;
    }

    /// <summary>When the window started, UTC.</summary>
    public DateTime StartTime { get; }

    /// <summary>When the window is scheduled to end, UTC.</summary>
    public DateTime ScheduledEndTime { get; }

    /// <summary>SCOM's reason name, for example <c>PlannedOther</c>.</summary>
    public string Reason { get; }

    /// <summary>The window's comments, or null when it has none.</summary>
    public string? Comments { get; }

    /// <summary>The account that last changed the window.</summary>
    public string User { get; }

    /// <summary>When the window last changed (start, extend or stop), UTC.</summary>
    public DateTime LastModified { get; }

    /// <summary>The object ID on the SDK window record.</summary>
    public Guid? MonitoringObjectId { get; }
}
