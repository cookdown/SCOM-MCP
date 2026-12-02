using System;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;

/// <summary>
/// The connection was lost after an alert update was sent, so SCOM may or may not have stored it
/// (story 028, FR-008). The update is never sent again; the caller reads the alert first.
/// </summary>
public sealed class WriteOutcomeUnknownException : Exception
{
    internal WriteOutcomeUnknownException(Guid alertId, Exception inner)
        : base("The SCOM connection was lost after the update to alert " + alertId.ToString("D") +
               " was sent, so the change may or may not have been stored. Read the alert with scom_get_alert before trying again.", inner)
    {
        AlertId = alertId;
    }

    /// <summary>The alert the update was sent for.</summary>
    public Guid AlertId { get; }
}
