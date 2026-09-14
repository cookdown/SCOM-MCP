using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Monitoring;
using Microsoft.Extensions.Logging;
using ModelContextProtocol.Server;
using CookdownCommunity.Scom.Mcp.Core.Maintenance;
using CookdownCommunity.Scom.Mcp.Core.Paging;
using CookdownCommunity.Scom.Mcp.Core.Time;
using CookdownCommunity.Scom.Mcp.Scom;

namespace CookdownCommunity.Scom.Mcp.Tools;

/// <summary>
/// Maintenance mode, read-only.
/// </summary>
/// <remarks>
/// Maintenance mode is the first thing to check when monitoring has gone quiet, and the first
/// thing to check before an alert storm: an object leaving maintenance with a problem still
/// present alerts the moment it comes back. Both questions need the scheduled end time, which
/// the alert tools have no way to show.
/// </remarks>
[McpServerToolType]
public sealed class MaintenanceTools
{
    private readonly EntityResolver _resolver;
    private readonly ILogger<MaintenanceTools> _logger;

    public MaintenanceTools(EntityResolver resolver, ILogger<MaintenanceTools> logger)
    {
        _resolver = resolver;
        _logger = logger;
    }

    [McpServerTool(
        Name = "scom_get_maintenance_mode",
        Title = "Get SCOM maintenance mode",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description(
        "List what is currently in maintenance mode, with who set it, the reason and comment they " +
        "gave, and when it is scheduled to end. Answers both of the questions maintenance mode raises: " +
        "'why is this not alerting' and 'what is about to start alerting' — an object whose window ends " +
        "shortly will resume monitoring then, and will alert immediately if its problem is still there. " +
        "Use endingWithinHours to look only at windows about to expire. " +
        "This tool only reads; it cannot put anything into maintenance mode or take it out.")]
    public async Task<MaintenanceModeQueryResult> GetMaintenanceModeAsync(
        [Description("Only objects whose display name, internal name or path contains this text, e.g. 'SQL' or 'contoso.com'.")]
        string? nameContains = null,
        [Description("Only windows scheduled to end within this many hours, which is how to find what is about to resume monitoring. Omit for every window, however far off it ends.")]
        int? endingWithinHours = null,
        [Description("Maximum maintenance windows to return. Defaults to 50, capped at 500.")]
        int? limit = null,
        CancellationToken cancellationToken = default)
    {
        var effectiveLimit = ResultLimits.Clamp(limit);

        return await Task.Run(
            () => Execute(nameContains, endingWithinHours, effectiveLimit, cancellationToken),
            cancellationToken).ConfigureAwait(false);
    }

    private MaintenanceModeQueryResult Execute(
        string? nameContains,
        int? endingWithinHours,
        int limit,
        CancellationToken cancellationToken)
    {
        _logger.LogDebug("Reading objects in maintenance mode.");

        // The health-state filter defaults to every state, so this is a maintenance-mode-only
        // query: SCOM does the narrowing, and it is cheap because the flag is indexed.
        var matches = _resolver.Find(
            nameContains,
            healthStates: null,
            inMaintenanceMode: true,
            className: null,
            limit,
            cancellationToken);

        DateTime? endsBefore = endingWithinHours is > 0
            ? DateTime.UtcNow.AddHours(LookbackWindow.Clamp(endingWithinHours.Value))
            : (DateTime?)null;

        var records = new List<MaintenanceModeRecord>();

        foreach (var monitoringObject in matches.Objects)
        {
            cancellationToken.ThrowIfCancellationRequested();

            var window = TryGetMaintenanceWindow(monitoringObject);

            if (window is null)
            {
                continue;
            }

            var scheduledEnd = SdkValues.AsUtc(window.ScheduledEndTime);

            if (endsBefore.HasValue && scheduledEnd > endsBefore.Value)
            {
                continue;
            }

            records.Add(new MaintenanceModeRecord
            {
                EntityId = monitoringObject.Id,
                EntityDisplayName = monitoringObject.DisplayName ?? monitoringObject.Name ?? string.Empty,
                EntityPath = SdkValues.Text(monitoringObject.Path),
                StartTimeUtc = SdkValues.AsUtc(window.StartTime),
                ScheduledEndTimeUtc = scheduledEnd,
                Reason = SdkValues.Text(window.Reason),
                Comments = SdkValues.Text(window.Comments),
                User = SdkValues.Text(window.User),
                LastModifiedUtc = SdkValues.AsUtc(window.LastModified),
            });
        }

        return new MaintenanceModeQueryResult
        {
            // Soonest to resume monitoring first: that is the one worth acting on.
            MaintenanceWindows = records.OrderBy(record => record.ScheduledEndTimeUtc).ToList(),
            Count = records.Count,
            Truncated = matches.Truncated,
            Criteria = matches.Criteria,
        };
    }

    private MaintenanceWindow? TryGetMaintenanceWindow(MonitoringObject monitoringObject)
    {
        try
        {
            return monitoringObject.GetMaintenanceWindow();
        }
        catch (ObjectNotFoundException ex)
        {
            // The window ended between the query and this call, which is a race, not a fault.
            _logger.LogDebug(ex, "No maintenance window for {EntityId}.", monitoringObject.Id);
            return null;
        }
    }
}
