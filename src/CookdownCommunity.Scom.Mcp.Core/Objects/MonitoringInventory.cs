using System;
using System.Collections.Generic;
using System.Net;

namespace CookdownCommunity.Scom.Mcp.Core.Objects;

public static class MonitoringInventoryLimits
{
    public const int Minimum = 1;
    public const int Default = 50;
    public const int Maximum = 200;
    public static readonly TimeSpan CaptureLifetime = TimeSpan.FromMinutes(5);
}

public sealed class InventoryCriteria(string? query, string match, string type, Guid? withinObjectId)
{
    public string? Query { get; } = query;
    public string Match { get; } = match;
    public string Type { get; } = type;
    public Guid? WithinObjectId { get; } = withinObjectId;

    public bool MatchesName(string? value) => Query is null || (value is not null && Match switch
    {
        "exact" => StringComparer.OrdinalIgnoreCase.Equals(value, Query),
        "prefix" => value.StartsWith(Query, StringComparison.OrdinalIgnoreCase),
#pragma warning disable CA2249 // The netstandard2.0 target lacks Contains(string, StringComparison).
        "contains" => value.IndexOf(Query, StringComparison.OrdinalIgnoreCase) >= 0,
#pragma warning restore CA2249
        _ => false,
    });

    public bool MatchesServerName(string qualifiedName)
    {
        var separator = qualifiedName.IndexOf('.');
        return MatchesName(qualifiedName) ||
            (separator >= 0 && !IPAddress.TryParse(qualifiedName, out _) && MatchesName(qualifiedName.Substring(0, separator)));
    }

    public bool SameSearch(InventoryCriteria other) =>
        StringComparer.OrdinalIgnoreCase.Equals(Query, other.Query) &&
        Match == other.Match && Type == other.Type && WithinObjectId == other.WithinObjectId;
}

public sealed class InventoryPage(string managementGroup, InventoryCriteria criteria, InventoryRoot? root,
    DateTime captureStartedAtUtc, DateTime captureCompletedAtUtc, int limit, int returned, int captured,
    string? nextCursor, InventoryCoverage coverage, IReadOnlyList<InventoryRoleGroup> groups)
{
    public string ManagementGroup { get; } = managementGroup;
    public string Scope => Root is null ? "estate" : "descendants";
    public InventoryCriteria Criteria { get; } = criteria;
    public InventoryRoot? Root { get; } = root;
    public DateTime CaptureStartedAtUtc { get; } = captureStartedAtUtc;
    public DateTime CaptureCompletedAtUtc { get; } = captureCompletedAtUtc;
    public DateTime ExpiresAtUtc => CaptureStartedAtUtc + MonitoringInventoryLimits.CaptureLifetime;
    public int Limit { get; } = limit;
    public int Returned { get; } = returned;
    public int Captured { get; } = captured;
    public string? NextCursor { get; } = nextCursor;
    public InventoryCoverage Coverage { get; } = coverage;
    public IReadOnlyList<InventoryRoleGroup> Groups { get; } = groups;
}

public sealed class InventoryRoot(Guid id, string displayName, string? qualifiedName)
{
    public Guid Id { get; } = id;
    public string DisplayName { get; } = displayName;
    public string? QualifiedName { get; } = qualifiedName;
}

public sealed class InventoryClass(Guid id, string name, string displayName)
{
    public Guid Id { get; } = id;
    public string Name { get; } = name;
    public string DisplayName { get; } = displayName;
}

public sealed class InventoryRow(Guid id, string displayName, InventoryClass @class, string role,
    string health, string? platform, string? qualifiedName, IReadOnlyList<InventoryEdge>? path)
{
    public Guid Id { get; } = id;
    public string DisplayName { get; } = displayName;
    public InventoryClass Class { get; } = @class;
    public string Role { get; } = role;
    public string Health { get; } = health;
    public string? Platform { get; } = platform;
    public string? QualifiedName { get; } = qualifiedName;
    public IReadOnlyList<InventoryEdge>? Path { get; } = path;
}

public sealed class InventoryEdge(Guid parentId, Guid childId, Guid relationshipId, string relationshipClass)
{
    public Guid ParentId { get; } = parentId;
    public Guid ChildId { get; } = childId;
    public Guid RelationshipId { get; } = relationshipId;
    public string RelationshipClass { get; } = relationshipClass;
}

public sealed class InventoryRoleGroup(string role, IReadOnlyList<InventoryRow> rows)
{
    public string Role { get; } = role;
    public IReadOnlyList<InventoryRow> Rows { get; } = rows;
}

public sealed class InventoryCoverage(IReadOnlyList<InventoryFamily> families, IReadOnlyList<InventoryIssue> issues)
{
    public bool Complete => Issues.Count == 0;
    public IReadOnlyList<InventoryFamily> Families { get; } = families;
    public IReadOnlyList<InventoryIssue> Issues { get; } = issues;
}

public sealed class InventoryFamily(string name, string className, string status)
{
    public string Name { get; } = name;
    public string ClassName { get; } = className;
    public string Status { get; } = status;
}

public sealed class InventoryIssue(string scope, Guid? objectId, string reason)
{
    public string Scope { get; } = scope;
    public Guid? ObjectId { get; } = objectId;
    public string Reason { get; } = reason;
}
