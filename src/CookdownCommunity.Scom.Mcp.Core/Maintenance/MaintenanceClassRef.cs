using System;

namespace CookdownCommunity.Scom.Mcp.Core.Maintenance;

/// <summary>
/// The class of an object in maintenance. <see cref="DisplayName"/> is null when the class cannot
/// be read. Mirrors story 005's <c>AlertClassRef</c> so that story 005's types stay unchanged.
/// </summary>
public sealed class MaintenanceClassRef
{
    public MaintenanceClassRef(Guid id, string? displayName = null)
    {
        Id = id;
        DisplayName = displayName;
    }

    /// <summary>The class's ID: the object's least-derived non-abstract class.</summary>
    public Guid Id { get; }

    /// <summary>The class's display name, or null when the class cannot be read.</summary>
    public string? DisplayName { get; }
}
