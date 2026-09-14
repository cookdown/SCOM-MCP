using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.EnterpriseManagement;
using Microsoft.EnterpriseManagement.Common;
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
    /// <summary>
    /// Alert context is an arbitrary XML payload from a monitored system. A few kilobytes is
    /// the sampled value and its surroundings; past that it is a log dump, and returning it
    /// whole would crowd out the answer it was fetched to support.
    /// </summary>
    private const int MaxContextLength = 4000;

    private readonly IScomConnection _connection;
    private readonly KnowledgeLookup _knowledge;
    private readonly ILogger<AlertTools> _logger;

    public AlertTools(IScomConnection connection, KnowledgeLookup knowledge, ILogger<AlertTools> logger)
    {
        _connection = connection;
        _knowledge = knowledge;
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
        "assuming the list is complete. Each alert carries an id — use scom_get_alert with it to read " +
        "the description, the data that tripped the threshold, and the management pack's guidance on " +
        "what to do. Results reflect the SCOM permissions of the user running this server, so an " +
        "entity the user cannot see will not appear.")]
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

    [McpServerTool(
        Name = "scom_get_alert",
        Title = "Get SCOM alert detail",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description(
        "Read everything SCOM holds about one alert, given its id from scom_query_alerts. This is what " +
        "the operations console shows when an operator opens an alert: the description with its values " +
        "filled in, which monitor or rule raised it and from which management pack, the custom fields, " +
        "the alert context — the sampled data that actually tripped the threshold — the audit trail of " +
        "who changed what, and the management pack's product knowledge rendered as Markdown. The " +
        "knowledge article is the authoritative guidance on what the alert means and what to do about " +
        "it, and should be preferred over general knowledge about the technology. Not every management " +
        "pack ships one, in which case it is null.")]
    public async Task<AlertDetail> GetAlertAsync(
        [Description("The alert's id, as returned in the 'id' field by scom_query_alerts.")]
        Guid alertId,
        [Description("Include the management pack's product knowledge. On by default; turn it off to save space when the guidance is not needed.")]
        bool includeKnowledge = true,
        [Description("Include the audit trail of changes made to the alert since it was raised. On by default.")]
        bool includeHistory = true,
        [Description("Include the alert context: the raw XML SCOM captured when the alert was raised, cut short past a few thousand characters. On by default, because for a threshold alert it holds the value that breached.")]
        bool includeContext = true,
        CancellationToken cancellationToken = default)
    {
        if (alertId == Guid.Empty)
        {
            throw new ArgumentException("An alert id is required.", nameof(alertId));
        }

        _logger.LogDebug("Reading alert {AlertId}.", alertId);

        return await Task.Run(
            () => ExecuteGet(alertId, includeKnowledge, includeHistory, includeContext, cancellationToken),
            cancellationToken).ConfigureAwait(false);
    }

    private AlertQueryResult Execute(string criteria, int limit, CancellationToken cancellationToken)
    {
        var managementGroup = _connection.ManagementGroup;
        var resolutionStateNames = ResolutionStateNames(managementGroup);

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

    private AlertDetail ExecuteGet(
        Guid alertId,
        bool includeKnowledge,
        bool includeHistory,
        bool includeContext,
        CancellationToken cancellationToken)
    {
        var managementGroup = _connection.ManagementGroup;

        cancellationToken.ThrowIfCancellationRequested();

        MonitoringAlert alert;

        try
        {
            alert = managementGroup.OperationalData.GetMonitoringAlert(alertId);
        }
        catch (ObjectNotFoundException ex)
        {
            throw new ArgumentException(
                "No alert has id " + alertId + ". Alerts are groomed from the operational database " +
                "after a few months, and results are scoped to this user's SCOM permissions, so it " +
                "may have existed but be gone or invisible now.",
                nameof(alertId),
                ex);
        }

        var resolutionStateNames = ResolutionStateNames(managementGroup);
        var workflow = _knowledge.Describe(alert, includeKnowledge);

        cancellationToken.ThrowIfCancellationRequested();

        return new AlertDetail
        {
            Alert = ToRecord(alert, resolutionStateNames),
            Description = SdkValues.Text(alert.Description),
            Category = SdkValues.Text(alert.Category),
            SourceWorkflowName = workflow.WorkflowName,
            SourceWorkflowId = workflow.WorkflowId,
            ManagementPackName = workflow.ManagementPackName,
            MonitoringObjectId = alert.MonitoringObjectId,
            PrincipalName = SdkValues.Text(alert.PrincipalName),
            TimeAddedUtc = SdkValues.AsUtc(alert.TimeAdded),
            TimeResolvedUtc = SdkValues.AsUtc(alert.TimeResolved),
            ResolvedBy = SdkValues.Text(alert.ResolvedBy),
            LastModifiedBy = SdkValues.Text(alert.LastModifiedBy),
            TicketId = SdkValues.Text(alert.TicketId),
            CustomFields = CustomFields(alert),
            Context = includeContext ? Truncate(alert.Context, MaxContextLength) : null,
            Knowledge = workflow.Article,
            History = includeHistory ? History(alert, resolutionStateNames, cancellationToken) : new List<AlertHistoryEntry>(),
        };
    }

    private static IReadOnlyList<AlertHistoryEntry> History(
        MonitoringAlert alert,
        IReadOnlyDictionary<int, string> resolutionStateNames,
        CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();

        var entries = new List<AlertHistoryEntry>();

        foreach (var history in alert.GetMonitoringAlertHistory())
        {
            int resolutionState = history.ResolutionState;

            entries.Add(new AlertHistoryEntry
            {
                TimeModifiedUtc = SdkValues.AsUtc(history.TimeModified),
                ModifiedBy = SdkValues.Text(history.ModifiedBy),
                Comments = SdkValues.Text(history.Comments),
                ResolutionState = resolutionState,
                ResolutionStateName = resolutionStateNames.TryGetValue(resolutionState, out var name) ? name : null,
                Owner = SdkValues.Text(history.Owner),
                TicketId = SdkValues.Text(history.TicketId),
            });
        }

        return entries.OrderByDescending(entry => entry.TimeModifiedUtc).ToList();
    }

    /// <summary>
    /// Only the fields that hold something. Ten always-present keys, mostly empty, would be
    /// ten lines of noise on every alert; what is set is itself the signal that a site uses it.
    /// </summary>
    private static IReadOnlyDictionary<string, string> CustomFields(MonitoringAlert alert)
    {
        var values = new[]
        {
            alert.CustomField1, alert.CustomField2, alert.CustomField3, alert.CustomField4, alert.CustomField5,
            alert.CustomField6, alert.CustomField7, alert.CustomField8, alert.CustomField9, alert.CustomField10,
        };

        var fields = new Dictionary<string, string>(StringComparer.Ordinal);

        for (var i = 0; i < values.Length; i++)
        {
            var value = SdkValues.Text(values[i]);

            if (value is not null)
            {
                fields.Add("CustomField" + (i + 1), value);
            }
        }

        return fields;
    }

    private static IReadOnlyDictionary<int, string> ResolutionStateNames(ManagementGroup managementGroup) =>
        managementGroup.OperationalData
            .GetMonitoringAlertResolutionStates()
            .ToDictionary(state => (int)state.ResolutionState, state => state.Name);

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
            TimeRaisedUtc = SdkValues.AsUtc(alert.TimeRaised),
            LastModifiedUtc = SdkValues.AsUtc(alert.LastModified),
            RepeatCount = alert.RepeatCount,
            IsMonitorAlert = alert.IsMonitorAlert,
            Owner = SdkValues.Text(alert.Owner),
        };
    }

    private static string? Truncate(string? value, int maxLength)
    {
        var trimmed = SdkValues.Text(value);

        if (trimmed is null || trimmed.Length <= maxLength)
        {
            return trimmed;
        }

        return trimmed.Remove(maxLength) + "\n(truncated)";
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
