using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Linq;
using Cookdown.Scom.Mcp.Adapter.Connection;
using Cookdown.Scom.Mcp.Core.Maintenance;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using static Cookdown.Scom.Mcp.Adapter.Operations.ScomValues;

namespace Cookdown.Scom.Mcp.Adapter.Operations.Maintenance;

/// <summary>
/// The maintenance operations area. Maintenance is state, so nothing here is cached.
/// </summary>
internal sealed class MaintenanceOperations : BaseManagementGroupOperation, IMaintenanceOperations
{
    /// <summary>
    /// Research R1: the server filters on the flag. A bare <c>true</c> is refused when the criteria
    /// is built; <c>'True'</c> works.
    /// </summary>
    private const string InMaintenanceCriteria = "InMaintenanceMode = 'True'";

    public MaintenanceOperations(ManagementGroupConnection connection)
        : base(connection)
    {
    }

    public MaintenanceObjectList GetObjectsInMaintenance(int limit)
    {
        if (limit < 1 || limit > MaintenanceObjectList.MaximumLimit)
        {
            throw new ArgumentOutOfRangeException(nameof(limit), limit, "Expected 1 to " + MaintenanceObjectList.MaximumLimit + ".");
        }

        // Scan (R1): every flagged object, none that is clear. Default options load no
        // class-specific properties. The lab reader is not IDisposable; dispose it if a later SDK's is.
        var flagged = new List<PartialMonitoringObject>();
        var reader = Connection.Group.EntityObjects.GetObjectReader<PartialMonitoringObject>(
            new MonitoringObjectGenericCriteria(InMaintenanceCriteria), new ObjectQueryOptions());
        try
        {
            foreach (var item in reader)
            {
                flagged.Add(item);
            }
        }
        finally
        {
            (reader as IDisposable)?.Dispose();
        }

        // Order and cut (R2): newest maintenance change first, null last, then display name
        // (ordinal), then ID. A Recursive start gives its whole tree one timestamp, so the
        // tie-breaks decide the order within it.
        var rows = flagged
            .OrderByDescending(o => o.MaintenanceModeLastModified.HasValue)
            .ThenByDescending(o => o.MaintenanceModeLastModified)
            .ThenBy(o => o.DisplayName ?? string.Empty, StringComparer.Ordinal)
            .ThenBy(o => o.Id)
            .Take(limit)
            .ToList();

        // Class names (R4): each distinct class once per call, nothing kept on the connection.
        var classNames = new Dictionary<Guid, string?>();
        var objects = new List<MaintenanceObject>(rows.Count);

        foreach (var row in rows)
        {
            var classId = row.LeastDerivedNonAbstractManagementPackClassId;
            if (!classNames.TryGetValue(classId, out var className))
            {
                className = ReadClassName(classId);
                classNames[classId] = className;
            }

            // Window (R3): one read per returned row. None means maintenance ended since the scan.
            var window = ReadWindow(row);

            objects.Add(new MaintenanceObject(
                row.Id,
                row.DisplayName ?? string.Empty,
                new MaintenanceClassRef(classId, displayName: className),
                windowFound: window is not null,
                path: NullIfEmpty(row.Path),
                maintenanceLastModified: row.MaintenanceModeLastModified.HasValue ? AsScomUtc(row.MaintenanceModeLastModified.Value) : null,
                window: window));
        }

        return new MaintenanceObjectList(
            limit,
            flagged.Count,
            flagged.Count > objects.Count,
            new ReadOnlyCollection<MaintenanceObject>(objects));
    }

    private static MaintenanceWindowInfo? ReadWindow(PartialMonitoringObject row)
    {
        MaintenanceWindow window;
        try
        {
            window = row.GetMaintenanceWindow();
        }
        catch (ObjectNotFoundException)
        {
            return null;
        }

        return ToWindowInfo(window);
    }

    private string? ReadClassName(Guid id)
    {
        ManagementPackClass? @class;
        try
        {
            @class = Connection.Group.EntityTypes.GetClass(id);
        }
        catch (ObjectNotFoundException)
        {
            @class = null;
        }

        return @class is null ? null : NullIfEmpty(@class.DisplayName);
    }
}
