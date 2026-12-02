using System;
using System.Collections.Generic;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using AlertDetails = CookdownCommunity.Scom.Mcp.Core.Alerts.Details;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;

/// <summary>Alert operations on one management group connection.</summary>
public interface IAlertOperations : IOperations
{
    /// <summary>
    /// Every alert resolution state in the management group, built-in and custom, ordered by
    /// code. Read on first call and cached for the life of the connection.
    /// </summary>
    IReadOnlyList<ResolutionState> GetResolutionStates();

    /// <summary>
    /// Alerts raised at or after <paramref name="sinceUtc"/> (Kind Utc), newest raised first, at
    /// most <paramref name="limit"/> (1 to 200). State, so never cached.
    /// </summary>
    RecentAlertList GetManagementGroupAlerts(DateTime sinceUtc, int limit);

    /// <summary>Three fresh open-alert counts, with each failed count reported independently.</summary>
    ScomOverview ReadOverview(int hours);

    /// <summary>Capture all visible alerts matching the filters, or serve one saved page.</summary>
    FindAlertPage FindAlerts(AlertSearchFilters filters, int limit, Guid? cursor, DateTime startedAtUtc,
        long startedTimestamp, CancellationToken cancellationToken);

    /// <summary>
    /// One alert by its ID, with the monitor or rule that raised it, that workflow's management
    /// pack and the source object's class. State, never cached; null when SCOM has no alert with
    /// this ID.
    /// </summary>
    AlertDetails.AlertDetail? GetAlert(Guid id, bool includeContext = true, bool includeHistory = false,
        bool includeKnowledge = false, bool includeCustomFields = false, CancellationToken cancellationToken = default);

    /// <summary>
    /// What an operator can do next about one alert (story 011): the alert, the update option, the
    /// tasks for its object and, for a monitor's alert, reset, recalculate, the monitor's
    /// diagnostics and its recoveries. It runs inside the <c>UseManagementGroup</c> callback, in this
    /// order: story 005's alert read; the object; the tasks; then, for a monitor's alert, the fresh
    /// monitor read, the state, the unit monitor type, the diagnostics and the recoveries. Each read
    /// after the alert is guarded: a failure lists its part as unavailable and leaves out the kinds
    /// that need it. Each list holds at most <paramref name="limit"/> rows; the limit has already
    /// passed the Host's check. It runs, resets or changes nothing. The alert and the state are
    /// never cached; the monitor and its type are, as configuration. Null when SCOM has no alert
    /// with this ID.
    /// </summary>
    AlertActions? GetAlertActions(Guid alertId, int limit, bool writes);

    /// <summary>Preview, submit one confirmed action, or read one result.</summary>
    object ExecuteAction(ExecuteActionRequest request, Func<Guid?, ActionPreviewToken>? issuePreview, ActionExecutionTiming timing);

    /// <summary>
    /// Changes one alert (story 010 spec FR-004 steps 2 to 8): checks the resolution state against
    /// the catalogue, loads the alert fresh, compares, asks before closing an alert raised by a
    /// monitor, writes once with one retry on a concurrent change, and reads the stored values and
    /// the new history row back. SDK refusals become outcomes; any other failure is thrown. Nothing
    /// about the alert is cached. The request has already passed the Host's input checks.
    /// </summary>
    AlertUpdateOutcome UpdateAlert(AlertUpdateRequest request);

    /// <summary>
    /// Story 028, FR-008: reads an alert after an update whose outcome is unknown, in the shape of a
    /// successful update's alert, with its newest history rows. Null when no alert has the ID. Never writes.
    /// </summary>
    AlertAfterUnknownUpdate? ReadAfterUnknownUpdate(Guid alertId);
}
