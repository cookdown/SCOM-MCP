using System;

namespace CookdownCommunity.Scom.Mcp.Core.Timeline;

/// <summary>A timeline's target object: who it is and when SCOM first added it.</summary>
public sealed class TimelineObject
{
    public TimelineObject(Guid id, string displayName, DateTime firstAdded, string? path = null)
    {
        Id = id;
        DisplayName = displayName;
        Path = path;
        FirstAdded = firstAdded;
    }

    /// <summary>The object's ID.</summary>
    public Guid Id { get; }

    /// <summary>The object's display name.</summary>
    public string DisplayName { get; }

    /// <summary>The object's path, or null when SCOM has none.</summary>
    public string? Path { get; }

    /// <summary>When SCOM first added the object, UTC.</summary>
    public DateTime FirstAdded { get; }
}
