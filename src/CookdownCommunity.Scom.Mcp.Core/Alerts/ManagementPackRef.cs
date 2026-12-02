namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>The management pack a monitor or rule comes from.</summary>
/// <remarks>Names are text from SCOM, returned as data.</remarks>
public sealed class ManagementPackRef
{
    public ManagementPackRef(string name, bool @sealed, string? displayName = null)
    {
        Name = name;
        DisplayName = displayName;
        Sealed = @sealed;
    }

    /// <summary>The pack's name.</summary>
    public string Name { get; }

    /// <summary>The pack's display name, or null when it has none.</summary>
    public string? DisplayName { get; }

    /// <summary>Whether the pack is sealed.</summary>
    public bool Sealed { get; }
}
