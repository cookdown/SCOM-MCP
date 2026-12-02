using System;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// The class of the object an alert was raised on. <see cref="DisplayName"/> is null when the
/// class cannot be read.
/// </summary>
public sealed class AlertClassRef
{
    public AlertClassRef(Guid id, string? displayName = null)
    {
        Id = id;
        DisplayName = displayName;
    }

    /// <summary>The class's ID, as stored on the alert.</summary>
    public Guid Id { get; }

    /// <summary>The class's display name, or null when the class cannot be read.</summary>
    public string? DisplayName { get; }
}
