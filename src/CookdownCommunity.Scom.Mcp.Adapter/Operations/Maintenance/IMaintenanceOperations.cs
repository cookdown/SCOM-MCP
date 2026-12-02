using CookdownCommunity.Scom.Mcp.Core.Maintenance;
using System.Threading;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Maintenance;

/// <summary>Maintenance operations on one management group connection.</summary>
public interface IMaintenanceOperations : IOperations
{
    /// <summary>
    /// Every object whose maintenance flag is set, newest maintenance change first, at most
    /// <paramref name="limit"/> (1 to <see cref="MaintenanceObjectList.MaximumLimit"/>), each with
    /// its current window. State, so never cached.
    /// </summary>
    MaintenanceObjectList GetObjectsInMaintenance(int limit, string? nameContains = null, int? endingWithinHours = null,
        CancellationToken cancellationToken = default);
}
