using System;

namespace CookdownCommunity.Scom.Mcp.Core.Timeline;

/// <summary>The object a timeline is about, and the set of objects beneath it that it covers.</summary>
public sealed class TimelineTarget
{
    /// <summary>The <c>children</c> value that covers the target and everything it hosts.</summary>
    public const string Hosting = "hosting";

    /// <summary>The <c>children</c> value that covers the target and everything it contains, hosting included.</summary>
    public const string Containment = "containment";

    /// <summary>The <c>children</c> value that covers the target alone.</summary>
    public const string None = "none";

    public TimelineTarget(
        TimelineObject @object,
        string children,
        int objectCount,
        Guid? alertId = null,
        bool? readAsGroup = null,
        bool? objectsCut = null)
    {
        AlertId = alertId;
        Object = @object;
        Children = children;
        ReadAsGroup = readAsGroup;
        ObjectCount = objectCount;
        ObjectsCut = objectsCut;
    }

    /// <summary>The alert the call started from, or null when it gave an object.</summary>
    public Guid? AlertId { get; }

    /// <summary>The target object: the given object, or the object the alert was raised on.</summary>
    public TimelineObject Object { get; }

    /// <summary>The <c>children</c> value used: <see cref="Hosting"/>, <see cref="Containment"/> or <see cref="None"/>.</summary>
    public string Children { get; }

    /// <summary>True when the target is a group, read as itself; null otherwise.</summary>
    public bool? ReadAsGroup { get; }

    /// <summary>How many objects the set covers, the target included.</summary>
    public int ObjectCount { get; }

    /// <summary>True when the set reached <see cref="TimelineLimits.MaximumObjects"/> and more were reached; null otherwise.</summary>
    public bool? ObjectsCut { get; }
}
