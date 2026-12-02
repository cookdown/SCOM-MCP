using System;
using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Objects;

public static class GroupHealthLimits
{
    public const int Minimum = 1;
    public const int Default = 25;
    public const int Maximum = 200;
}

/// <summary>Fresh health counts and an optional list of direct group members.</summary>
public sealed class GroupHealth(
    ObjectRef group,
    GroupHealthCounts counts,
    IReadOnlyList<GroupHealthMember>? members,
    bool? truncated)
{
    public ObjectRef Group { get; } = group;
    public GroupHealthCounts Counts { get; } = counts;
    public IReadOnlyList<GroupHealthMember>? Members { get; } = members;
    public bool? Truncated { get; } = truncated;
}

public sealed class GroupHealthCounts(
    int total,
    int success,
    int warning,
    int error,
    int uninitialized,
    int available,
    int inMaintenance)
{
    public int Total { get; } = total;
    public int Success { get; } = success;
    public int Warning { get; } = warning;
    public int Error { get; } = error;
    public int Uninitialized { get; } = uninitialized;
    public int Available { get; } = available;
    public int NotAvailable { get; } = total - available;
    public int InMaintenance { get; } = inMaintenance;
}

public sealed class GroupHealthMember(
    Guid id,
    string displayName,
    string? path,
    string state,
    DateTime? stateLastModified,
    bool isAvailable,
    bool inMaintenance)
{
    public Guid Id { get; } = id;
    public string DisplayName { get; } = displayName;
    public string? Path { get; } = path;
    public string State { get; } = state;
    public DateTime? StateLastModified { get; } = stateLastModified;
    public bool IsAvailable { get; } = isAvailable;
    public bool InMaintenance { get; } = inMaintenance;
}
