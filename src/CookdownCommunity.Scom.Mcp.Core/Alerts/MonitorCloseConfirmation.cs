using System;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// The question <c>scom_update_alert</c> asks before closing an alert raised by a monitor (spec
/// FR-005). Nothing was written.
/// </summary>
/// <remarks>
/// <see cref="Message"/> is fixed text written by this server. The monitor's display name is text
/// from SCOM, returned as data. Every member that may be null is a constructor parameter with a
/// <c>null</c> default, for the MCP SDK's output schema.
/// </remarks>
public sealed class MonitorCloseConfirmation
{
    /// <summary>The only <see cref="Reason"/>: closing an alert raised by a monitor.</summary>
    public const string MonitorAlertCloseReason = "monitorAlertClose";

    public MonitorCloseConfirmation(
        string reason,
        Guid alertId,
        AlertMonitorRef monitor,
        string message,
        string? monitorState = null)
    {
        Reason = reason;
        AlertId = alertId;
        Monitor = monitor;
        MonitorState = monitorState;
        Message = message;
    }

    /// <summary>Why the tool asks: <see cref="MonitorAlertCloseReason"/>.</summary>
    public string Reason { get; }

    /// <summary>The alert the call would close.</summary>
    public Guid AlertId { get; }

    /// <summary>The monitor that raised the alert.</summary>
    public AlertMonitorRef Monitor { get; }

    /// <summary>
    /// The monitor's stored health on the alert's object, in the console's words (Healthy, Warning,
    /// Critical or Not monitored), or null when it could not be read.
    /// </summary>
    public string? MonitorState { get; }

    /// <summary>The fixed text that explains the choice to the user.</summary>
    public string Message { get; }
}
