using System;
using System.Collections.Generic;
using System.Globalization;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using CookdownCommunity.Scom.Mcp.Core.Timeline;
using Microsoft.EnterpriseManagement;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Timeline;

/// <summary>The alerts source (research R5): one read from the target, raised or resolved in the window.</summary>
internal static class TimelineAlerts
{
    public static TimelineRead Read(
        ManagementGroup group,
        Guid targetId,
        TraversalDepth depth,
        TimelineSet set,
        TimelineSpan span,
        IReadOnlyDictionary<int, string> stateNames,
        Action markStateNamesDirty,
        CancellationToken token)
    {
        var text = "(TimeRaised >= '" + span.Lower + "' AND TimeRaised <= '" + span.Upper + "') OR (TimeResolved >= '" + span.Lower + "' AND TimeResolved <= '" + span.Upper + "')";

        // As story 004: LastModified is required or the server refuses the query; Parameters makes
        // Name the formatted name and is not returned; the lastModified argument is a
        // changed-since filter and stays null.
        var properties = new[]
        {
            MonitoringAlertProperty.Id,
            MonitoringAlertProperty.Name,
            MonitoringAlertProperty.Parameters,
            MonitoringAlertProperty.Severity,
            MonitoringAlertProperty.Priority,
            MonitoringAlertProperty.ResolutionState,
            MonitoringAlertProperty.TimeRaised,
            MonitoringAlertProperty.TimeResolved,
            MonitoringAlertProperty.MonitoringObjectId,
            MonitoringAlertProperty.MonitoringObjectDisplayName,
            MonitoringAlertProperty.LastModified,
        };

        var candidates = new List<TimelineCandidate>();

        using (var reader = group.OperationalData.GetPartialMonitoringAlertReader(
            targetId, new MonitoringAlertCriteria(text), depth, null, properties))
        {
            reader.BufferSize = 250;

            while (true)
            {
                token.ThrowIfCancellationRequested();
                if (!reader.Read())
                {
                    break;
                }

                var row = reader.GetPartialMonitoringAlert();
                var objectId = (Guid)Required(row, MonitoringAlertProperty.MonitoringObjectId, nameof(MonitoringAlertProperty.MonitoringObjectId));
                if (!set.Ids.Contains(objectId))
                {
                    continue;
                }

                var id = (Guid)Required(row, MonitoringAlertProperty.Id, nameof(MonitoringAlertProperty.Id));
                var name = (string?)Required(row, MonitoringAlertProperty.Name, nameof(MonitoringAlertProperty.Name)) ?? string.Empty;
                var severity = AlertOperations.NameOf(typeof(ManagementPackAlertSeverity), Required(row, MonitoringAlertProperty.Severity, nameof(MonitoringAlertProperty.Severity)));
                var priority = AlertOperations.NameOf(typeof(ManagementPackWorkflowPriority), Required(row, MonitoringAlertProperty.Priority, nameof(MonitoringAlertProperty.Priority)));
                var code = Convert.ToInt32(Required(row, MonitoringAlertProperty.ResolutionState, nameof(MonitoringAlertProperty.ResolutionState)), CultureInfo.InvariantCulture);
                var stateName = stateNames.TryGetValue(code, out var n) ? n : null;
                if (stateName is null)
                {
                    // Story 010 research R3: the alerts area's cached catalogue may be out of date.
                    markStateNamesDirty();
                }

                var resolutionState = new ResolutionStateRef(code, stateName);
                var displayName = (string?)Required(row, MonitoringAlertProperty.MonitoringObjectDisplayName, nameof(MonitoringAlertProperty.MonitoringObjectDisplayName));
                var @object = new ObjectRef(objectId, displayName ?? string.Empty);

                var raised = AsScomUtc((DateTime)Required(row, MonitoringAlertProperty.TimeRaised, nameof(MonitoringAlertProperty.TimeRaised)));
                if (raised >= span.From && raised <= span.To)
                {
                    candidates.Add(new TimelineCandidate(
                        Entry(raised, TimelineEntry.AlertRaised, @object, id, name, severity, priority, resolutionState),
                        id.ToString("D") + ":raised"));
                }

                if (row.TryGetValue(MonitoringAlertProperty.TimeResolved, out var resolvedValue) && resolvedValue is DateTime resolvedRaw)
                {
                    var resolved = AsScomUtc(resolvedRaw);
                    if (resolved >= span.From && resolved <= span.To)
                    {
                        candidates.Add(new TimelineCandidate(
                            Entry(resolved, TimelineEntry.AlertResolved, @object, id, name, severity, priority, resolutionState),
                            id.ToString("D") + ":resolved"));
                    }
                }
            }
        }

        return TimelineRead.Whole(candidates);
    }

    private static TimelineEntry Entry(DateTime time, string kind, ObjectRef @object, Guid id, string name, string severity, string priority, ResolutionStateRef resolutionState) =>
        new TimelineEntry(
            time,
            TimelineSourceSummary.Alerts,
            kind,
            @object: @object,
            alertId: id,
            name: name,
            severity: severity,
            priority: priority,
            resolutionState: resolutionState);

    /// <summary>A column's value, or a plain error naming the column when the reader did not return it.</summary>
    private static object Required(IDictionary<MonitoringAlertProperty, object> row, MonitoringAlertProperty property, string propertyName)
    {
        if (!row.TryGetValue(property, out var value))
        {
            throw new InvalidOperationException("The partial alert reader did not return " + propertyName + ".");
        }

        return value;
    }
}
