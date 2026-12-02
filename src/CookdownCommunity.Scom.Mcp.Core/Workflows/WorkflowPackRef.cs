namespace CookdownCommunity.Scom.Mcp.Core.Workflows;

/// <summary>A management pack as a workflow result shows it: its name, version and whether it is sealed.</summary>
/// <remarks>Names are text from SCOM, returned as data.</remarks>
public sealed class WorkflowPackRef
{
    public WorkflowPackRef(string name, string version, bool @sealed, string? displayName = null)
    {
        Name = name;
        Version = version;
        Sealed = @sealed;
        DisplayName = displayName;
    }

    /// <summary>The pack's name, for example <c>Microsoft.Windows.Server.AD.2016.Monitoring</c>.</summary>
    public string Name { get; }

    /// <summary>The pack's display name, or null when it has none.</summary>
    public string? DisplayName { get; }

    /// <summary>The pack's four-part version.</summary>
    public string Version { get; }

    /// <summary>Whether the pack is sealed.</summary>
    public bool Sealed { get; }
}
