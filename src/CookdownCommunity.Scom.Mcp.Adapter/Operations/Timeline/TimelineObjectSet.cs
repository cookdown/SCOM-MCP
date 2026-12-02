using System;
using System.Collections.Generic;
using System.Linq;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects;
using CookdownCommunity.Scom.Mcp.Core.Timeline;
using Microsoft.EnterpriseManagement;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Timeline;

/// <summary>
/// The object-set read (research R4): one recursive relationship read, then a walk, both in the
/// shared <see cref="ObjectSubtree"/> (story 012 research R3), capped here.
/// </summary>
internal static class TimelineObjectSet
{
    /// <summary>
    /// The target and the objects beneath it by <paramref name="children"/>, the target first,
    /// at most <see cref="TimelineLimits.MaximumObjects"/>. A group, or <c>none</c>, gives the
    /// target alone.
    /// </summary>
    public static TimelineSet Read(ManagementGroup group, PartialMonitoringObject target, string children, bool isGroup)
    {
        var targetInfo = ToInfo(target);

        if (isGroup || children == TimelineTarget.None)
        {
            return new TimelineSet(new[] { targetInfo }, false, isGroup);
        }

        var relationship = group.EntityTypes.GetRelationshipClass(
            children == TimelineTarget.Containment ? SystemRelationship.Containment : SystemRelationship.Hosting);

        // The shared walk returns the objects beneath the target in depth, display name, ID order.
        var found = ObjectSubtree.Read(group, target.Id, relationship);

        var kept = new List<TimelineObjectInfo> { targetInfo };
        kept.AddRange(found
            .Take(TimelineLimits.MaximumObjects - 1)
            .Select(f => ToInfo(f.Item)));

        return new TimelineSet(kept.AsReadOnly(), found.Count + 1 > TimelineLimits.MaximumObjects, false);
    }

    private static TimelineObjectInfo ToInfo(PartialMonitoringObject item) =>
        new TimelineObjectInfo(
            item.Id,
            item.DisplayName ?? string.Empty,
            item.StateLastModified.HasValue ? AsScomUtc(item.StateLastModified.Value) : (DateTime?)null,
            item.InMaintenanceMode,
            item.MaintenanceModeLastModified.HasValue ? AsScomUtc(item.MaintenanceModeLastModified.Value) : (DateTime?)null);
}
