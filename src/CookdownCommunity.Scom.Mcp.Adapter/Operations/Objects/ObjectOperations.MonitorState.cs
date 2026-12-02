using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using Microsoft.EnterpriseManagement;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects;

internal sealed partial class ObjectOperations
{
    private const int MaximumMonitorsExamined = 20;

    public LocalMonitorTree GetLocalMonitorTree(string entity, bool includeHealthy, int maxDepth, int limit,
        CancellationToken cancellationToken)
    {
        var item = ResolveMonitoredObject(entity, cancellationToken);
        var hierarchy = ReadLocalHierarchy(item, cancellationToken);
        var nodes = new List<LocalMonitorNode>();
        var prunedBranches = 0;
        var depthLimitReached = false;
        var nodeLimitReached = false;

        void Walk(HierarchyNode<MonitoringState>? tree, int depth)
        {
            cancellationToken.ThrowIfCancellationRequested();
            if (tree?.Item is not MonitoringState state)
            {
                return;
            }

            if (!includeHealthy && state.HealthState == HealthState.Success)
            {
                prunedBranches++;
                return;
            }

            if (depth > maxDepth)
            {
                depthLimitReached = true;
                return;
            }

            if (nodes.Count == limit)
            {
                nodeLimitReached = true;
                return;
            }

            nodes.Add(new LocalMonitorNode(state.MonitorId, NullIfEmpty(state.MonitorName),
                NullIfEmpty(state.MonitorDisplayName), NullIfEmpty(state.MonitorDescription), state.HealthState.ToString(),
                NullIfEmpty(state.OperationalState), state.LastTimeModified is DateTime modified ? AsScomUtc(modified) : null, depth));

            foreach (var child in tree.ChildNodes ?? Array.Empty<HierarchyNode<MonitoringState>>())
            {
                Walk(child, depth + 1);
                if (nodeLimitReached)
                {
                    return;
                }
            }
        }

        Walk(hierarchy, 0);
        return new LocalMonitorTree(ToMonitoredObjectMatch(item), includeHealthy, maxDepth, limit, nodes.AsReadOnly(),
            hierarchy?.Item is not null, prunedBranches, depthLimitReached, nodeLimitReached);
    }

    public MonitorStateHistory GetMonitorStateHistory(string entity, Guid? monitorId, string? monitorNameContains,
        int hours, int limit, CancellationToken cancellationToken)
    {
        var to = DateTime.UtcNow;
        var from = to.AddHours(-hours);
        var item = ResolveMonitoredObject(entity, cancellationToken);
        var hierarchy = ReadLocalHierarchy(item, cancellationToken);
        var selected = EnumerateMonitorStates(hierarchy, cancellationToken)
            .Where(state => MatchesMonitor(state, monitorId, monitorNameContains))
            .OrderBy(state => state.HealthState == HealthState.Success ? 1 : 0)
            .ThenByDescending(state => state.HealthState)
            .ThenBy(state => state.MonitorName, StringComparer.Ordinal)
            .ThenBy(state => state.MonitorId)
            .ToArray();
        var examined = new List<HistoryMonitorRef>();
        var withoutHistory = new List<HistoryMonitorRef>();
        var changes = new List<MonitorTransition>();

        foreach (var state in selected.Take(MaximumMonitorsExamined))
        {
            cancellationToken.ThrowIfCancellationRequested();
            var monitor = new HistoryMonitorRef(state.MonitorId, state.MonitorName ?? string.Empty, NullIfEmpty(state.MonitorDisplayName));
            examined.Add(monitor);
            try
            {
                var history = state.Id.HasValue ? state.GetStateChangeEvents() : null;
                if (history is null)
                {
                    withoutHistory.Add(monitor);
                    continue;
                }

                foreach (var change in history)
                {
                    cancellationToken.ThrowIfCancellationRequested();
                    var time = AsScomUtc(change.TimeGenerated);
                    if (time >= from && time <= to)
                    {
                        changes.Add(new MonitorTransition(change.Id, monitor, time, change.OldHealthState.ToString(),
                            change.NewHealthState.ToString(), NullIfEmpty(change.OldOperationalState), NullIfEmpty(change.NewOperationalState)));
                    }
                }
            }
            catch (ObjectNotFoundException)
            {
                withoutHistory.Add(monitor);
            }
        }

        var ordered = changes.OrderByDescending(change => change.TimeGenerated).ThenBy(change => change.Id).Take(limit).ToArray();
        return new MonitorStateHistory(ToMonitoredObjectMatch(item), from, to, hierarchy?.Item is not null, selected.Length,
            examined.AsReadOnly(), withoutHistory.AsReadOnly(), ordered, changes.Count > limit);
    }

    private static HierarchyNode<MonitoringState>? ReadLocalHierarchy(PartialMonitoringObject item, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        try
        {
            return item.GetStateHierarchy();
        }
        catch (ObjectNotFoundException)
        {
            // The object exists, but SCOM may not store a hierarchy until it has reported state.
            return null;
        }
    }

    private static IEnumerable<MonitoringState> EnumerateMonitorStates(HierarchyNode<MonitoringState>? hierarchy,
        CancellationToken cancellationToken)
    {
        if (hierarchy is null)
        {
            yield break;
        }

        var pending = new Stack<HierarchyNode<MonitoringState>>();
        var seen = new HashSet<Guid>();
        pending.Push(hierarchy);
        while (pending.Count > 0)
        {
            cancellationToken.ThrowIfCancellationRequested();
            var node = pending.Pop();
            if (node?.Item is MonitoringState state && seen.Add(state.MonitorId))
            {
                yield return state;
            }

            foreach (var child in node?.ChildNodes ?? Array.Empty<HierarchyNode<MonitoringState>>())
            {
                pending.Push(child);
            }
        }
    }

    private static bool MatchesMonitor(MonitoringState state, Guid? monitorId, string? name) => monitorId is Guid id
        ? state.MonitorId == id
        : name is null
            ? state.HealthState != HealthState.Success
            : state.MonitorName?.IndexOf(name, StringComparison.OrdinalIgnoreCase) >= 0 ||
                state.MonitorDisplayName?.IndexOf(name, StringComparison.OrdinalIgnoreCase) >= 0;
}
