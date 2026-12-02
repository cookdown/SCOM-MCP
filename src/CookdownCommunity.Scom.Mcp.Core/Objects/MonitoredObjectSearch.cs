using System;
using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Objects;

/// <summary>A visible monitored object that can be opened by ID.</summary>
public sealed class MonitoredObjectMatch(Guid id, string displayName, string? path, string? fullName,
    string healthState, DateTime? healthStateLastModified, bool inMaintenanceMode, bool isAvailable)
{
    public Guid Id { get; } = id;
    public string DisplayName { get; } = displayName;
    public string? Path { get; } = path;
    public string? FullName { get; } = fullName;
    public string HealthState { get; } = healthState;
    public DateTime? HealthStateLastModified { get; } = healthStateLastModified;
    public bool InMaintenanceMode { get; } = inMaintenanceMode;
    public bool IsAvailable { get; } = isAvailable;
}

public sealed class MonitoredObjectSearch(int limit, IReadOnlyList<MonitoredObjectMatch> objects,
    bool truncated, IReadOnlyList<ObjectClassRef> matchedClasses)
{
    public int Limit { get; } = limit;
    public int Count => Objects.Count;
    public IReadOnlyList<MonitoredObjectMatch> Objects { get; } = objects;
    public bool Truncated { get; } = truncated;
    public IReadOnlyList<ObjectClassRef> MatchedClasses { get; } = matchedClasses;
}
