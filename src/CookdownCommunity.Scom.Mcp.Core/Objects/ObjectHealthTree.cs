using System;
using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Objects;

public static class HealthTreeLimits
{
    public const int Minimum = 1;
    public const int Default = 25;
    public const int Maximum = 200;
}

public sealed class ObjectHealthTree(
    HealthTreeObject @object, DateTime readAt, bool complete, IReadOnlyList<HealthTreeNode> nodes,
    IReadOnlyList<HealthTreePath> paths, IReadOnlyList<HealthTreeObject> memberObjects,
    IReadOnlyList<UnavailablePart>? unavailable)
{
    public HealthTreeObject Object { get; } = @object;
    public DateTime ReadAt { get; } = readAt;
    public bool Complete { get; } = complete;
    public IReadOnlyList<HealthTreeNode> Nodes { get; } = nodes;
    public IReadOnlyList<HealthTreePath> Paths { get; } = paths;
    public IReadOnlyList<HealthTreeObject> MemberObjects { get; } = memberObjects;
    public IReadOnlyList<UnavailablePart>? Unavailable { get; } = unavailable;
}

public sealed class HealthTreeObject(
    Guid id, string? displayName = null, string? path = null, bool? inMaintenance = null, bool? isAvailable = null, string? state = null)
{
    public Guid Id { get; } = id;
    public string? DisplayName { get; } = displayName;
    public string? Path { get; } = path;
    public bool? InMaintenance { get; } = inMaintenance;
    public bool? IsAvailable { get; } = isAvailable;
    public string? State { get; } = state;
}

public sealed class HealthTreeMonitor(Guid id, string? name, string? displayName, string? kind)
{
    public Guid Id { get; } = id;
    public string? Name { get; } = name;
    public string? DisplayName { get; } = displayName;
    public string? Kind { get; } = kind;
}

public sealed class HealthTreeRollup(
    string algorithm, string? algorithmParameter = null, string? memberInMaintenance = null, string? memberUnavailable = null)
{
    public string Algorithm { get; } = algorithm;
    public string? AlgorithmParameter { get; } = algorithmParameter;
    public string? MemberInMaintenance { get; } = memberInMaintenance;
    public string? MemberUnavailable { get; } = memberUnavailable;
}

public sealed class HealthTreeNode(
    int node, Guid objectId, HealthTreeMonitor monitor, string state, IReadOnlyList<int>? parents,
    HealthTreeRollup? rollup, int? memberCount, HealthTreeCut? cut)
{
    public int Node { get; } = node;
    public Guid ObjectId { get; } = objectId;
    public HealthTreeMonitor Monitor { get; } = monitor;
    public string State { get; } = state;
    public IReadOnlyList<int>? Parents { get; } = parents;
    public HealthTreeRollup? Rollup { get; } = rollup;
    public int? MemberCount { get; } = memberCount;
    public HealthTreeCut? Cut { get; } = cut;
}

public sealed class HealthTreePath(string end, IReadOnlyList<int> nodes)
{
    public string End { get; } = end;
    public IReadOnlyList<int> Nodes { get; } = nodes;
}

public sealed class HealthTreeCut(string code, string reason)
{
    public string Code { get; } = code;
    public string Reason { get; } = reason;
}
