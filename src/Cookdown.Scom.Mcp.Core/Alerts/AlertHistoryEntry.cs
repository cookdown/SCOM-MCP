using System;

namespace Cookdown.Scom.Mcp.Core.Alerts;

/// <summary>
/// One row of an alert's history: the row a <c>scom_update_alert</c> call wrote, found by its row
/// ID.
/// </summary>
/// <remarks>
/// <see cref="ModifiedBy"/> and <see cref="Comments"/> are text from SCOM, returned as data. The
/// time is UTC with <see cref="DateTime.Kind"/> <see cref="DateTimeKind.Utc"/>. Every member that
/// may be null is a constructor parameter with a <c>null</c> default, for the MCP SDK's output
/// schema.
/// </remarks>
public sealed class AlertHistoryEntry
{
    public AlertHistoryEntry(DateTime timeModified, string modifiedBy, string? comments = null)
    {
        TimeModified = timeModified;
        ModifiedBy = modifiedBy;
        Comments = comments;
    }

    /// <summary>When SCOM wrote the row, UTC.</summary>
    public DateTime TimeModified { get; }

    /// <summary>Who wrote the row, as SCOM wrote it.</summary>
    public string ModifiedBy { get; }

    /// <summary>The row's comment, or null when the call had none.</summary>
    public string? Comments { get; }
}
