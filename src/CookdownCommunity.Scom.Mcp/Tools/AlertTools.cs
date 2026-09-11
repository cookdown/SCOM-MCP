using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.EnterpriseManagement.Monitoring;
using Microsoft.Extensions.Logging;
using ModelContextProtocol.Server;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using CookdownCommunity.Scom.Mcp.Core.Paging;
using CookdownCommunity.Scom.Mcp.Core.Time;
using CookdownCommunity.Scom.Mcp.Scom;

namespace CookdownCommunity.Scom.Mcp.Tools;

/// <summary>
/// Alert tools, served from the SCOM SDK against live operational data.
/// </summary>
/// <remarks>
/// Alerts are read through the SDK rather than the warehouse because the warehouse lags
/// behind by an aggregation cycle. "What is broken right now" must come from the management
/// group; "what happened over the last month" comes from the warehouse.
/// </remarks>
[McpServerToolType]
public sealed class AlertTools
{
    private readonly IScomConnection _connection;
    private readonly ILogger<AlertTools> _logger;

    public AlertTools(IScomConnection connection, ILogger<AlertTools> logger)
    {
        _connection = connection;
        _logger = logger;
    }

    [McpServerTool(
        Name = "scom_query_alerts",
        Title = "Query SCOM alerts",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description(
        "Query open or historical alerts from SCOM's live operational database. Filter by severity, " +
        "resolution state, alert name, the monitored entity, and the time the alert was raised. " +
        "Results are capped and newest-first; when 'truncated' is true, narrow the filter rather than " +
        "assuming the list is complete. Results reflect the SCOM permissions of the user running this " +
        "server, so an entity the user cannot see will not appear.")]
    public async Task<AlertQueryResult> QueryAlertsAsync(
        [Description("Only alerts with these severities. Defaults to Warning and Critical.")]
        AlertSeverity[]? severities = null,
        [Description("Only alerts in these resolution states, as SCOM numbers (0 = New, 255 = Closed). Defaults to all states except Closed.")]
        int[]? resolutionStates = null,
        [Description("Only alerts whose name contains this text.")]
        string? nameContains = null,
        [Description("Only alerts raised against this entity, matched against its display name.")]
        string? entityDisplayName = null,
        [Description("Only alerts raised within this many hours, capped at ten years. Omit for no time filter. Worth setting on a large management group: it is the filter that bounds how much the management server has to return.")]
        int? raisedWithinHours = null,
        [Description("Maximum alerts to return. Defaults to 50, capped at 500.")]
        int? limit = null,
        CancellationToken cancellationToken = default)
    {
        var effectiveLimit = ResultLimits.Clamp(limit);
        var criteria = BuildCriteria(severities, resolutionStates, nameContains, entityDisplayName, raisedWithinHours);

        _logger.LogDebug("Querying alerts with criteria: {Criteria}", criteria);

        // The SCOM SDK is entirely synchronous and its calls are network round trips to the
        // management server. Offloading keeps the stdio read loop responsive and lets
        // cancellation from the client actually take effect.
        return await Task.Run(
            () => Execute(criteria, effectiveLimit, cancellationToken),
            cancellationToken).ConfigureAwait(false);
    }

    private AlertQueryResult Execute(string criteria, int limit, CancellationToken cancellationToken)
    {
        var managementGroup = _connection.ManagementGroup;

        var resolutionStateNames = managementGroup.OperationalData
            .GetMonitoringAlertResolutionStates()
            .ToDictionary(state => (int)state.ResolutionState, state => state.Name);


        // Last chance: the fetch below cannot be interrupted once started.
        cancellationToken.ThrowIfCancellationRequested();

        // The SDK has no server-side row limit, so this pulls every match over the wire and
        // our limit is applied afterwards. Only entity and raisedWithinHours really bound it.
        var matches = managementGroup.OperationalData
            .GetMonitoringAlerts(new MonitoringAlertCriteria(criteria), lastModified: null);

        var ordered = matches.OrderByDescending(alert => alert.TimeRaised);

        var records = new List<AlertRecord>(limit);
        var truncated = false;

        foreach (var alert in ordered)
        {
            cancellationToken.ThrowIfCancellationRequested();

            if (records.Count == limit)
            {
                truncated = true;
                break;
            }

            records.Add(ToRecord(alert, resolutionStateNames));
        }

        return new AlertQueryResult
        {
            Alerts = records,
            Count = records.Count,
            Truncated = truncated,
            Criteria = criteria,
        };
    }

    private static AlertRecord ToRecord(
        MonitoringAlert alert,
        IReadOnlyDictionary<int, string> resolutionStateNames)
    {
        int resolutionState = alert.ResolutionState;

        return new AlertRecord
        {
            Id = alert.Id,
            Name = alert.Name,
            Source = alert.MonitoringObjectDisplayName,
            SourcePath = alert.MonitoringObjectPath,
            Severity = (AlertSeverity)(int)alert.Severity,
            Priority = (AlertPriority)(int)alert.Priority,
            ResolutionState = resolutionState,
            ResolutionStateName = resolutionStateNames.TryGetValue(resolutionState, out var name) ? name : null,
            TimeRaisedUtc = DateTime.SpecifyKind(alert.TimeRaised, DateTimeKind.Utc),
            LastModifiedUtc = DateTime.SpecifyKind(alert.LastModified, DateTimeKind.Utc),
            RepeatCount = alert.RepeatCount,
            IsMonitorAlert = alert.IsMonitorAlert,
            Owner = string.IsNullOrWhiteSpace(alert.Owner) ? null : alert.Owner,
        };
    }

    private static string BuildCriteria(
        AlertSeverity[]? severities,
        int[]? resolutionStates,
        string? nameContains,
        string? entityDisplayName,
        int? raisedWithinHours)
    {
        // "What's broken?" should not return every closed informational alert in the group.
        var effectiveSeverities = severities is { Length: > 0 }
            ? severities
            : new[] { AlertSeverity.Warning, AlertSeverity.Critical };

        var severityTerm = AlertCriteria.AnyOfNumbers(
            "Severity",
            effectiveSeverities.Select(s => (int)s).Distinct());

        var stateTerm = resolutionStates is { Length: > 0 }
            ? AlertCriteria.AnyOfNumbers("ResolutionState", resolutionStates.Distinct())
            : "(ResolutionState != 255)";

        string? nameTerm = string.IsNullOrWhiteSpace(nameContains)
            ? null
            : AlertCriteria.Contains("Name", nameContains!);

        string? entityTerm = string.IsNullOrWhiteSpace(entityDisplayName)
            ? null
            : AlertCriteria.Equal("MonitoringObjectDisplayName", entityDisplayName!);

        string? timeTerm = null;

        if (raisedWithinHours is > 0)
        {
            var toUtc = DateTime.UtcNow;
            var hours = LookbackWindow.Clamp(raisedWithinHours.Value);
            timeTerm = AlertCriteria.Between("TimeRaised", toUtc.AddHours(-hours), toUtc);
        }

        return AlertCriteria.All(severityTerm, stateTerm, nameTerm, entityTerm, timeTerm);
    }
}
