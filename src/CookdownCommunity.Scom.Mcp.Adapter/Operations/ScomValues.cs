using System;
using CookdownCommunity.Scom.Mcp.Core.Maintenance;
using CookdownCommunity.Scom.Mcp.Core.Workflows;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations;

/// <summary>
/// The value rules that more than one operation area uses (story 007 research R7): one copy each.
/// </summary>
internal static class ScomValues
{
    /// <summary>
    /// SCOM stores its times in UTC, but the SDK returns them with
    /// <see cref="DateTimeKind.Unspecified"/>; the kind is forced to UTC here without moving the
    /// ticks, as Cookdown's connectors do (saas-scom-connector
    /// <c>DataTypeTransformer.FormatDateTime</c>, ConnectionCenter
    /// <c>ScomAlertForSnow.CreateServiceNowDate</c>). Never call <c>ToUniversalTime()</c> on an
    /// <c>Unspecified</c> value: it treats it as local time, which a UTC+0 lab cannot catch.
    /// Every time any operation area reads from SCOM goes through this helper.
    /// </summary>
    internal static DateTime AsScomUtc(DateTime value)
    {
        switch (value.Kind)
        {
            case DateTimeKind.Unspecified:
                return DateTime.SpecifyKind(value, DateTimeKind.Utc);
            case DateTimeKind.Local:
                return value.ToUniversalTime();
            default:
                return value;
        }
    }

    /// <summary>Null for a null or empty string, so the member is left out of the result.</summary>
    internal static string? NullIfEmpty(string? value) => string.IsNullOrEmpty(value) ? null : value;

    /// <summary>
    /// A monitor's kind, from its SDK type: <see cref="WorkflowDetail.UnitMonitorType"/>,
    /// <see cref="WorkflowDetail.AggregateMonitorType"/> or
    /// <see cref="WorkflowDetail.DependencyMonitorType"/>, or null for any other type. Story 008's
    /// mapping, shared with story 011's alert actions (story 011 research R5).
    /// </summary>
    internal static string? MonitorKind(ManagementPackMonitor monitor)
    {
        if (monitor is ManagementPackUnitMonitor)
        {
            return WorkflowDetail.UnitMonitorType;
        }

        if (monitor is ManagementPackAggregateMonitor)
        {
            return WorkflowDetail.AggregateMonitorType;
        }

        if (monitor is ManagementPackDependencyMonitor)
        {
            return WorkflowDetail.DependencyMonitorType;
        }

        return null;
    }

    /// <summary>
    /// Maps SCOM's current maintenance window to the one window shape every tool returns (story 006
    /// research R3). Null in gives null out. <see cref="MaintenanceWindowInfo.User"/> is required in
    /// the output schema, so a missing user is an empty string. Callers handle
    /// <c>ObjectNotFoundException</c> from <c>GetMaintenanceWindow()</c> themselves.
    /// </summary>
    internal static MaintenanceWindowInfo? ToWindowInfo(MaintenanceWindow? window)
    {
        if (window is null)
        {
            return null;
        }

        return new MaintenanceWindowInfo(
            AsScomUtc(window.StartTime),
            AsScomUtc(window.ScheduledEndTime),
            AsScomUtc(window.LastModified),
            window.Reason.ToString(),
            window.User ?? string.Empty,
            comments: NullIfEmpty(window.Comments),
            monitoringObjectId: window.MonitoringObjectId);
    }
}
