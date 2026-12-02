using System.Collections.Generic;

namespace Cookdown.Scom.Mcp.Core.Alerts;

/// <summary>
/// Story 028, FR-008: one read of an alert after an update whose outcome is unknown. The alert in
/// the same shape as a successful update's, and its newest history rows, so the caller can see
/// whether the change, comment, ticket ID or custom fields were stored before trying again.
/// </summary>
public sealed class AlertAfterUnknownUpdate
{
    public AlertAfterUnknownUpdate(UpdatedAlert alert, IReadOnlyList<AlertHistoryEntry> recentHistory)
    {
        Alert = alert;
        RecentHistory = recentHistory;
    }

    /// <summary>The alert as SCOM holds it now.</summary>
    public UpdatedAlert Alert { get; }

    /// <summary>The alert's newest history rows, newest first.</summary>
    public IReadOnlyList<AlertHistoryEntry> RecentHistory { get; }
}
