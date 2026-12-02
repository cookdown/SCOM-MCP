using System;

namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>The monitor a reset applies to.</summary>
/// <remarks>Names are text from SCOM, returned as data.</remarks>
public sealed class AlertActionMonitor
{
    public AlertActionMonitor(Guid id, string name, string? displayName = null, string? kind = null)
    {
        Id = id;
        Name = name;
        DisplayName = displayName;
        Kind = kind;
    }

    /// <summary>The monitor's ID.</summary>
    public Guid Id { get; }

    /// <summary>The monitor's name.</summary>
    public string Name { get; }

    /// <summary>The monitor's display name, or null when it has none.</summary>
    public string? DisplayName { get; }

    /// <summary><c>unit</c>, <c>aggregate</c> or <c>dependency</c>, or null for any other monitor type.</summary>
    public string? Kind { get; }
}
