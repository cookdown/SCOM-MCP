namespace CookdownCommunity.Scom.Mcp.Core.Objects;

/// <summary>A monitor, by name.</summary>
public sealed class MonitorRef
{
    public MonitorRef(string name, string? displayName = null)
    {
        Name = name;
        DisplayName = displayName;
    }

    /// <summary>The monitor's name, for example <c>System.Health.EntityState</c>.</summary>
    public string Name { get; }

    /// <summary>The monitor's display name, or null when it has none.</summary>
    public string? DisplayName { get; }
}
