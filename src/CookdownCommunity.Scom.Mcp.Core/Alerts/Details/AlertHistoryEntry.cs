using System;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts.Details;

/// <summary>
/// One row of an alert's audit history.
/// </summary>
/// <remarks>
/// <see cref="ModifiedBy"/> and <see cref="Comments"/> are text from SCOM, returned as data. The
/// time is UTC with <see cref="DateTime.Kind"/> <see cref="DateTimeKind.Utc"/>. Every member that
/// may be null is a constructor parameter with a <c>null</c> default, for the MCP SDK's output
/// schema.
/// </remarks>
public sealed class AlertHistoryEntry
{
    public AlertHistoryEntry(DateTime timeModified, string modifiedBy, string? comments = null,
        ResolutionStateRef? resolutionState = null, string? owner = null, string? ticketId = null)
    {
        TimeModified = timeModified;
        ModifiedBy = modifiedBy;
        Comments = comments;
        ResolutionState = resolutionState;
        Owner = owner;
        TicketId = ticketId;
    }

    /// <summary>When SCOM wrote the row, UTC.</summary>
    public DateTime TimeModified { get; }

    /// <summary>Who wrote the row, as SCOM wrote it.</summary>
    public string ModifiedBy { get; }

    /// <summary>The row's comment, or null when the call had none.</summary>
    public string? Comments { get; }

    public ResolutionStateRef? ResolutionState { get; }
    public string? Owner { get; }
    public string? TicketId { get; }
}
