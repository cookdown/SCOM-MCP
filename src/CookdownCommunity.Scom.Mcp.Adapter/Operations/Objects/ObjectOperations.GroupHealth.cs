using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects;

internal sealed partial class ObjectOperations
{
    public GroupHealth? GetGroupHealth(Guid id, bool countsOnly, int limit)
    {
        var group = Connection.Group;
        PartialMonitoringObject item;
        try
        {
            item = group.EntityObjects.GetObject<PartialMonitoringObject>(id, new ObjectQueryOptions());
        }
        catch (ObjectNotFoundException)
        {
            return null;
        }

        if (!item.IsInstanceOf(group.EntityTypes.GetClass(SystemClass.Group)))
        {
            throw new InvalidOperationException($"Object {id:D} is not a group.");
        }

        var directMembers = group.EntityObjects.GetRelatedObjects<PartialMonitoringObject>(
            id, TraversalDepth.OneLevel, new ObjectQueryOptions());
        var ids = new HashSet<Guid>();
        var listed = countsOnly ? null : new List<GroupHealthMember>();
        int success = 0, warning = 0, error = 0, uninitialized = 0, available = 0, inMaintenance = 0;

        foreach (var member in directMembers)
        {
            if (!ids.Add(member.Id))
            {
                continue;
            }

            var isAvailable = member.IsAvailable;
            var isInMaintenance = member.InMaintenanceMode;
            if (isAvailable)
            {
                available++;
            }

            if (isInMaintenance)
            {
                inMaintenance++;
            }

            var state = member.HealthState;
            switch (state)
            {
                case HealthState.Success:
                    success++;
                    continue;
                case HealthState.Uninitialized:
                    uninitialized++;
                    continue;
                case HealthState.Warning:
                    warning++;
                    break;
                case HealthState.Error:
                    error++;
                    break;
            }

            listed?.Add(new GroupHealthMember(
                member.Id,
                member.DisplayName ?? string.Empty,
                NullIfEmpty(member.Path),
                state switch
                {
                    HealthState.Error => nameof(HealthState.Error),
                    HealthState.Warning => nameof(HealthState.Warning),
                    _ => ((int)state).ToString(CultureInfo.InvariantCulture),
                },
                member.StateLastModified is DateTime modified ? AsScomUtc(modified) : null,
                isAvailable,
                isInMaintenance));
        }

        var counts = new GroupHealthCounts(ids.Count, success, warning, error, uninitialized, available, inMaintenance);
        var members = listed?
            .OrderBy(member => member.State switch
            {
                nameof(HealthState.Error) => 0,
                nameof(HealthState.Warning) => 1,
                _ => 2,
            })
            .ThenBy(member => member.DisplayName, StringComparer.OrdinalIgnoreCase)
            .ThenBy(member => member.Id.ToString("D"), StringComparer.Ordinal)
            .Take(limit)
            .ToArray();

        return new GroupHealth(
            new ObjectRef(item.Id, item.DisplayName ?? string.Empty),
            counts,
            members,
            listed is null ? null : listed.Count > limit);
    }
}
