using System;
using System.Collections.Generic;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Core.Objects;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects;

/// <summary>Object operations on one management group connection.</summary>
public interface IObjectOperations : IOperations
{
    /// <summary>
    /// One monitored object as the console's object view shows it, with at most
    /// <paramref name="historyLimit"/> of its top monitor's latest health changes. State, never
    /// cached. Null when SCOM has no object with this ID. Throws
    /// <see cref="ArgumentOutOfRangeException"/> when <paramref name="historyLimit"/> is outside 1
    /// to <see cref="ObjectHistory.MaximumLimit"/>.
    /// </summary>
    ObjectDetail? GetObject(Guid id, int historyLimit);

    /// <summary>Fresh direct-member health for a group, or null when the object is absent.</summary>
    /// <exception cref="InvalidOperationException">The object exists and is not a group.</exception>
    GroupHealth? GetGroupHealth(Guid id, bool countsOnly, int limit);

    /// <summary>Fresh stored unhealthy monitor paths, or null when the object is absent.</summary>
    ObjectHealthTree? GetObjectHealthTree(Guid id, int limit);

    /// <summary>Fresh applicable workflows and effective Enabled, or null when the object is absent.</summary>
    EffectiveMonitoring? GetEffectiveMonitoring(Guid id, int limit);

    /// <summary>Find selectable object IDs in a fresh inventory or resume a connection-local capture.</summary>
    InventoryPage FindMonitoringInventory(InventoryCriteria criteria, int limit, Guid? cursor);

    /// <summary>Search visible objects across the management group.</summary>
    MonitoredObjectSearch FindObjects(string? nameContains, string? pathContains, string? className,
        IReadOnlyCollection<int>? healthStates, bool? inMaintenanceMode, bool includeDerived, int limit, CancellationToken cancellationToken);

    /// <summary>The selected object's stored local Health Explorer hierarchy.</summary>
    LocalMonitorTree GetLocalMonitorTree(string entity, bool includeHealthy, int maxDepth, int limit, CancellationToken cancellationToken);

    /// <summary>Recorded transitions for specific or currently non-Success monitors on one object.</summary>
    MonitorStateHistory GetMonitorStateHistory(string entity, Guid? monitorId, string? monitorNameContains,
        int hours, int limit, CancellationToken cancellationToken);
}
