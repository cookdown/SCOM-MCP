using System.Collections.Generic;

namespace CookdownCommunity.Scom.Mcp.Core.Maintenance;

/// <summary>
/// The objects in the management group that are in maintenance now, one row per object, newest
/// maintenance change first. <see cref="Truncated"/> is true exactly when <see cref="Total"/> is
/// greater than the number of <see cref="Objects"/>.
/// </summary>
public sealed class MaintenanceObjectList
{
    /// <summary>The one definition of the default <c>limit</c> (owner's value, product policy).</summary>
    public const int DefaultLimit = 25;

    /// <summary>The one definition of the maximum <c>limit</c> (owner's value, product policy).</summary>
    public const int MaximumLimit = 200;

    public MaintenanceObjectList(int limit, int total, bool truncated, IReadOnlyList<MaintenanceObject> objects)
    {
        Limit = limit;
        Total = total;
        Truncated = truncated;
        Objects = objects;
    }

    /// <summary>The limit applied.</summary>
    public int Limit { get; }

    /// <summary>How many objects the scan found with the maintenance flag set.</summary>
    public int Total { get; }

    /// <summary>Whether more objects are in maintenance than <see cref="Objects"/> holds.</summary>
    public bool Truncated { get; }

    /// <summary>At most <see cref="Limit"/> objects, newest maintenance change first.</summary>
    public IReadOnlyList<MaintenanceObject> Objects { get; }
}
