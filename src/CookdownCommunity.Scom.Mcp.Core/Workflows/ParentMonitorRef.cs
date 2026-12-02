using System;

namespace CookdownCommunity.Scom.Mcp.Core.Workflows;

/// <summary>The aggregate monitor a monitor rolls up to.</summary>
/// <remarks>Names are text from SCOM, returned as data.</remarks>
public sealed class ParentMonitorRef
{
    public ParentMonitorRef(Guid id, string name, string? displayName = null)
    {
        Id = id;
        Name = name;
        DisplayName = displayName;
    }

    /// <summary>The parent monitor's ID.</summary>
    public Guid Id { get; }

    /// <summary>The parent monitor's name, for example <c>System.Health.ConfigurationState</c>.</summary>
    public string Name { get; }

    /// <summary>The parent monitor's display name, or null when it has none.</summary>
    public string? DisplayName { get; }
}
