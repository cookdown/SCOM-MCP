using System;

namespace CookdownCommunity.Scom.Mcp.Core.Objects;

/// <summary>A class: its ID, name and display name.</summary>
public sealed class ObjectClassRef
{
    public ObjectClassRef(Guid id, string name, string? displayName = null)
    {
        Id = id;
        Name = name;
        DisplayName = displayName;
    }

    /// <summary>The class's ID.</summary>
    public Guid Id { get; }

    /// <summary>The class's name, for example <c>Microsoft.Windows.Computer</c>.</summary>
    public string Name { get; }

    /// <summary>The class's display name, or null when it has none.</summary>
    public string? DisplayName { get; }
}
