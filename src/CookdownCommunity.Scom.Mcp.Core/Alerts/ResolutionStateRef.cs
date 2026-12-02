namespace CookdownCommunity.Scom.Mcp.Core.Alerts;

/// <summary>
/// An alert's resolution state. <see cref="Name"/> comes from the management group's catalogue
/// and is null when the code is not in it.
/// </summary>
public sealed class ResolutionStateRef
{
    public ResolutionStateRef(int code, string? name = null)
    {
        Code = code;
        Name = name;
    }

    /// <summary>The resolution state code, 0 to 255.</summary>
    public int Code { get; }

    /// <summary>The state's name from the catalogue, or null when the code is not in it.</summary>
    public string? Name { get; }
}
