using System;
using System.Collections.Generic;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using Microsoft.EnterpriseManagement;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;

internal sealed partial class AlertOperations
{
    internal static readonly string OpenAlertsCriteria = FormattableString.Invariant($"ResolutionState != {ClosedCode}");

    internal static string SeverityCriteria(int severity) =>
        FormattableString.Invariant($"Severity = {severity}");

    internal static int CountAlerts(ManagementGroup group, string criteria) =>
        group.OperationalData.GetMonitoringAlertsCount(new MonitoringAlertCriteria(criteria));

    public ScomOverview ReadOverview(int hours)
    {
        const string openPart = "open";
        const string raisedPart = "openRaisedSince";
        const string errorPart = "openError";

        var since = CeilingToSqlDateTime(DateTime.UtcNow.AddHours(-hours));
        var unavailable = new List<UnavailablePart>();
        var open = ReadCount(openPart, OpenAlertsCriteria);
        var openRaisedSince = ReadCount(raisedPart, OpenAlertsCriteria + " AND " + TimeRaisedAtOrAfter(since));
        var openError = ReadCount(errorPart, OpenAlertsCriteria + " AND " +
            SeverityCriteria((int)ManagementPackAlertSeverity.Error));
        var counts = unavailable.Count == 3 ? null : new ScomOverviewCounts(open, openRaisedSince, openError);
        return new ScomOverview(Connection.ManagementGroupName, hours, since, counts,
            unavailable.Count == 0 ? null : unavailable.ToArray());

        int? ReadCount(string part, string criteria)
        {
            try
            {
                return CountAlerts(Connection.Group, criteria);
            }
            catch (Exception ex)
            {
                unavailable.Add(new UnavailablePart(part, ex.Message));
                return null;
            }
        }
    }
}
