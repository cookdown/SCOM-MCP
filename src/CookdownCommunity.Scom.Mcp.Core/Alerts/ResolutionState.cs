namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// One entry from the management group's alert resolution state catalogue.
/// </summary>
/// <remarks>
/// <see cref="Name"/> is text from SCOM and is returned as data. <see cref="IsSystem"/> is the
/// value SCOM reports for the state, never derived from <see cref="Code"/>.
/// </remarks>
public sealed class ResolutionState
{
    public ResolutionState(int code, string name, bool isSystem)
    {
        Code = code;
        Name = name;
        IsSystem = isSystem;
    }

    /// <summary>The resolution state code, 0 to 255.</summary>
    public int Code { get; }

    /// <summary>The state's name as SCOM returns it.</summary>
    public string Name { get; }

    /// <summary>Whether SCOM marks the state as built-in.</summary>
    public bool IsSystem { get; }
}
