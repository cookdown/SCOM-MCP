using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using Microsoft.EnterpriseManagement.Monitoring;
using AlertCriteria = CookdownCommunity.Scom.Mcp.Core.Alerts.AlertCriteria;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;

internal sealed partial class AlertOperations
{
    // LastModified is required by SCOM. Parameters makes Name the formatted name.
    private static readonly MonitoringAlertProperty[] LeanAlertProperties =
    [
        MonitoringAlertProperty.Id,
        MonitoringAlertProperty.Name,
        MonitoringAlertProperty.Parameters,
        MonitoringAlertProperty.Severity,
        MonitoringAlertProperty.Priority,
        MonitoringAlertProperty.ResolutionState,
        MonitoringAlertProperty.TimeRaised,
        MonitoringAlertProperty.MonitoringObjectDisplayName,
        MonitoringAlertProperty.MonitoringObjectPath,
        MonitoringAlertProperty.Owner,
        MonitoringAlertProperty.IsMonitorAlert,
        MonitoringAlertProperty.LastModified,
    ];

    // The SDK's transport batch size. Read to exhaustion regardless of the page limit.
    private const int FindReaderBatchSize = 100;

    private readonly SavedAlertFinds _savedAlertFinds = new();

    public FindAlertPage FindAlerts(AlertSearchFilters filters, int limit, Guid? cursor, DateTime startedAtUtc,
        long startedTimestamp, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        if (cursor is Guid position)
        {
            return _savedAlertFinds.Resume(position, filters, limit);
        }

        SavedAlertFinds.CheckCaptureTime(startedTimestamp);
        var generation = _savedAlertFinds.Generation;
        var names = LoadResolutionStates().ToDictionary(state => state.Code, state => state.Name);
        var states = filters.ResolutionState is int code ? new[] { code } : filters.ResolutionStates;
        if (states.Any(state => !names.ContainsKey(state)))
        {
            throw new FindAlertsException("invalid_resolution_state",
                "Each resolution state must be a configured code. Use scom_list_resolution_states to find valid codes.");
        }

        var stateTerm = states.Count == 0
            ? "(ResolutionState <> " + ClosedCode.ToString(CultureInfo.InvariantCulture) + ")"
            : AlertCriteria.AnyOfNumbers("ResolutionState", states);
        var criteria = new MonitoringAlertCriteria(AlertCriteria.All(
            stateTerm,
            filters.Severities.Count == 0 ? null : AlertCriteria.AnyOfNumbers("Severity", filters.Severities),
            filters.NameContains is null ? null : AlertCriteria.Contains("Name", filters.NameContains),
            filters.EntityDisplayName is null ? null : AlertCriteria.Equal("MonitoringObjectDisplayName", filters.EntityDisplayName),
            filters.RaisedWithinHours is int hours
                ? AlertCriteria.Between("TimeRaised", CeilingToSqlDateTime(startedAtUtc.AddHours(-hours)), CeilingToSqlDateTime(startedAtUtc))
                : null));

        var data = Connection.Group.OperationalData;
        var expected = data.GetMonitoringAlertsCount(criteria);
        var rows = new List<RecentAlert>();
        var ids = new HashSet<Guid>();
        using (var reader = data.GetPartialMonitoringAlertReader(criteria, null, LeanAlertProperties))
        {
            reader.BufferSize = FindReaderBatchSize;
            while (true)
            {
                cancellationToken.ThrowIfCancellationRequested();
                SavedAlertFinds.CheckCaptureTime(startedTimestamp);
                if (!reader.Read())
                {
                    break;
                }

                var row = ToRow(reader.GetPartialMonitoringAlert());
                var matches = states.Count > 0 ? states.Contains(row.ResolutionState) : row.ResolutionState != ClosedCode;
                if (!matches || !ids.Add(row.Id))
                {
                    throw IncompleteCapture();
                }

                rows.Add(ToRecentAlert(row, names));
            }
        }

        cancellationToken.ThrowIfCancellationRequested();
        SavedAlertFinds.CheckCaptureTime(startedTimestamp);
        if (expected != rows.Count || data.GetMonitoringAlertsCount(criteria) != rows.Count)
        {
            throw IncompleteCapture();
        }

        rows.Sort((left, right) =>
        {
            var byTime = right.TimeRaised.CompareTo(left.TimeRaised);
            return byTime != 0 ? byTime : left.Id.CompareTo(right.Id);
        });

        // A find that outlives a reconnect fails here: retiring this connection cleared its saved
        // finds and moved their generation, so Publish refuses the rows ("cleared during collection")
        // and nothing reaches the restored connection (story 028, FR-007).
        cancellationToken.ThrowIfCancellationRequested();
        return _savedAlertFinds.Publish(generation, Connection.ManagementGroupName, filters,
            startedAtUtc, startedAtUtc + SavedAlertFinds.Elapsed(startedTimestamp), startedTimestamp, rows, limit);
    }

    public override void ClearCache()
    {
        _savedAlertFinds.Clear();
        base.ClearCache();
    }

    private static FindAlertsException IncompleteCapture() =>
        new("capture_incomplete", "SCOM did not return a complete set for the selected filters. Start a fresh query.");

    private RecentAlert ToRecentAlert(AlertRow row, Dictionary<int, string> names) =>
        new(row.Id, row.Name, row.Severity, row.Priority,
            new ResolutionStateRef(row.ResolutionState, NameFromCatalogue(names, row.ResolutionState)),
            row.TimeRaised, row.LastModified, row.Source, row.IsMonitorAlert, row.SourcePath, row.Owner);
}
