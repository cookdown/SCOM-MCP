using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Globalization;
using System.Linq;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Core.Maintenance;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects;

/// <summary>
/// The object operations area. An object's state is never cached, and the one configuration
/// lookup per call (the hosting relationship class) is not cached either (research R3).
/// </summary>
internal sealed partial class ObjectOperations : BaseManagementGroupOperation, IObjectOperations
{
    public ObjectOperations(ManagementGroupConnection connection)
        : base(connection)
    {
    }

    internal static PartialMonitoringObject LoadExactObject(Microsoft.EnterpriseManagement.ManagementGroup group, Guid id) =>
        group.EntityObjects.GetObject<PartialMonitoringObject>(id, new ObjectQueryOptions());

    public ObjectDetail? GetObject(Guid id, int historyLimit)
    {
        if (historyLimit < 1 || historyLimit > ObjectHistory.MaximumLimit)
        {
            throw new ArgumentOutOfRangeException(nameof(historyLimit), historyLimit, "Expected 1 to " + ObjectHistory.MaximumLimit + ".");
        }

        // The object load (R1) is unguarded: its failure is the call's error.
        PartialMonitoringObject item;
        try
        {
            item = LoadExactObject(Connection.Group, id);
        }
        catch (ObjectNotFoundException)
        {
            return null;
        }

        // Every later part is guarded (R6): a failure leaves the part out and lists it.
        var unavailable = new List<UnavailablePart>();

        IReadOnlyList<ObjectClassRef>? classes = null;
        try
        {
            classes = ReadClasses(item);
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(UnavailablePart.Classes, ex.Message));
        }

        ObjectRef? host = null;
        try
        {
            host = ReadHost(id);
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(UnavailablePart.Host, ex.Message));
        }

        MaintenanceWindowInfo? window = null;
        if (item.InMaintenanceMode)
        {
            try
            {
                window = ReadWindow(item);
            }
            catch (Exception ex)
            {
                unavailable.Add(new UnavailablePart(UnavailablePart.MaintenanceWindow, ex.Message));
            }
        }

        IReadOnlyList<AggregateState>? aggregates = null;
        ObjectHistory? history = null;
        try
        {
            var tree = item.GetStateHierarchy();
            var root = tree?.Item ?? throw new InvalidOperationException("SCOM returned no state tree for this object.");

            aggregates = new ReadOnlyCollection<AggregateState>((tree.ChildNodes ?? Enumerable.Empty<HierarchyNode<MonitoringState>>())
                .Where(n => n is not null)
                .Select(n => n.Item)
                .Where(s => s is not null)
                .Select(s => new AggregateState(s.MonitorName ?? string.Empty, Words(s.HealthState), displayName: NullIfEmpty(s.MonitorDisplayName)))
                .OrderBy(a => a.Name, StringComparer.Ordinal)
                .ToList());

            try
            {
                history = ReadHistory(root, historyLimit);
            }
            catch (Exception ex)
            {
                unavailable.Add(new UnavailablePart(UnavailablePart.History, ex.Message));
            }
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(UnavailablePart.Aggregates, ex.Message));
            unavailable.Add(new UnavailablePart(UnavailablePart.History, ex.Message));
        }

        return new ObjectDetail(
            item.Id,
            item.DisplayName ?? string.Empty,
            item.IsAvailable,
            new ObjectHealth(
                Words(item.HealthState),
                stateLastModified: item.StateLastModified.HasValue ? AsScomUtc(item.StateLastModified.Value) : null,
                aggregates: aggregates),
            new ObjectMaintenance(item.InMaintenanceMode, window),
            name: NullIfEmpty(item.Name),
            path: NullIfEmpty(item.Path),
            fullName: NullIfEmpty(item.FullName),
            classes: classes,
            host: host,
            history: history,
            unavailable: unavailable.Count == 0 ? null : new ReadOnlyCollection<UnavailablePart>(unavailable));
    }

    /// <summary>R2: the most-derived classes, ordered by name so the order is stable.</summary>
    private static IReadOnlyList<ObjectClassRef> ReadClasses(PartialMonitoringObject item)
    {
        return new ReadOnlyCollection<ObjectClassRef>(item.GetMostDerivedClasses()
            .Select(c => new ObjectClassRef(c.Id, c.Name, displayName: NullIfEmpty(c.DisplayName)))
            .OrderBy(c => c.Name, StringComparer.Ordinal)
            .ToList());
    }

    /// <summary>
    /// R3: the one-level hosting relationship, derived classes included, whose target is the
    /// object. No row is no host; more than one is a failure.
    /// </summary>
    private ObjectRef? ReadHost(Guid id)
    {
        var hosting = Connection.Group.EntityTypes.GetRelationshipClass(SystemRelationship.Hosting);
        var rows = Connection.Group.EntityObjects
            .GetRelationshipObjectsWhereTarget<EnterpriseManagementObject>(
                id, hosting, DerivedClassTraversalDepth.Recursive, TraversalDepth.OneLevel, new ObjectQueryOptions())
            .Where(r => !r.IsDeleted)
            .ToList();

        if (rows.Count == 0)
        {
            return null;
        }

        if (rows.Count > 1)
        {
            throw new InvalidOperationException("SCOM returned " + rows.Count + " hosting relationships for this object.");
        }

        var source = rows[0].SourceObject;
        return new ObjectRef(source.Id, source.DisplayName ?? string.Empty);
    }

    /// <summary>R4: no current window, though the flag is set, is expected and not a failure.</summary>
    private static MaintenanceWindowInfo? ReadWindow(PartialMonitoringObject item)
    {
        MaintenanceWindow window;
        try
        {
            window = item.GetMaintenanceWindow();
        }
        catch (ObjectNotFoundException)
        {
            return null;
        }

        return ToWindowInfo(window);
    }

    /// <summary>
    /// R5: the top monitor's retained changes, newest first, capped here. SCOM returns them all in
    /// one fetch. A root with no state row has no changes.
    /// </summary>
    private static ObjectHistory ReadHistory(MonitoringState root, int historyLimit)
    {
        var monitor = new MonitorRef(root.MonitorName ?? string.Empty, displayName: NullIfEmpty(root.MonitorDisplayName));

        if (root.Id is null)
        {
            return new ObjectHistory(monitor, new ReadOnlyCollection<HealthChange>(Array.Empty<HealthChange>()), false);
        }

        var events = root.GetStateChangeEvents() ?? (IList<MonitoringStateChangeEvent>)Array.Empty<MonitoringStateChangeEvent>();
        var changes = events
            .OrderByDescending(e => e.TimeGenerated)
            .ThenByDescending(e => e.TimeAdded)
            .Take(historyLimit)
            .Select(e => new HealthChange(AsScomUtc(e.TimeGenerated), Words(e.OldHealthState), Words(e.NewHealthState)))
            .ToList();

        return new ObjectHistory(monitor, new ReadOnlyCollection<HealthChange>(changes), events.Count > historyLimit);
    }

    /// <summary>R9: health in the console's words, or SCOM's number as invariant text.</summary>
    internal static string Words(HealthState value)
    {
        switch (value)
        {
            case HealthState.Uninitialized:
                return "Not monitored";
            case HealthState.Success:
                return "Healthy";
            case HealthState.Warning:
                return "Warning";
            case HealthState.Error:
                return "Critical";
            default:
                return ((int)value).ToString(CultureInfo.InvariantCulture);
        }
    }
}
