using System;
using System.Collections.Generic;
using System.Linq;
using Microsoft.EnterpriseManagement;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects;

/// <summary>
/// The subtree walk (story 012 research R3, story 009 research R4): one recursive relationship
/// read, then a breadth-first walk. Shared by story 009's timeline object set and story 012's
/// performance counter set.
/// </summary>
internal static class ObjectSubtree
{
    /// <summary>
    /// The objects beneath <paramref name="rootId"/> over <paramref name="relationship"/>, each with
    /// its depth, ordered by depth, then display name (ordinal, ignoring case, null as empty), then
    /// ID. The root itself is not in the list. Failures propagate.
    /// </summary>
    internal static IReadOnlyList<(PartialMonitoringObject Item, int Depth)> Read(
        ManagementGroup group, Guid rootId, ManagementPackRelationship relationship)
    {
        var edges = group.EntityObjects
            .GetRelationshipObjectsWhereSource<PartialMonitoringObject>(
                rootId, relationship, DerivedClassTraversalDepth.Recursive, TraversalDepth.Recursive, new ObjectQueryOptions())
            .Where(r => !r.IsDeleted);

        var bySource = new Dictionary<Guid, List<PartialMonitoringObject>>();
        foreach (var edge in edges)
        {
            if (!bySource.TryGetValue(edge.SourceObject.Id, out var list))
            {
                list = new List<PartialMonitoringObject>();
                bySource[edge.SourceObject.Id] = list;
            }

            list.Add(edge.TargetObject);
        }

        // C11: the recursive call also returns edges beneath objects linked by other
        // relationships, so only objects reachable from the root over these edges are kept.
        var reached = new Dictionary<Guid, int> { [rootId] = 0 };
        var found = new List<(PartialMonitoringObject Item, int Depth)>();
        var queue = new Queue<(Guid Id, int Depth)>();
        queue.Enqueue((rootId, 0));

        while (queue.Count > 0)
        {
            var (id, depth) = queue.Dequeue();
            if (!bySource.TryGetValue(id, out var targets))
            {
                continue;
            }

            foreach (var item in targets)
            {
                if (reached.ContainsKey(item.Id))
                {
                    continue;
                }

                reached[item.Id] = depth + 1;
                found.Add((item, depth + 1));
                queue.Enqueue((item.Id, depth + 1));
            }
        }

        return found
            .OrderBy(f => f.Depth)
            .ThenBy(f => f.Item.DisplayName ?? string.Empty, StringComparer.OrdinalIgnoreCase)
            .ThenBy(f => f.Item.Id)
            .ToList()
            .AsReadOnly();
    }
}
