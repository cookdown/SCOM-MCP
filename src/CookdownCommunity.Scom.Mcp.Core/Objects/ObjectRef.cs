using System;

namespace CookdownCommunity.Scom.Mcp.Core.Objects;

/// <summary>Another monitored object, by ID and display name.</summary>
public sealed class ObjectRef
{
    public ObjectRef(Guid id, string displayName)
    {
        Id = id;
        DisplayName = displayName;
    }

    /// <summary>The object's ID.</summary>
    public Guid Id { get; }

    /// <summary>The object's display name.</summary>
    public string DisplayName { get; }
}
